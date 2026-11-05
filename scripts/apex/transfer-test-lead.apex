// End-to-end transfer check: attaches a small text file to the newest Lead, creates a Pending
// Cloud_File__c and enqueues the transfer job. Check the result a minute later with:
//   sf data query -o MySDO -q "SELECT Name, Status__c, Error_Message__c, Web_Url__c FROM Cloud_File__c ORDER BY CreatedDate DESC LIMIT 1"
Lead lead = [SELECT Id, Name FROM Lead ORDER BY CreatedDate DESC LIMIT 1];

ContentVersion version = new ContentVersion(
    Title = 'cfc-transfer-test-' + System.now().getTime(),
    PathOnClient = 'cfc-transfer-test.txt',
    VersionData = Blob.valueOf('Cloud File Connector transfer test ' + System.now()),
    FirstPublishLocationId = lead.Id
);
insert version;
version = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id];

Cloud_File__c row = FileTransferService.createPendingRecords(
    new Map<Id, Id>{ version.ContentDocumentId => lead.Id }
)[0];
Id jobId = FileTransferQueueable.enqueue(new List<Id>{ row.Id }, 0);

System.debug(
    'TRANSFER lead=' +
        lead.Name +
        ' (' +
        lead.Id +
        ') document=' +
        version.ContentDocumentId +
        ' cloudFile=' +
        row.Id +
        ' job=' +
        jobId
);
