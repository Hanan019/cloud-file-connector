@IsTest
private class FileTransferQueueableTest {
    @IsTest
    static void movesFirstFileAndChainsTheRest() {
        Cloud_Storage_Account__c account = TestDataFactory.configureGoogleDrive(null);
        Lead lead = TestDataFactory.createLead();
        TestDataFactory.cacheFolders(account.Id, 'Lead', lead.Id);
        Blob body = Blob.valueOf('first');
        ContentVersion first = TestDataFactory.createFile(lead.Id, 'First', 'txt', body);
        ContentVersion second = TestDataFactory.createFile(lead.Id, 'Second', 'txt', Blob.valueOf('second'));
        List<Cloud_File__c> rows = FileTransferService.createPendingRecords(
            new Map<Id, Id>{ first.ContentDocumentId => lead.Id, second.ContentDocumentId => lead.Id }
        );
        Map<Id, Cloud_File__c> byDocument = new Map<Id, Cloud_File__c>();
        for (Cloud_File__c row : rows) {
            byDocument.put(row.Source_Content_Document_Id__c, row);
        }
        Id firstRow = byDocument.get(first.ContentDocumentId).Id;
        Id secondRow = byDocument.get(second.ContentDocumentId).Id;
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock()
                .add(200, '{"id":"F1"}')
                .add(200, TestDataFactory.driveFileJson('F1', 'First.txt', body.size(), first.Checksum, 'REC'))
        );

        Test.startTest();
        Id jobId = FileTransferQueueable.enqueue(new List<Id>{ firstRow, secondRow }, 99);
        Test.stopTest();

        Assert.isNotNull(jobId);
        Assert.areEqual('Moved', [SELECT Status__c FROM Cloud_File__c WHERE Id = :firstRow].Status__c);
        Assert.areEqual(
            'Pending',
            [SELECT Status__c FROM Cloud_File__c WHERE Id = :secondRow].Status__c,
            'Second file runs in the chained job'
        );
    }

    @IsTest
    static void enqueueIgnoresEmptyInput() {
        Assert.isNull(FileTransferQueueable.enqueue(new List<Id>(), 2));
        Assert.isNull(FileTransferQueueable.enqueue(null, 2));
    }

    @IsTest
    static void emptyJobDoesNothing() {
        Test.startTest();
        System.enqueueJob(new FileTransferQueueable(null));
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Cloud_File__c]);
        Assert.areEqual(10, FileTransferQueueable.MAX_DELAY_MINUTES);
    }
}
