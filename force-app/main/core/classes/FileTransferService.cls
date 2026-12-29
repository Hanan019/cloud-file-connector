/**
 * Moves one Salesforce file to cloud storage: folder → upload → verify (size + MD5) → record → delete.
 *
 * Runs WITHOUT SHARING on purpose: the transfer job must read and delete files owned by any user,
 * whoever attached them (documented exception, ARCHITECTURE §6).
 *
 * Apex forbids callouts after uncommitted DML, so all provider calls happen first and all DML last.
 * The Salesforce file is deleted only after the upload is verified AND the Cloud_File__c row is saved
 * (CLAUDE.md rule 9).
 */
public without sharing class FileTransferService {
    public static final String STATUS_PENDING = 'Pending';
    /** Waiting in a backfill run (ADR-0017). Not Pending, which the hourly retry job would also pick up. */
    public static final String STATUS_QUEUED = 'Queued';
    public static final String STATUS_MOVED = 'Moved';
    public static final String STATUS_FAILED = 'Failed';
    public static final String STATUS_SKIPPED = 'Skipped';

    private static final Integer MAX_ERROR_LENGTH = 32000;
    private static final Integer MAX_FOLDER_NAME = 200;

    private Cloud_Connector_Setting__mdt setting;
    private IStorageProvider provider;
    private Cloud_Storage_Account__c account;

    /** Folders found or created during this run; saved to the Cloud_Folder__c cache at the end. */
    private List<Cloud_Folder__c> foldersToCache = new List<Cloud_Folder__c>();
    private Id documentToDelete;

    /**
     * Creates Pending Cloud_File__c rows, one per file → parent record.
     * Called by the ContentDocumentLink trigger handler (slice 4) and by scripts.
     */
    public static List<Cloud_File__c> createPendingRecords(Map<Id, Id> parentIdByDocumentId) {
        List<Cloud_File__c> rows = buildRecords(parentIdByDocumentId);
        Database.insert(rows, AccessLevel.SYSTEM_MODE);
        return rows;
    }

    /** The Pending rows without saving them, so the backfill can add its own values first. */
    public static List<Cloud_File__c> buildRecords(Map<Id, Id> parentIdByDocumentId) {
        // Account per object decides provider; the transfer job re-checks it before moving.
        // Name and size up front so the record page can show the file while it is moving.
        Map<Id, ContentDocument> documents = new Map<Id, ContentDocument>(
            [
                SELECT Id, Title, FileExtension, ContentSize, CreatedDate
                FROM ContentDocument
                WHERE Id IN :parentIdByDocumentId.keySet()
                WITH SYSTEM_MODE
            ]
        );
        List<Cloud_File__c> rows = new List<Cloud_File__c>();
        for (Id documentId : parentIdByDocumentId.keySet()) {
            Id parentId = parentIdByDocumentId.get(documentId);
            Cloud_File__c row = new Cloud_File__c(
                Status__c = STATUS_PENDING,
                Attempts__c = 0,
                Storage_Account__c = configuredAccountId(parentId),
                Provider__c = accountProvider(parentId),
                Parent_Record_Id__c = parentId,
                Source_Content_Document_Id__c = documentId
            );
            ContentDocument document = documents.get(documentId);
            if (document != null) {
                row.File_Name__c = fileName(document.Title, document.FileExtension).left(255);
                row.File_Extension__c = document.FileExtension == null ? null : document.FileExtension.left(40);
                row.Size_Bytes__c = document.ContentSize;
                row.Source_Created_Date__c = document.CreatedDate;
            }
            SObjectType parentType = parentId.getSObjectType();
            if (parentType == Lead.SObjectType) {
                row.Lead__c = parentId;
            } else if (parentType == Contact.SObjectType) {
                row.Contact__c = parentId;
            }
            rows.add(row);
        }
        return rows;
    }

    /**
     * Transfers one Cloud_File__c. Never throws for transfer problems: the outcome is written to the row
     * (Moved, Failed or Skipped). Returns the updated row, or null if it doesn't exist.
     */
    public Cloud_File__c transfer(Id cloudFileId) {
        List<Cloud_File__c> rows = [
            SELECT Id, Status__c, Attempts__c, Parent_Record_Id__c, Source_Content_Document_Id__c, Provider__c
            FROM Cloud_File__c
            WHERE Id = :cloudFileId
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            return null;
        }
        Cloud_File__c cloudFile = rows[0];

        try {
            setting = CloudConnectorSettings.get();
            if (!canProcess(cloudFile)) {
                return cloudFile;
            }
            cloudFile.Attempts__c = (cloudFile.Attempts__c == null ? 0 : cloudFile.Attempts__c) + 1;
            String objectName = ((Id) cloudFile.Parent_Record_Id__c).getSObjectType().getDescribe().getName();
            account = StorageRouting.accountFor(objectName);
            if (account == null) {
                setOutcome(
                    cloudFile,
                    STATUS_SKIPPED,
                    'Object ' + objectName + ' has no active storage account in the Cloud Connector app.'
                );
            } else {
                provider = StorageProviderFactory.create(account);
                moveFile(cloudFile);
            }
        } catch (Exception e) {
            setOutcome(cloudFile, STATUS_FAILED, e.getMessage());
        }

        saveResults(cloudFile);
        return cloudFile;
    }

    /**
     * Checks that the object's storage account is signed in and makes sure the object's folder exists and is
     * cached, so transfers running side by side don't each create it. Throws when the account can't be used.
     */
    public void prepareObjectFolder(String objectName) {
        account = StorageRouting.accountFor(objectName);
        if (account == null) {
            throw new StorageProviderException('Object ' + objectName + ' has no active storage account.');
        }
        provider = StorageProviderFactory.create(account);
        provider.getAccount();
        resolveObjectFolder(objectName, cachedFolders(new List<String>{ folderKey(objectName) }));
        saveFolderCache();
    }

    private Boolean canProcess(Cloud_File__c cloudFile) {
        Boolean retryable =
            cloudFile.Status__c == STATUS_PENDING ||
            cloudFile.Status__c == STATUS_QUEUED ||
            cloudFile.Status__c == STATUS_FAILED;
        Decimal attempts = cloudFile.Attempts__c == null ? 0 : cloudFile.Attempts__c;
        Boolean underLimit = setting.Max_Attempts__c == null || attempts < setting.Max_Attempts__c;
        return retryable && underLimit;
    }

    /** Callout phase. Fills the row in memory; no DML here. */
    private void moveFile(Cloud_File__c cloudFile) {
        cloudFile.Provider__c = account.Provider__c;
        cloudFile.Storage_Account__c = account.Id;
        Id parentId = (Id) cloudFile.Parent_Record_Id__c;
        String objectName = String.valueOf(parentId.getSObjectType());

        List<ContentVersion> versions = [
            SELECT Id, Title, FileExtension, ContentSize, Checksum, ContentDocumentId
            FROM ContentVersion
            WHERE ContentDocumentId = :cloudFile.Source_Content_Document_Id__c AND IsLatest = TRUE
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (versions.isEmpty()) {
            setOutcome(cloudFile, STATUS_SKIPPED, 'The Salesforce file no longer exists.');
            return;
        }
        ContentVersion version = versions[0];
        String fileName = fileName(version);
        String mimeType = MimeTypes.forExtension(version.FileExtension);
        cloudFile.Source_Content_Version_Id__c = version.Id;
        cloudFile.File_Name__c = fileName.left(255);
        cloudFile.File_Extension__c = version.FileExtension == null ? null : version.FileExtension.left(40);
        cloudFile.Mime_Type__c = mimeType;
        cloudFile.Size_Bytes__c = version.ContentSize;
        cloudFile.MD5_Checksum__c = version.Checksum;

        String reasonToStay = FileMoveRules.reasonsToStay(
                new Map<Id, Id>{ version.ContentDocumentId => parentId },
                setting.Max_File_Size_MB__c
            )
            .get(version.ContentDocumentId);
        if (reasonToStay != null) {
            setOutcome(cloudFile, STATUS_SKIPPED, reasonToStay);
            return;
        }

        String folderId = resolveRecordFolder(parentId, objectName);
        StorageFile stored = upload(version.Id, folderId, fileName, mimeType);
        if (stored.sizeBytes == null || String.isBlank(stored.md5)) {
            stored = provider.getFile(stored.id);
        }

        if (!stored.matches(version.ContentSize, version.Checksum)) {
            deleteQuietly(stored.id);
            setOutcome(
                cloudFile,
                STATUS_FAILED,
                'Verification failed. Expected size ' +
                    version.ContentSize +
                    ' and MD5 ' +
                    version.Checksum +
                    ', provider has size ' +
                    stored.sizeBytes +
                    ' and MD5 ' +
                    stored.md5 +
                    '. The uploaded copy was removed.'
            );
            return;
        }

        // Users must be able to open the link before the Salesforce copy goes away (ADR-0008).
        if (setting.Share_With_Link__c == true) {
            try {
                provider.shareWithLink(stored.id);
            } catch (Exception e) {
                deleteQuietly(stored.id);
                setOutcome(
                    cloudFile,
                    STATUS_FAILED,
                    'Uploaded, but sharing the link failed, so the uploaded copy was removed: ' + e.getMessage()
                );
                return;
            }
        }

        cloudFile.External_File_Id__c = stored.id;
        cloudFile.External_Folder_Id__c = folderId;
        cloudFile.Web_Url__c = stored.webUrl;
        cloudFile.Preview_Url__c = provider.getPreviewUrl(stored.id);
        cloudFile.Moved_On__c = System.now();
        setOutcome(cloudFile, STATUS_MOVED, null);
        if (setting.Delete_After_Verify__c == true) {
            documentToDelete = version.ContentDocumentId;
        }
    }

    /** Loads the file body in its own query so it is the only large value in heap. */
    private StorageFile upload(Id versionId, String folderId, String fileName, String mimeType) {
        Blob body = [SELECT VersionData FROM ContentVersion WHERE Id = :versionId WITH SYSTEM_MODE].VersionData;
        return provider.upload(folderId, fileName, mimeType, body);
    }

    /**
     * Folder layout per account: <account root>/<Object API name>/<Record name> - <Record Id>.
     * Both levels are cached in Cloud_Folder__c under Folder_Key__c = "<account Id>:<object or record>",
     * so renaming a record doesn't create a second folder, each account keeps its own folders, and we
     * don't search the provider every time.
     */
    private String resolveRecordFolder(Id parentId, String objectName) {
        String recordKey = folderKey(parentId);
        Map<String, Cloud_Folder__c> cache = cachedFolders(new List<String>{ folderKey(objectName), recordKey });
        String objectFolderId = resolveObjectFolder(objectName, cache);

        if (cache.containsKey(recordKey)) {
            return cache.get(recordKey).External_Folder_Id__c;
        }
        String recordFolderName = recordFolderName(parentId, objectName);
        String recordFolderId = provider.ensureFolder(objectFolderId, recordFolderName).id;
        cacheFolder(parentId, objectName, recordFolderId, objectName + '/' + recordFolderName);
        return recordFolderId;
    }

    private static Map<String, Cloud_Folder__c> cachedFolders(List<String> keys) {
        Map<String, Cloud_Folder__c> cache = new Map<String, Cloud_Folder__c>();
        for (Cloud_Folder__c folder : [
            SELECT Id, Folder_Key__c, External_Folder_Id__c
            FROM Cloud_Folder__c
            WHERE Folder_Key__c IN :keys
            WITH SYSTEM_MODE
        ]) {
            if (String.isNotBlank(folder.External_Folder_Id__c)) {
                cache.put(folder.Folder_Key__c, folder);
            }
        }
        return cache;
    }

    private String resolveObjectFolder(String objectName, Map<String, Cloud_Folder__c> cache) {
        if (cache.containsKey(folderKey(objectName))) {
            return cache.get(folderKey(objectName)).External_Folder_Id__c;
        }
        String folderId = provider.ensureFolder(account.Root_Folder_Id__c, objectName).id;
        cacheFolder(objectName, objectName, folderId, objectName);
        return folderId;
    }

    private String folderKey(String recordIdOrObjectName) {
        return account.Id + ':' + recordIdOrObjectName;
    }

    private void cacheFolder(String recordIdOrObjectName, String objectName, String externalId, String path) {
        foldersToCache.add(
            new Cloud_Folder__c(
                Folder_Key__c = folderKey(recordIdOrObjectName),
                Record_Id__c = recordIdOrObjectName.left(80),
                Object_Name__c = objectName,
                Storage_Account__c = account.Id,
                Provider__c = account.Provider__c,
                External_Folder_Id__c = externalId,
                Path__c = path.left(255)
            )
        );
    }

    /** Account configured for the record's object, or null when the object isn't configured. */
    private static Cloud_Storage_Account__c configuredAccount(Id parentId) {
        return StorageRouting.accountFor(parentId.getSObjectType().getDescribe().getName());
    }

    private static Id configuredAccountId(Id parentId) {
        Cloud_Storage_Account__c configured = configuredAccount(parentId);
        return configured == null ? null : configured.Id;
    }

    private static String accountProvider(Id parentId) {
        Cloud_Storage_Account__c configured = configuredAccount(parentId);
        return configured == null ? null : configured.Provider__c;
    }

    /** "<Name> - <Id>". Uses the object's name field, so it works for any enabled object. */
    private static String recordFolderName(Id parentId, String objectName) {
        String nameField = null;
        DescribeSObjectResult describe = parentId.getSObjectType().getDescribe(SObjectDescribeOptions.DEFERRED);
        for (SObjectField field : describe.fields.getMap().values()) {
            if (field.getDescribe().isNameField()) {
                nameField = field.getDescribe().getName();
                break;
            }
        }
        String name = null;
        if (nameField != null) {
            // objectName and nameField come from describe, not user input; escaped anyway.
            SObject record = Database.queryWithBinds(
                'SELECT ' +
                    String.escapeSingleQuotes(nameField) +
                    ' FROM ' +
                    String.escapeSingleQuotes(objectName) +
                    ' WHERE Id = :parentId LIMIT 1',
                new Map<String, Object>{ 'parentId' => parentId },
                AccessLevel.SYSTEM_MODE
            );
            name = (String) record.get(nameField);
        }
        String prefix = String.isBlank(name) ? '' : name.trim().left(MAX_FOLDER_NAME) + ' - ';
        return prefix + parentId;
    }

    private static String fileName(ContentVersion version) {
        return fileName(version.Title, version.FileExtension);
    }

    /** Title plus extension, without doubling it ("Notes.txt" + "txt" stays "Notes.txt"). */
    private static String fileName(String rawTitle, String extension) {
        String title = String.isBlank(rawTitle) ? 'file' : rawTitle;
        if (String.isBlank(extension) || title.toLowerCase().endsWith('.' + extension.toLowerCase())) {
            return title;
        }
        return title + '.' + extension;
    }

    private void deleteQuietly(String externalFileId) {
        try {
            provider.deleteFile(externalFileId);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not remove unverified upload ' + externalFileId + ': ' + e);
        }
    }

    private static void setOutcome(Cloud_File__c cloudFile, String status, String error) {
        cloudFile.Status__c = status;
        cloudFile.Error_Message__c = error == null ? null : error.abbreviate(MAX_ERROR_LENGTH);
    }

    /** Cache only: a failure here must not block the transfer result. */
    private void saveFolderCache() {
        if (!foldersToCache.isEmpty()) {
            Database.upsert(foldersToCache, Cloud_Folder__c.Folder_Key__c, false, AccessLevel.SYSTEM_MODE);
        }
    }

    /** DML phase. Row first, then the source delete, so a failed save never loses the file. */
    private void saveResults(Cloud_File__c cloudFile) {
        saveFolderCache();
        Database.update(cloudFile, AccessLevel.SYSTEM_MODE);

        if (documentToDelete != null) {
            Database.DeleteResult result = Database.delete(documentToDelete, false, AccessLevel.SYSTEM_MODE);
            if (!result.isSuccess()) {
                cloudFile.Error_Message__c = ('Moved and verified, but the Salesforce file could not be deleted: ' +
                    result.getErrors()[0].getMessage())
                    .abbreviate(MAX_ERROR_LENGTH);
                Database.update(cloudFile, AccessLevel.SYSTEM_MODE);
            }
        }
    }
}
