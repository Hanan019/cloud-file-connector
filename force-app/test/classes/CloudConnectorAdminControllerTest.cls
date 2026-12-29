@IsTest
private class CloudConnectorAdminControllerTest {
    private static FakeCredentialGateway fake;
    private static FakeSettingsDeployer deployer;

    private static void setUp() {
        CloudConnectorSettings.setForTest(TestDataFactory.googleDriveSettings());
        StorageAccountService.authProvidersForTest = TestDataFactory.authProviderOptions();
        fake = new FakeCredentialGateway();
        CredentialService.gateway = fake;
        deployer = new FakeSettingsDeployer();
        ConnectorSettingsService.deployer = deployer;
    }

    private static User admin(String alias) {
        return TestDataFactory.createUser(alias, 'Cloud_File_Connector_Admin');
    }

    @IsTest
    static void settingsRoundTrip() {
        setUp();
        ConnectorSettingsService.SettingsData data = CloudConnectorAdminController.getSettings();
        data.active = true;

        String jobId;
        System.runAs(admin('cfcctl1')) {
            jobId = CloudConnectorAdminController.saveSettings(JSON.serialize(data));
        }

        Assert.areEqual(FakeSettingsDeployer.JOB_ID, jobId);
        Assert.areEqual(true, deployer.lastValues.get(Cloud_Connector_Setting__mdt.Active__c));
    }

    @IsTest
    static void errorsReachTheUserAsAuraErrors() {
        setUp();
        System.runAs(TestDataFactory.createUser('cfcctl2', null)) {
            try {
                CloudConnectorAdminController.saveSettings(JSON.serialize(ConnectorSettingsService.read()));
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }
        CloudConnectorSettings.recordName = 'Does_Not_Exist';
        CloudConnectorSettings.setForTest(null);
        try {
            CloudConnectorAdminController.getSettings();
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Does_Not_Exist'));
        }
    }

    @IsTest
    static void accountLifecycle() {
        setUp();
        Id accountId;
        String connectUrl;
        String cleanup;
        System.runAs(admin('cfcctl3')) {
            StorageAccountService.CredentialSetup setup = CloudConnectorAdminController.prepareAccount(
                'Sales',
                'Google_Drive',
                null,
                TestDataFactory.TEST_AUTH_PROVIDER
            );
            accountId = CloudConnectorAdminController.registerAccount(
                'Sales',
                'Google_Drive',
                null,
                setup.namedCredential,
                TestDataFactory.TEST_AUTH_PROVIDER
            );
            Assert.areEqual(1, CloudConnectorAdminController.getAccounts().size());
            Assert.areEqual(1, CloudConnectorAdminController.getAuthProviders('Google_Drive').options.size());
            connectUrl = CloudConnectorAdminController.getConnectUrl(accountId);
            CloudConnectorAdminController.disconnectAccount(accountId);
            cleanup = CloudConnectorAdminController.removeAccount(accountId);
            CloudConnectorAdminController.releaseAccountCredentials(cleanup);
        }

        Assert.areEqual(FakeCredentialGateway.AUTH_URL, connectUrl);
        Assert.areEqual(CloudConnectorAdminController.settingsTabUrl(), fake.lastAuthInput.returnUrl);
        Assert.areEqual(
            'lightning/n/' + PackageNamespace.prefix() + 'Cloud_Connector_Settings',
            fake.lastAuthInput.returnUrl,
            'relative path only'
        );
        Assert.areEqual(StorageAccountService.slotName(1), cleanup);
        Assert.isTrue(
            fake.calls.contains('updateExternal:' + StorageAccountService.slotName(1) + '_EC/Custom'),
            String.valueOf(fake.calls)
        );
    }

    @IsTest
    static void accountErrorsReachTheUser() {
        setUp();
        Id missing = FakeCredentialGateway.PRINCIPAL_ID;
        Integer failures = 0;
        System.runAs(TestDataFactory.createUser('cfcctl4', null)) {
            List<String> attempts = new List<String>{
                'prepare',
                'register',
                'connect',
                'disconnect',
                'remove',
                'delete'
            };
            for (String attempt : attempts) {
                try {
                    switch on attempt {
                        when 'prepare' {
                            CloudConnectorAdminController.prepareAccount(
                                'X',
                                'Google_Drive',
                                null,
                                TestDataFactory.TEST_AUTH_PROVIDER
                            );
                        }
                        when 'register' {
                            CloudConnectorAdminController.registerAccount(
                                'X',
                                'Google_Drive',
                                null,
                                StorageAccountService.slotName(1),
                                TestDataFactory.TEST_AUTH_PROVIDER
                            );
                        }
                        when 'connect' {
                            CloudConnectorAdminController.getConnectUrl(missing);
                        }
                        when 'disconnect' {
                            CloudConnectorAdminController.disconnectAccount(missing);
                        }
                        when 'remove' {
                            CloudConnectorAdminController.removeAccount(missing);
                        }
                        when 'delete' {
                            CloudConnectorAdminController.releaseAccountCredentials(StorageAccountService.slotName(1));
                        }
                    }
                } catch (AuraHandledException e) {
                    Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
                    failures++;
                }
            }
        }
        Assert.areEqual(6, failures, 'Every change needs the manage permission');
    }

    @IsTest
    static void testAccountReturnsTheSignedInAccount() {
        setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock()
                .add(200, '{"user":{"emailAddress":"ada@example.com"},"storageQuota":{"usage":"250","limit":"1000"}}')
        );

        Test.startTest();
        StorageAccount result = CloudConnectorAdminController.testAccount(account.Id);
        Test.stopTest();

        Assert.areEqual('ada@example.com', result.email);
        Assert.areEqual(250, result.usageBytes);
    }

