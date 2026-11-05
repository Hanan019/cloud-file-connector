@IsTest
private class CloudConnectorAdminControllerTest {
    private static FakeSettingsDeployer setUp() {
        CloudConnectorSettings.setForTest(TestDataFactory.googleDriveSettings());
        CredentialService.gateway = new FakeCredentialGateway();
        FakeSettingsDeployer deployer = new FakeSettingsDeployer();
        ConnectorSettingsService.deployer = deployer;
        return deployer;
    }

    @IsTest
    static void getSettingsReturnsCurrentValues() {
        setUp();
        ConnectorSettingsService.SettingsData data = CloudConnectorAdminController.getSettings();
        Assert.areEqual(TestDataFactory.TEST_NAMED_CREDENTIAL, data.namedCredential);
    }

    @IsTest
    static void saveSettingsAcceptsJsonFromTheTab() {
        FakeSettingsDeployer deployer = setUp();
        ConnectorSettingsService.SettingsData input = ConnectorSettingsService.read();
        input.active = true;

        String jobId;
        System.runAs(TestDataFactory.createUser('cfcctrl1', 'Cloud_File_Connector_Admin')) {
            jobId = CloudConnectorAdminController.saveSettings(JSON.serialize(input));
        }

        Assert.areEqual(FakeSettingsDeployer.JOB_ID, jobId);
        Assert.areEqual(true, deployer.lastValues.get(Cloud_Connector_Setting__mdt.Active__c));
    }

    @IsTest
    static void saveErrorsReachTheUser() {
        setUp();
        String settingsJson = JSON.serialize(ConnectorSettingsService.read());
        System.runAs(TestDataFactory.createUser('cfcnoprm', null)) {
            try {
                CloudConnectorAdminController.saveSettings(settingsJson);
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }
    }

    @IsTest
    static void getConnectionDescribesTheConfiguredCredential() {
        setUp();
        CredentialService.ConnectionData data = CloudConnectorAdminController.getConnection();
        Assert.areEqual(TestDataFactory.TEST_NAMED_CREDENTIAL, data.namedCredential);
        Assert.areEqual(1, data.principals.size());
    }

    @IsTest
    static void connectUrlNeedsThePermissionAndReturnsToTheTab() {
        setUp();
        System.runAs(TestDataFactory.createUser('cfcnoprm', null)) {
            try {
                CloudConnectorAdminController.getConnectUrl('Test_Drive_EC/IntegrationUser');
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }

        FakeCredentialGateway fake = (FakeCredentialGateway) CredentialService.gateway;
        String url;
        System.runAs(TestDataFactory.createUser('cfcctrl2', 'Cloud_File_Connector_Admin')) {
            url = CloudConnectorAdminController.getConnectUrl('Test_Drive_EC/IntegrationUser');
        }
        Assert.areEqual(FakeCredentialGateway.AUTH_URL, url);
        Assert.areEqual(CloudConnectorAdminController.settingsTabUrl(), fake.lastAuthInput.returnUrl);
        Assert.isTrue(fake.lastAuthInput.returnUrl.endsWith('/lightning/n/Cloud_Connector_Settings'));
    }

    @IsTest
    static void testConnectionReturnsTheAccount() {
        setUp();
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock()
                .add(
                    200,
                    '{"user":{"displayName":"Ada","emailAddress":"ada@example.com"},' +
                    '"storageQuota":{"limit":"1000","usage":"250"}}'
                )
        );

        Test.startTest();
        StorageAccount account = CloudConnectorAdminController.testConnection();
        Test.stopTest();

        Assert.areEqual('ada@example.com', account.email);
        Assert.areEqual(250L, account.usageBytes);
        Assert.areEqual(1000L, account.limitBytes);
    }

    @IsTest
    static void testConnectionErrorsReachTheUser() {
        setUp();
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock().add(401, TestDataFactory.driveErrorJson(401, 'Invalid Credentials'))
        );

        Test.startTest();
        try {
            CloudConnectorAdminController.testConnection();
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.areEqual('Google Drive error 401: Invalid Credentials', e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void getSettingsErrorsReachTheUser() {
        CloudConnectorSettings.recordName = 'Does_Not_Exist';
        try {
            CloudConnectorAdminController.getSettings();
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Does_Not_Exist'));
        }
        try {
            CloudConnectorAdminController.getConnection();
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Does_Not_Exist'));
        }
    }
}
