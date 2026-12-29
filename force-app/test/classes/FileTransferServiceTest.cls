@IsTest
private class FileTransferServiceTest {
    private static final Blob BODY = Blob.valueOf('%PDF-1.4 quote for Ada');

    private static Cloud_Storage_Account__c account;

    /** Settings + a Google Drive account (root ROOT1) that receives Lead and Contact files. */
    private static Cloud_Connector_Setting__mdt useSettings() {
        account = TestDataFactory.configureGoogleDrive('ROOT1');
        return CloudConnectorSettings.get();
    }

    private static Cloud_File__c pendingFor(ContentVersion version, Id parentId) {
        return FileTransferService.createPendingRecords(new Map<Id, Id>{ version.ContentDocumentId => parentId })[0];
    }

    private static Cloud_File__c reload(Id cloudFileId) {
        return [
            SELECT
                Status__c,
                Attempts__c,
                Error_Message__c,
                External_File_Id__c,
                External_Folder_Id__c,
                Web_Url__c,
                Preview_Url__c,
                File_Name__c,
                File_Extension__c,
                Mime_Type__c,
                Size_Bytes__c,
                MD5_Checksum__c,
                Moved_On__c,
                Provider__c,
                Source_Content_Version_Id__c
            FROM Cloud_File__c
            WHERE Id = :cloudFileId
        ];
    }

    private static Boolean documentExists(Id documentId) {
        return [SELECT COUNT() FROM ContentDocument WHERE Id = :documentId] > 0;
    }

    private static String uploadedJson(String fileId, Blob body, String md5) {
        return TestDataFactory.driveFileJson(fileId, 'Quote.pdf', body.size(), md5, 'RECFOLDER');
    }

