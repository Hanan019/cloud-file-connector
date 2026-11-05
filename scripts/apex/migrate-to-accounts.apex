// One-time migration for orgs set up before ADR-0011 (e.g. MySDO): registers the existing
// Named Credential as storage account #1, routes Lead and Contact to it, and fills the new
// folder cache key and file account lookups. Safe to run twice.
// Usage: sf apex run --target-org MySDO --file scripts/apex/migrate-to-accounts.apex
String namedCredential = 'Google_Drive';
String externalCredential = 'Google_Drive_EC';
List<String> objects = new List<String>{ 'Lead', 'Contact' };

List<Cloud_Storage_Account__c> existing = [
    SELECT Id
    FROM Cloud_Storage_Account__c
    WHERE Named_Credential__c = :namedCredential
];
Cloud_Storage_Account__c account;
if (existing.isEmpty()) {
    account = new Cloud_Storage_Account__c(
        Name = 'Google Drive',
        Provider__c = 'Google_Drive',
        Named_Credential__c = namedCredential,
        External_Credential__c = externalCredential,
        Principal_Name__c = 'IntegrationUser',
        Managed_By_App__c = false // created by hand in Setup: removing the account keeps them
    );
    insert account;
} else {
    account = existing[0];
}

List<Cloud_Object_Setting__c> settings = new List<Cloud_Object_Setting__c>();
for (String objectName : objects) {
    settings.add(
        new Cloud_Object_Setting__c(
            Name = Schema.getGlobalDescribe().get(objectName).getDescribe().getLabel(),
            Object_API_Name__c = objectName,
            Storage_Account__c = account.Id,
            Active__c = true
        )
    );
}
upsert settings Object_API_Name__c;

List<Cloud_Folder__c> folders = [
    SELECT Id, Record_Id__c
    FROM Cloud_Folder__c
    WHERE Folder_Key__c = NULL AND Record_Id__c != NULL
];
for (Cloud_Folder__c folder : folders) {
    folder.Folder_Key__c = account.Id + ':' + folder.Record_Id__c;
    folder.Storage_Account__c = account.Id;
}
update folders;

List<Cloud_File__c> files = [SELECT Id FROM Cloud_File__c WHERE Storage_Account__c = NULL];
for (Cloud_File__c file : files) {
    file.Storage_Account__c = account.Id;
}
update files;

System.debug(
    'MIGRATED account=' +
        account.Id +
        ' objects=' +
        settings.size() +
        ' folders=' +
        folders.size() +
        ' files=' +
        files.size()
);
