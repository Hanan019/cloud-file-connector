@IsTest
private class ContentDocumentLinkTriggerHandlerTest {
    private static final Blob BODY = Blob.valueOf('signed contract');

    /** Active settings and one account that receives Lead and Contact files. */
    private static Cloud_Connector_Setting__mdt activeSettings() {
        TestDataFactory.configureGoogleDrive(null);
        Cloud_Connector_Setting__mdt setting = CloudConnectorSettings.get();
        setting.Active__c = true;
        return setting;
    }

    /** Counts only this package's jobs; other automation in the org may enqueue its own. */
    private static Integer transferJobs() {
        return [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'FileTransferQueueable'];
    }

    private static List<Cloud_File__c> rowsFor(Id documentId) {
        return [
            SELECT Id, Status__c, Lead__c, Contact__c, Parent_Record_Id__c
            FROM Cloud_File__c
            WHERE Source_Content_Document_Id__c = :documentId
        ];
    }

    @IsTest
    static void attachingFileToLeadMovesItToDrive() {
        activeSettings();
        Lead lead = TestDataFactory.createLead();
        String md5 = TestDataFactory.md5(BODY);
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock()
                .add(200, '{"files":[{"id":"OBJ","name":"Lead"}]}')
                .add(200, '{"files":[{"id":"REC","name":"Ada Lovelace"}]}')
                .add(200, '{"id":"FILE1"}')
                .add(200, TestDataFactory.driveFileJson('FILE1', 'Contract.pdf', BODY.size(), md5, 'REC'))
        );

        Test.startTest();
        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Contract', 'pdf', BODY);
        Test.stopTest();

        List<Cloud_File__c> rows = rowsFor(version.ContentDocumentId);
        Assert.areEqual(1, rows.size());
        Assert.areEqual(FileTransferService.STATUS_MOVED, rows[0].Status__c);
        Assert.areEqual(lead.Id, rows[0].Lead__c);
        Assert.areEqual(0, [SELECT COUNT() FROM ContentDocument WHERE Id = :version.ContentDocumentId]);
    }

    @IsTest
    static void queuesOneJobWithPendingRow() {
        activeSettings();
        Contact contact = TestDataFactory.createContact();

        ContentVersion version = TestDataFactory.createFile(contact.Id, 'Id card', 'png', BODY);

        List<Cloud_File__c> rows = rowsFor(version.ContentDocumentId);
        Assert.areEqual(1, rows.size());
        Assert.areEqual(FileTransferService.STATUS_PENDING, rows[0].Status__c);
        Assert.areEqual(contact.Id, rows[0].Contact__c);
        Assert.areEqual(1, transferJobs(), 'Transfer job is enqueued');
    }

    @IsTest
    static void handles200LinksWithFixedQueriesAndOneJob() {
        // Calls the handler directly: inserting many real files would also run other apps' triggers,
        // which may not be bulk-safe, and their limits would hide ours.
        activeSettings();
        Contact contact = TestDataFactory.createContact();
        List<ContentDocumentLink> links = new List<ContentDocumentLink>();
        for (Integer i = 0; i < 200; i++) {
            Id documentId = Id.valueOf('069' + String.valueOf(i + 1).leftPad(12, '0'));
            links.add(new ContentDocumentLink(ContentDocumentId = documentId, LinkedEntityId = contact.Id));
        }
        Integer queriesBefore = Limits.getQueries();
        Integer dmlBefore = Limits.getDmlStatements();

        ContentDocumentLinkTriggerHandler.afterInsert(links);

        Assert.areEqual(
            4,
            Limits.getQueries() - queriesBefore,
            'Routing, notes, duplicates, file names: fixed for any batch size'
        );
        Assert.areEqual(1, Limits.getDmlStatements() - dmlBefore, 'One insert for all rows');
        Assert.areEqual(200, [SELECT COUNT() FROM Cloud_File__c WHERE Contact__c = :contact.Id]);
        Assert.areEqual(1, transferJobs(), 'One job for the whole batch');
    }

    @IsTest
    static void doesNothingWhenInactive() {
        CloudConnectorSettings.setForTest(TestDataFactory.googleDriveSettings()); // Active__c = false
        Lead lead = TestDataFactory.createLead();

        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Contract', 'pdf', BODY);

        Assert.areEqual(0, rowsFor(version.ContentDocumentId).size());
        Assert.areEqual(0, transferJobs());
    }

    @IsTest
    static void ignoresObjectsNotEnabled() {
        activeSettings();
        delete [SELECT Id FROM Cloud_Object_Setting__c WHERE Object_API_Name__c = 'Contact'];
        StorageRouting.reset();
        Contact contact = TestDataFactory.createContact();

        ContentVersion version = TestDataFactory.createFile(contact.Id, 'Id card', 'png', BODY);

        Assert.areEqual(0, rowsFor(version.ContentDocumentId).size());
    }

    @IsTest
    static void doesNotQueueTheSameFileTwice() {
        activeSettings();
        Lead first = TestDataFactory.createLead();
        Lead second = TestDataFactory.createLead();
        ContentVersion version = TestDataFactory.createFile(first.Id, 'Contract', 'pdf', BODY);

        insert new ContentDocumentLink(
            ContentDocumentId = version.ContentDocumentId,
            LinkedEntityId = second.Id,
            ShareType = 'V'
        );

        List<Cloud_File__c> rows = rowsFor(version.ContentDocumentId);
        Assert.areEqual(1, rows.size());
        Assert.areEqual(first.Id, rows[0].Parent_Record_Id__c);
    }

    @IsTest
    static void ignoresNotes() {
        // Dynamic: ContentNote exists only where Enhanced Notes is on, and the package must compile everywhere.
        Schema.SObjectType noteType = Schema.getGlobalDescribe().get('ContentNote');
        if (noteType == null) {
            return;
        }
        activeSettings();
        Lead lead = TestDataFactory.createLead();
        SObject note = noteType.newSObject();
        note.put('Title', 'Call notes');
        note.put('Content', Blob.valueOf('Called Ada.'));
        insert note;

        insert new ContentDocumentLink(ContentDocumentId = note.Id, LinkedEntityId = lead.Id, ShareType = 'V');

        Assert.areEqual(0, rowsFor(note.Id).size());
    }

    @IsTest
    static void missingSettingsNeverBlocksTheUpload() {
        CloudConnectorSettings.recordName = 'Does_Not_Exist';
        Lead lead = TestDataFactory.createLead();

        ContentVersion version = TestDataFactory.createFile(lead.Id, 'Contract', 'pdf', BODY);

        Assert.isNotNull(version.ContentDocumentId, 'File is saved even though settings are missing');
        Assert.areEqual(0, rowsFor(version.ContentDocumentId).size());
    }
}
