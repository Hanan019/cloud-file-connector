// Checks the Google Drive Named Credential from Cloud_Connector_Setting__mdt end to end.
// Expected: "SMOKE 200" followed by the integration Google user and storage quota.
String namedCredential = CloudConnectorSettings.get().Named_Credential__c;
HttpRequest r = new HttpRequest();
r.setEndpoint('callout:' + namedCredential + '/drive/v3/about?fields=user,storageQuota');
r.setMethod('GET');
HttpResponse res = new Http().send(r);
System.debug('SMOKE ' + namedCredential + ' ' + res.getStatusCode() + ' ' + res.getBody());
