@IsTest
private class StorageProviderFactoryTest {
    private static Cloud_Storage_Account__c account(String provider, String namedCredential) {
        return new Cloud_Storage_Account__c(Provider__c = provider, Named_Credential__c = namedCredential);
    }

    @IsTest
    static void createsGoogleDriveProviderForAccount() {
        IStorageProvider p = StorageProviderFactory.create(account('Google_Drive', 'Any_NC'));
        Assert.isInstanceOfType(p, GoogleDriveProvider.class);
    }

    @IsTest
    static void rejectsUnsupportedProvider() {
        try {
            StorageProviderFactory.create(account('SharePoint', 'X'));
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.isTrue(e.getMessage().contains('Unsupported storage provider: SharePoint'));
        }
        try {
            StorageProviderFactory.credentialTemplate('SharePoint');
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.isTrue(e.getMessage().contains('SharePoint'));
        }
    }

    @IsTest
    static void requiresNamedCredential() {
        for (
            Cloud_Storage_Account__c invalid : new List<Cloud_Storage_Account__c>{ null, account('Google_Drive', ' ') }
        ) {
            try {
                StorageProviderFactory.create(invalid);
                Assert.fail('Expected StorageProviderException');
            } catch (StorageProviderException e) {
                Assert.isTrue(e.getMessage().contains('Named Credential'));
            }
        }
    }

    @IsTest
    static void googleTemplateUsesLeastPrivilegeScope() {
        StorageCredentialTemplate template = StorageProviderFactory.credentialTemplate('Google_Drive');
        Assert.areEqual('https://www.googleapis.com', template.calloutUrl);
        Assert.isTrue(template.scope.contains('auth/drive.file'), 'drive.file only');
        Assert.isTrue(template.scope.startsWith('openid'), 'openid is needed for the id_token');
        Assert.isTrue(StorageProviderFactory.isSupported('Google_Drive'));
        Assert.isFalse(StorageProviderFactory.isSupported('SharePoint'));
    }
}
