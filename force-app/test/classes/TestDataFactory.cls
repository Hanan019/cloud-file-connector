/**
 * Shared test data. Custom metadata can't be inserted, so settings are built in memory.
 */
@IsTest
public class TestDataFactory {
    public static final String TEST_NAMED_CREDENTIAL = 'Test_Drive_NC';

    public static final String TEST_EXTERNAL_CREDENTIAL = 'Test_Drive_EC';
    public static final String TEST_AUTH_PROVIDER = 'Test_Auth';

    /** Auth Providers the account service "finds" in tests (AuthProvider rows can't be created). */
    public static List<ConnectorSettingsService.Option> authProviderOptions() {
        return new List<ConnectorSettingsService.Option>{
            new ConnectorSettingsService.Option('Test Auth', TEST_AUTH_PROVIDER)
        };
    }

    /**
     * Global settings. Active__c and Share_With_Link__c are false so tests opt in to the trigger and the
     * sharing call. Accounts and object routing are records: see createAccount() / routeObject().
     */
    public static Cloud_Connector_Setting__mdt googleDriveSettings() {
        return new Cloud_Connector_Setting__mdt(
            DeveloperName = 'Test',
            Active__c = false,
            Delay_Minutes__c = 0,
            Share_With_Link__c = false,
            Max_File_Size_MB__c = 10,
            Max_Attempts__c = 3,
            Delete_After_Verify__c = true
        );
    }

    /** A Google Drive storage account that calls through TEST_NAMED_CREDENTIAL. */
    public static Cloud_Storage_Account__c createAccount(String rootFolderId) {
        Cloud_Storage_Account__c account = new Cloud_Storage_Account__c(
            Name = 'Test Drive',
            Provider__c = 'Google_Drive',
            Named_Credential__c = TEST_NAMED_CREDENTIAL,
            External_Credential__c = TEST_EXTERNAL_CREDENTIAL,
            Principal_Name__c = 'IntegrationUser',
            Root_Folder_Id__c = rootFolderId,
            Managed_By_App__c = true
        );
        insert account;
        return account;
    }

    /** Sends an object's files to the account. */
    public static Cloud_Object_Setting__c routeObject(String objectApiName, Id accountId) {
        Cloud_Object_Setting__c setting = new Cloud_Object_Setting__c(
            Name = objectApiName,
            Object_API_Name__c = objectApiName,
            Storage_Account__c = accountId,
            Active__c = true
        );
        insert setting;
        StorageRouting.reset();
        return setting;
    }

    /** Settings + one account that receives Lead and Contact files. Returns the account. */
    public static Cloud_Storage_Account__c configureGoogleDrive(String rootFolderId) {
        CloudConnectorSettings.setForTest(googleDriveSettings());
        Cloud_Storage_Account__c account = createAccount(rootFolderId);
        routeObject('Lead', account.Id);
        routeObject('Contact', account.Id);
        return account;
    }

    /** Pre-filled folder cache so tests don't need folder callouts. */
    public static void cacheFolders(Id accountId, String objectApiName, Id recordId) {
        insert new List<Cloud_Folder__c>{
            new Cloud_Folder__c(
                Folder_Key__c = accountId + ':' + objectApiName,
                Record_Id__c = objectApiName,
                Storage_Account__c = accountId,
                External_Folder_Id__c = 'OBJ'
            ),
            new Cloud_Folder__c(
                Folder_Key__c = accountId + ':' + recordId,
                Record_Id__c = recordId,
                Storage_Account__c = accountId,
                External_Folder_Id__c = 'REC'
            )
        };
    }

    /**
     * Standard User, optionally with one permission set. Users and permission set assignments are setup
     * objects, so they are created in their own runAs block (avoids mixed DML with record data).
     */
    public static User createUser(String alias, String permissionSetName) {
        User user = new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]
            .Id,
            LastName = alias,
            Email = alias + '@example.com',
            Username = alias + '.' + System.currentTimeMillis() + '@example.com',
            Alias = alias.left(8),
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert user;
            if (permissionSetName != null) {
                insert new PermissionSetAssignment(
                    AssigneeId = user.Id,
                    PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = :permissionSetName]
                    .Id
                );
            }
        }
        return user;
    }

    public static Lead createLead() {
        Lead record = new Lead(FirstName = 'Ada', LastName = 'Lovelace', Company = 'Analytical Engines');
        insert fillRequiredFields(record);
        return record;
    }

    public static Contact createContact() {
        Contact record = new Contact(FirstName = 'Alan', LastName = 'Turing');
        insert fillRequiredFields(record);
        return record;
    }

    /**
     * Subscriber orgs can make custom fields on standard objects required. Fill any required,
     * still-empty field with a valid dummy value so our tests don't break on install.
     */
    public static SObject fillRequiredFields(SObject record) {
        Map<String, Object> populated = record.getPopulatedFieldsAsMap();
        for (SObjectField field : record.getSObjectType().getDescribe().fields.getMap().values()) {
            DescribeFieldResult d = field.getDescribe();
            if (!d.isCreateable() || d.isNillable() || d.isDefaultedOnCreate() || populated.containsKey(d.getName())) {
                continue;
            }
            Object value = dummyValue(d);
            if (value != null) {
                record.put(field, value);
            }
        }
        return record;
    }

    private static Object dummyValue(DescribeFieldResult d) {
        switch on d.getType() {
            when PICKLIST, MULTIPICKLIST {
                for (PicklistEntry entry : d.getPicklistValues()) {
                    if (entry.isActive()) {
                        return entry.getValue();
                    }
                }
                return null;
            }
            when STRING, TEXTAREA, PHONE {
                return 'Test'.left(d.getLength());
            }
            when EMAIL {
                return 'test@example.com';
            }
            when URL {
                return 'https://example.com';
            }
            when DOUBLE, CURRENCY, PERCENT {
                return 1;
            }
            when INTEGER {
                return 1;
            }
            when DATE {
                return Date.today();
            }
            when DATETIME {
                return Datetime.now();
            }
            when else {
                return null; // lookups etc. can't be invented
            }
        }
    }

    /** Inserts a file attached to the parent record. Returns the version with ContentDocumentId, size and checksum. */
    public static ContentVersion createFile(Id parentId, String title, String extension, Blob body) {
        ContentVersion version = new ContentVersion(
            Title = title,
            PathOnClient = title + '.' + extension,
            VersionData = body,
            FirstPublishLocationId = parentId
        );
        insert version;
        return [
            SELECT Id, ContentDocumentId, ContentSize, Checksum, FileExtension, Title
            FROM ContentVersion
            WHERE Id = :version.Id
        ];
    }

    public static String md5(Blob body) {
        return EncodingUtil.convertToHex(Crypto.generateDigest('MD5', body));
    }

    /** Drive v3 file JSON as returned with FILE_FIELDS. */
    public static String driveFileJson(String id, String name, Long size, String md5, String parentId) {
        return JSON.serialize(
            new Map<String, Object>{
                'id' => id,
                'name' => name,
                'mimeType' => 'text/plain',
                'size' => String.valueOf(size),
                'md5Checksum' => md5,
                'webViewLink' => 'https://drive.example/' + id,
                'parents' => new List<String>{ parentId }
            }
        );
    }

    public static String driveErrorJson(Integer code, String message) {
        return JSON.serialize(
            new Map<String, Object>{ 'error' => new Map<String, Object>{ 'code' => code, 'message' => message } }
        );
    }
}
