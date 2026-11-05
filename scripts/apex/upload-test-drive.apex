// Uploads a small test file to Google Drive through IStorageProvider and verifies size + MD5.
// Expected: "UPLOAD OK verified=true" plus the Drive link.
// Set deleteAfter = true to remove the test file again.
Boolean deleteAfter = false;

Cloud_Connector_Setting__mdt setting = CloudConnectorSettings.get();
IStorageProvider provider = StorageProviderFactory.create(setting);

StorageFolder folder = provider.ensureFolder(setting.Root_Folder_Id__c, 'Cloud File Connector Smoke Test');
Blob body = Blob.valueOf('Cloud File Connector upload test ' + System.now());
String md5 = EncodingUtil.convertToHex(Crypto.generateDigest('MD5', body));

StorageFile uploaded = provider.upload(folder.id, 'smoke-' + System.now().getTime() + '.txt', 'text/plain', body);
StorageFile stored = provider.getFile(uploaded.id);
Boolean verified = stored.matches(body.size(), md5);

System.debug(
    'UPLOAD OK verified=' + verified + ' folder=' + folder.id + ' file=' + stored.id + ' size=' + stored.sizeBytes
);
System.debug('LINK ' + stored.webUrl);
System.debug('PREVIEW ' + provider.getPreviewUrl(stored.id));

if (deleteAfter) {
    provider.deleteFile(stored.id);
    System.debug('DELETED ' + stored.id);
}