    @IsTest
    static void testAccountErrorsReachTheUser() {
        setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock().add(401, TestDataFactory.driveErrorJson(401, 'Invalid Credentials'))
        );

        Test.startTest();
        try {
            CloudConnectorAdminController.testAccount(account.Id);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.areEqual('Google Drive error 401: Invalid Credentials', e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void readErrorsReachTheUser() {
        setUp();
        Integer failures = 0;
        System.runAs(TestDataFactory.createUser('cfcctl7', null)) {
            // No object access: user-mode queries fail and come back as readable errors.
            try {
                CloudConnectorAdminController.getAccounts();
            } catch (AuraHandledException e) {
                failures++;
            }
            try {
                CloudConnectorAdminController.getObjectSettings();
            } catch (AuraHandledException e) {
                failures++;
            }
        }
        Assert.areEqual(2, failures);
    }

    @IsTest
    static void objectSettingsRoundTrip() {
        setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        Map<String, Object> setting = new Map<String, Object>{
            'objectApiName' => 'Contact',
            'accountId' => account.Id,
            'active' => true
        };

        Id settingId;
        System.runAs(admin('cfcctl5')) {
            settingId = CloudConnectorAdminController.saveObjectSetting(JSON.serialize(setting));
            Assert.areEqual(1, CloudConnectorAdminController.getObjectSettings().size());
            CloudConnectorAdminController.removeObjectSetting(settingId);
        }

        Assert.isNotNull(settingId);
        Assert.areEqual(0, CloudConnectorAdminController.getObjectSettings().size());
        Assert.isFalse(CloudConnectorAdminController.getAvailableObjects().isEmpty());
        System.runAs(TestDataFactory.createUser('cfcctl6', null)) {
            assertNoPermission(setting, settingId);
        }
    }

    private static void assertNoPermission(Map<String, Object> setting, Id settingId) {
        try {
            CloudConnectorAdminController.saveObjectSetting(JSON.serialize(setting));
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
        }
        try {
            CloudConnectorAdminController.removeObjectSetting(settingId);
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
        }
    }

    @IsTest
    static void adminTurnsTheHourlyRetryOnAndOff() {
        setUp();
        System.runAs(admin('cfcctl9')) {
            CloudConnectorAdminController.setRetrySchedule(true);
            Assert.isTrue(CloudConnectorAdminController.getSettings().retryScheduled);
            CloudConnectorAdminController.setRetrySchedule(false);
            Assert.isFalse(CloudConnectorAdminController.getSettings().retryScheduled);
        }
        System.runAs(TestDataFactory.createUser('cfcctl10', null)) {
            try {
                CloudConnectorAdminController.setRetrySchedule(true);
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }
    }

    @IsTest
    static void backfillLifecycle() {
        setUp();
        System.runAs(admin('cfcctlb')) {
            TestDataFactory.configureGoogleDrive('ROOT1');
            Assert.isNull(CloudConnectorAdminController.getBackfill().run, 'No run yet');

            Test.startTest();
            Id runId = CloudConnectorAdminController.startBackfill('Lead', false, null);
            BackfillService.Overview overview = CloudConnectorAdminController.getBackfill();
            Assert.areEqual(runId, overview.run.id);
            Assert.areEqual('Lead', overview.run.objectApiName);
            Assert.areEqual(Lead.SObjectType.getDescribe().getLabel(), overview.run.objectLabel);
            Assert.areEqual('Estimate', overview.run.mode);
            Assert.isTrue(overview.run.active);
            Assert.areEqual(0, overview.run.filesEligible);
            Assert.isFalse(overview.movingOn);
            Assert.isTrue(overview.deletesFiles);
            Assert.isFalse(overview.sharesLinks);

            CloudConnectorAdminController.stopBackfill(runId);
            Assert.areEqual('Stopping', CloudConnectorAdminController.getBackfill().run.status);
            Test.stopTest();
        }
    }

    @IsTest
    static void backfillErrorsReachTheUser() {
        setUp();
        System.runAs(TestDataFactory.createUser('cfcctlc', null)) {
            Integer errors = 0;
            try {
                CloudConnectorAdminController.getBackfill();
            } catch (AuraHandledException e) {
                errors++;
            }
            try {
                CloudConnectorAdminController.startBackfill('Lead', false, null);
            } catch (AuraHandledException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
                errors++;
            }
            try {
                CloudConnectorAdminController.stopBackfill(null);
            } catch (AuraHandledException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
                errors++;
            }
            Assert.areEqual(3, errors, 'No access to runs, start or stop');
        }
    }
}
