// End-to-end transfer check: attaches a small text file to the newest Contact, creates a Pending
// Cloud_File__c and enqueues the transfer job right away. Uses a Contact so Lead-file automation from
// other apps isn't involved. Check the result a few seconds later with:
//   sf data query -o MySDO -q "SELECT Name, Status__c, Error_Message__c, Web_Url__c, Preview_Url__c FROM Cloud_File__c ORDER BY CreatedDate DESC LIMIT 1"
// Person Account contacts are skipped: Salesforce links their files to the Account, not the Contact.
String personFilter = Schema.SObjectType.Contact.fields.getMap().containsKey('IsPersonAccount')
    ? ' WHERE IsPersonAccount = false'
    : '';
Contact contact = Database.query('SELECT Id, Name FROM Contact' + personFilter + ' ORDER BY CreatedDate DESC LIMIT 1');

ContentVersion version = new ContentVersion(
    Title = 'cfc-transfer-test-' + System.now().getTime(),
    PathOnClient = 'cfc-transfer-test.txt',
    VersionData = Blob.valueOf('Cloud File Connector transfer test ' + System.now()),
    FirstPublishLocationId = contact.Id
);
insert version;
version = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id];

// Pending row may already exist if the trigger is active; reuse it instead of creating a duplicate.
List<Cloud_File__c> rows = [
    SELECT Id
    FROM Cloud_File__c
    WHERE Source_Content_Document_Id__c = :version.ContentDocumentId
];
if (rows.isEmpty()) {
    rows = FileTransferService.createPendingRecords(new Map<Id, Id>{ version.ContentDocumentId => contact.Id });
    FileTransferQueueable.enqueue(new List<Id>{ rows[0].Id }, 0);
}

System.debug(
    'TRANSFER contact=' + contact.Name + ' document=' + version.ContentDocumentId + ' cloudFile=' + rows[0].Id
);
