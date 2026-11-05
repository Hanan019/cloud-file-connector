// Checks the Google Drive Named Credential end to end.
// Expected: "SMOKE 200" followed by the integration Gmail user and storage quota.
HttpRequest r = new HttpRequest();
r.setEndpoint('callout:Google_Drive/drive/v3/about?fields=user,storageQuota');
r.setMethod('GET');
HttpResponse res = new Http().send(r);
System.debug('SMOKE ' + res.getStatusCode() + ' ' + res.getBody());
