// Checks the first storage account's Named Credential end to end (ADR-0011).
// Expected: "SMOKE <named credential> 200" followed by the Google user and storage quota.
Cloud_Storage_Account__c account = [
    SELECT Named_Credential__c
    FROM Cloud_Storage_Account__c
    ORDER BY CreatedDate
    LIMIT 1
];
HttpRequest r = new HttpRequest();
r.setEndpoint('callout:' + account.Named_Credential__c + '/drive/v3/about?fields=user,storageQuota');
r.setMethod('GET');
HttpResponse res = new Http().send(r);
System.debug('SMOKE ' + account.Named_Credential__c + ' ' + res.getStatusCode() + ' ' + res.getBody());
