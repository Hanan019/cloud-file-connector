@IsTest
private class StorageProviderFactoryTest {
    @IsTest
    static void createsGoogleDriveProviderFromSettings() {
        CloudConnectorSettings.setForTest(TestDataFactory.googleDriveSettings());

        IStorageProvider p = StorageProviderFactory.create();

        Assert.isInstanceOfType(p, GoogleDriveProvider.class);
    }

    @IsTest
    static void rejectsUnsupportedProvider() {
        try {
            StorageProviderFactory.create(TestDataFactory.settings('SharePoint', 'X'));
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.isTrue(e.getMessage().contains('Unsupported storage provider: SharePoint'));
        }
    }

    @IsTest
    static void requiresNamedCredential() {
        try {
            StorageProviderFactory.create(TestDataFactory.settings(StorageProviderFactory.GOOGLE_DRIVE, null));
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.isTrue(e.getMessage().contains('Named_Credential__c'));
        }
    }
}
