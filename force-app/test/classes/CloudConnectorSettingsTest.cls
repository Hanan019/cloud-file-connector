@IsTest
private class CloudConnectorSettingsTest {
    @IsTest
    static void readsDefaultRecordAndCachesIt() {
        Cloud_Connector_Setting__mdt first = CloudConnectorSettings.get();

        Assert.areEqual('Default', first.DeveloperName);
        Assert.isNotNull(first.Max_Attempts__c);
        Assert.isTrue(first === CloudConnectorSettings.get(), 'Second call should use the cache');
    }

    @IsTest
    static void setForTestOverridesRecord() {
        Cloud_Connector_Setting__mdt fake = TestDataFactory.googleDriveSettings();
        CloudConnectorSettings.setForTest(fake);

        Assert.isTrue(fake === CloudConnectorSettings.get());
    }

    @IsTest
    static void missingRecordThrows() {
        CloudConnectorSettings.recordName = 'Does_Not_Exist';
        try {
            CloudConnectorSettings.get();
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.isTrue(e.getMessage().contains('Does_Not_Exist'));
        }
    }
}