    @IsTest
    static void movesLeadFileVerifiesDeletesAndRecords() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock()
            .add(200, '{"files":[{"id":"OBJFOLDER","name":"Lead"}]}') // object folder exists
            .add(200, '{"files":[]}') // record folder missing
            .add(200, '{"id":"RECFOLDER","name":"Ada Lovelace"}') // record folder created
            .add(200, '{"id":"FILE1"}') // metadata created
            .add(200, uploadedJson('FILE1', BODY, version.Checksum)); // bytes uploaded
        Test.setMock(HttpCalloutMock.class, m);

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_MOVED, result.Status__c, 'Error: ' + result.Error_Message__c);
        Assert.isNull(result.Error_Message__c);
        Assert.areEqual(1, result.Attempts__c);
        Assert.areEqual('FILE1', result.External_File_Id__c);
        Assert.areEqual('RECFOLDER', result.External_Folder_Id__c);
        Assert.areEqual('https://drive.example/FILE1', result.Web_Url__c);
        Assert.areEqual('Quote.pdf', result.File_Name__c);
        Assert.areEqual('pdf', result.File_Extension__c);
        Assert.areEqual('application/pdf', result.Mime_Type__c);
        Assert.areEqual(BODY.size(), result.Size_Bytes__c);
        Assert.areEqual(version.Checksum, result.MD5_Checksum__c);
        Assert.areEqual(version.Id, result.Source_Content_Version_Id__c);
        Assert.areEqual('Google_Drive', result.Provider__c);
        Assert.isNotNull(result.Moved_On__c);
        Assert.areEqual('https://drive.google.com/file/d/FILE1/preview', result.Preview_Url__c);
        Assert.isFalse(documentExists(version.ContentDocumentId), 'Verified file must be deleted from Salesforce');

        String objectQuery = EncodingUtil.urlDecode(m.requests[0].getEndpoint(), 'UTF-8');
        Assert.isTrue(objectQuery.contains('name = \'Lead\''), objectQuery);
        Assert.isTrue(
            objectQuery.contains('\'ROOT1\' in parents'),
            'Object folder goes under the root: ' + objectQuery
        );
        Map<String, Object> folderBody = (Map<String, Object>) JSON.deserializeUntyped(m.requests[2].getBody());
        Assert.areEqual('Ada Lovelace - ' + lead.Id, folderBody.get('name'));
        Assert.areEqual('OBJFOLDER', ((List<Object>) folderBody.get('parents'))[0]);
        Assert.areEqual('application/pdf', m.requests[4].getHeader('Content-Type'));
        Assert.areEqual(BODY.toString(), m.requests[4].getBodyAsBlob().toString());

        Map<String, Cloud_Folder__c> folders = new Map<String, Cloud_Folder__c>();
        for (Cloud_Folder__c f : [SELECT Record_Id__c, External_Folder_Id__c, Path__c FROM Cloud_Folder__c]) {
            folders.put(f.Record_Id__c, f);
        }
        Assert.areEqual('OBJFOLDER', folders.get('Lead').External_Folder_Id__c);
        Assert.areEqual('RECFOLDER', folders.get(lead.Id).External_Folder_Id__c);
        Assert.areEqual('Lead/Ada Lovelace - ' + lead.Id, folders.get(lead.Id).Path__c);
    }

    @IsTest
    static void cachesFoldersPerAccountWithoutTouchingOtherAccounts() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        // Folders cached earlier for another account (same object and record, different key).
        insert new List<Cloud_Folder__c>{
            new Cloud_Folder__c(Folder_Key__c = 'OTHER:Lead', Record_Id__c = 'Lead', External_Folder_Id__c = 'OLDOBJ'),
            new Cloud_Folder__c(
                Folder_Key__c = 'OTHER:' + lead.Id,
                Record_Id__c = lead.Id,
                External_Folder_Id__c = 'OLDREC'
            )
        };
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock()
                .add(200, '{"files":[{"id":"OBJFOLDER","name":"Lead"}]}')
                .add(200, '{"files":[]}')
                .add(200, '{"id":"RECFOLDER","name":"Ada Lovelace"}')
                .add(200, '{"id":"FILE1"}')
                .add(200, uploadedJson('FILE1', BODY, version.Checksum))
        );

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Map<String, String> folderIds = new Map<String, String>();
        for (Cloud_Folder__c f : [SELECT Folder_Key__c, External_Folder_Id__c FROM Cloud_Folder__c]) {
            folderIds.put(f.Folder_Key__c, f.External_Folder_Id__c);
        }
        Assert.areEqual(4, folderIds.size(), 'One cache row per account and folder: ' + folderIds);
        Assert.areEqual('OLDOBJ', folderIds.get('OTHER:Lead'));
        Assert.areEqual('OLDREC', folderIds.get('OTHER:' + lead.Id));
        Assert.areEqual('OBJFOLDER', folderIds.get(account.Id + ':Lead'));
        Assert.areEqual('RECFOLDER', folderIds.get(account.Id + ':' + lead.Id));
    }

    @IsTest
    static void usesCachedFoldersWithoutSearching() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        TestDataFactory.cacheFolders(account.Id, 'Lead', lead.Id);
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock()
            .add(200, '{"id":"FILE2"}')
            .add(200, uploadedJson('FILE2', BODY, version.Checksum));
        Test.setMock(HttpCalloutMock.class, m);

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Assert.areEqual(FileTransferService.STATUS_MOVED, reload(pending.Id).Status__c);
        Assert.areEqual(2, m.requests.size(), 'Cached folders need no folder callouts');
        Map<String, Object> meta = (Map<String, Object>) JSON.deserializeUntyped(m.requests[0].getBody());
        Assert.areEqual('REC', ((List<Object>) meta.get('parents'))[0]);
    }

    private static Lead leadWithCachedFolders() {
        Lead lead = TestDataFactory.createLead();
        TestDataFactory.cacheFolders(account.Id, 'Lead', lead.Id);
        return lead;
    }

    @IsTest
    static void sharesFileWithLinkBeforeDeletingSource() {
        Cloud_Connector_Setting__mdt setting = useSettings();
        setting.Share_With_Link__c = true;
        Lead lead = leadWithCachedFolders();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock()
            .add(200, '{"id":"FILE9"}')
            .add(200, uploadedJson('FILE9', BODY, version.Checksum))
            .add(200, '{"id":"anyoneWithLink"}');
        Test.setMock(HttpCalloutMock.class, m);

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_MOVED, result.Status__c, 'Error: ' + result.Error_Message__c);
        Assert.areEqual('https://drive.google.com/file/d/FILE9/preview', result.Preview_Url__c);
        Assert.isTrue(m.requests[2].getEndpoint().endsWith('/drive/v3/files/FILE9/permissions?fields=id'));
        Assert.areEqual(0, [SELECT COUNT() FROM ContentDocument WHERE Id = :version.ContentDocumentId]);
    }

    @IsTest
    static void sharingFailureRemovesUploadAndKeepsFile() {
        Cloud_Connector_Setting__mdt setting = useSettings();
        setting.Share_With_Link__c = true;
        Lead lead = leadWithCachedFolders();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock()
            .add(200, '{"id":"FILE10"}')
            .add(200, uploadedJson('FILE10', BODY, version.Checksum))
            .add(403, TestDataFactory.driveErrorJson(403, 'Sharing is restricted by the domain admin'))
            .add(204, null);
        Test.setMock(HttpCalloutMock.class, m);

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_FAILED, result.Status__c);
        Assert.isTrue(result.Error_Message__c.contains('Sharing is restricted'), result.Error_Message__c);
        Assert.isNull(result.External_File_Id__c);
        Assert.areEqual('DELETE', m.requests[3].getMethod(), 'Unshared upload is removed');
        Assert.isTrue(documentExists(version.ContentDocumentId), 'File stays in Salesforce');
    }

    @IsTest
    static void contactFileFallsBackToGetFileWhenUploadHasNoChecksum() {
        Cloud_Connector_Setting__mdt setting = useSettings();
        setting.Delete_After_Verify__c = false;
        Contact contact = TestDataFactory.createContact();
        TestDataFactory.cacheFolders(account.Id, 'Contact', contact.Id);
        ContentVersion version = TestDataFactory.createFile(contact.Id, 'Notes.txt', 'txt', BODY);
        Cloud_File__c pending = pendingFor(version, contact.Id);
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock()
            .add(200, '{"id":"FILE3"}')
            .add(200, '{"id":"FILE3"}')
            .add(200, uploadedJson('FILE3', BODY, version.Checksum.toUpperCase()));
        Test.setMock(HttpCalloutMock.class, m);

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_MOVED, result.Status__c, 'Error: ' + result.Error_Message__c);
        Assert.areEqual('Notes.txt', result.File_Name__c, 'Extension is not added twice');
        Assert.areEqual('GET', m.requests[2].getMethod());
        Assert.isTrue(documentExists(version.ContentDocumentId), 'Delete_After_Verify__c = false keeps the file');
        Assert.areEqual(contact.Id, [SELECT Contact__c FROM Cloud_File__c WHERE Id = :pending.Id].Contact__c);
    }

    @IsTest
    static void checksumMismatchRemovesUploadAndKeepsFile() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        TestDataFactory.cacheFolders(account.Id, 'Lead', lead.Id);
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock()
            .add(200, '{"id":"FILE4"}')
            .add(200, uploadedJson('FILE4', BODY, 'ffffffffffffffffffffffffffffffff'))
            .add(204, null);
        Test.setMock(HttpCalloutMock.class, m);

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_FAILED, result.Status__c);
        Assert.isTrue(result.Error_Message__c.startsWith('Verification failed'), result.Error_Message__c);
        Assert.isNull(result.External_File_Id__c);
        Assert.areEqual('DELETE', m.requests[2].getMethod(), 'Unverified upload is removed');
        Assert.isTrue(documentExists(version.ContentDocumentId), 'Unverified file must stay in Salesforce');
    }

    @IsTest
    static void checksumMismatchStillFailsWhenCleanupFails() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        TestDataFactory.cacheFolders(account.Id, 'Lead', lead.Id);
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock()
                .add(200, '{"id":"FILE5"}')
                .add(200, TestDataFactory.driveFileJson('FILE5', 'Quote.pdf', 1, version.Checksum, 'REC'))
                .add(500, TestDataFactory.driveErrorJson(500, 'boom'))
        );

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Assert.areEqual(FileTransferService.STATUS_FAILED, reload(pending.Id).Status__c);
        Assert.isTrue(documentExists(version.ContentDocumentId));
    }

    @IsTest
    static void providerErrorMarksFailedAndKeepsFile() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock().add(401, TestDataFactory.driveErrorJson(401, 'Invalid Credentials'))
        );

        Test.startTest();
        new FileTransferService().transfer(pending.Id);
        Test.stopTest();

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_FAILED, result.Status__c);
        Assert.areEqual('Google Drive error 401: Invalid Credentials', result.Error_Message__c);
        Assert.areEqual(1, result.Attempts__c);
        Assert.isTrue(documentExists(version.ContentDocumentId));
        Assert.areEqual(0, [SELECT COUNT() FROM Cloud_Folder__c], 'Nothing cached when the run failed early');
    }

    @IsTest
    static void skipsFilesOverSizeCap() {
        Cloud_Connector_Setting__mdt setting = useSettings();
        setting.Max_File_Size_MB__c = 0;
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);

        new FileTransferService().transfer(pending.Id);

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_SKIPPED, result.Status__c);
        Assert.isTrue(result.Error_Message__c.contains('larger than'), result.Error_Message__c);
        Assert.areEqual(BODY.size(), result.Size_Bytes__c, 'Metadata is still recorded');
        Assert.isTrue(documentExists(version.ContentDocumentId));
    }

    @IsTest
    static void skipsFilesSharedWithOtherRecords() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        Contact contact = TestDataFactory.createContact();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        insert new ContentDocumentLink(
            ContentDocumentId = version.ContentDocumentId,
            LinkedEntityId = contact.Id,
            ShareType = 'V'
        );
        Cloud_File__c pending = pendingFor(version, lead.Id);

        new FileTransferService().transfer(pending.Id);

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_SKIPPED, result.Status__c);
        Assert.isTrue(result.Error_Message__c.contains('other records'), result.Error_Message__c);
        Assert.isTrue(documentExists(version.ContentDocumentId));
    }

    /** Only the latest version would be uploaded; deleting the file would lose the older ones. */
    @IsTest
    static void skipsFilesWithOlderVersions() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        insert new ContentVersion(
            ContentDocumentId = version.ContentDocumentId,
            Title = 'Quote',
            PathOnClient = 'Quote.pdf',
            VersionData = Blob.valueOf('second version')
        );
        Cloud_File__c pending = pendingFor(version, lead.Id);
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock();
        Test.setMock(HttpCalloutMock.class, m);

        new FileTransferService().transfer(pending.Id);

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_SKIPPED, result.Status__c);
        Assert.isTrue(result.Error_Message__c.contains('older versions'), result.Error_Message__c);
        Assert.areEqual(0, m.requests.size(), 'Nothing may be uploaded');
        Assert.isTrue(documentExists(version.ContentDocumentId));
    }

    @IsTest
    static void skipsObjectsNotEnabled() {
        useSettings();
        delete [SELECT Id FROM Cloud_Object_Setting__c WHERE Object_API_Name__c = 'Lead'];
        StorageRouting.reset();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);

        new FileTransferService().transfer(pending.Id);

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_SKIPPED, result.Status__c);
        Assert.isTrue(result.Error_Message__c.contains('no active storage account'), result.Error_Message__c);
    }

    @IsTest
    static void skipsWhenSourceFileIsGone() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        delete new ContentDocument(Id = version.ContentDocumentId);

        new FileTransferService().transfer(pending.Id);

        Assert.areEqual(FileTransferService.STATUS_SKIPPED, reload(pending.Id).Status__c);
    }

    @IsTest
    static void doesNotRetryPastMaxAttemptsOrMovedRows() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c failed = pendingFor(version, lead.Id);
        failed.Status__c = FileTransferService.STATUS_FAILED;
        failed.Attempts__c = 3;
        update failed;

        Cloud_File__c result = new FileTransferService().transfer(failed.Id);

        Assert.areEqual(3, result.Attempts__c, 'No callout mock set: any callout would fail the test');
        Assert.areEqual(FileTransferService.STATUS_FAILED, reload(failed.Id).Status__c);

        failed.Status__c = FileTransferService.STATUS_MOVED;
        failed.Attempts__c = 1;
        update failed;
        Assert.areEqual(1, new FileTransferService().transfer(failed.Id).Attempts__c);
    }

    @IsTest
    static void unsupportedProviderMarksFailed() {
        useSettings();
        account.Provider__c = 'SharePoint';
        update account;
        StorageRouting.reset();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);

        new FileTransferService().transfer(pending.Id);

        Cloud_File__c result = reload(pending.Id);
        Assert.areEqual(FileTransferService.STATUS_FAILED, result.Status__c);
        Assert.isTrue(result.Error_Message__c.contains('Unsupported storage provider'));
    }

    @IsTest
    static void unknownIdReturnsNull() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);
        Cloud_File__c pending = pendingFor(version, lead.Id);
        delete pending;

        Assert.isNull(new FileTransferService().transfer(pending.Id));
    }

    @IsTest
    static void createPendingRecordsSetsLookups() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Quote', 'pdf', BODY);

        Cloud_File__c row = pendingFor(version, lead.Id);

        row = [
            SELECT
                Status__c,
                Lead__c,
                Contact__c,
                Parent_Record_Id__c,
                Source_Content_Document_Id__c,
                Attempts__c,
                File_Name__c,
                File_Extension__c,
                Size_Bytes__c
            FROM Cloud_File__c
            WHERE Id = :row.Id
        ];
        Assert.areEqual(FileTransferService.STATUS_PENDING, row.Status__c);
        Assert.areEqual(lead.Id, row.Lead__c);
        Assert.isNull(row.Contact__c);
        Assert.areEqual(lead.Id, row.Parent_Record_Id__c);
        Assert.areEqual(version.ContentDocumentId, row.Source_Content_Document_Id__c);
        Assert.areEqual(0, row.Attempts__c);
        Assert.areEqual('Quote.pdf', row.File_Name__c, 'Name is known while the file is moving');
        Assert.areEqual('pdf', row.File_Extension__c);
        Assert.areEqual(BODY.size(), row.Size_Bytes__c);
    }
}
