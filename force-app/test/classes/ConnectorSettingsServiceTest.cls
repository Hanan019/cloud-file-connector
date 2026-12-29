@IsTest
private class ConnectorSettingsServiceTest {
    private static FakeSettingsDeployer setUp() {
        CloudConnectorSettings.setForTest(TestDataFactory.googleDriveSettings());
        FakeSettingsDeployer deployer = new FakeSettingsDeployer();
        ConnectorSettingsService.deployer = deployer;
        return deployer;
    }

    private static ConnectorSettingsService.SettingsData validInput() {
        ConnectorSettingsService.SettingsData input = new ConnectorSettingsService.SettingsData();
        input.active = true;
        input.delayMinutes = 0;
        input.maxFileSizeMb = 8;
        input.maxAttempts = 4;
        input.deleteAfterVerify = true;
        input.shareWithLink = false;
        return input;
    }

    private static User admin(String alias) {
        return TestDataFactory.createUser(alias, 'Cloud_File_Connector_Admin');
    }

    @IsTest
    static void readMapsGlobalSettings() {
        setUp();

        ConnectorSettingsService.SettingsData data = ConnectorSettingsService.read();

        Assert.isFalse(data.active);
        Assert.areEqual(0, data.delayMinutes);
        Assert.areEqual(10, data.maxFileSizeMb);
        Assert.areEqual(FileSizeLimit.maxMb(), data.maxFileSizeLimitMb);
        Assert.areEqual(3, data.maxAttempts);
        Assert.isTrue(data.deleteAfterVerify);
        Assert.isFalse(data.shareWithLink);
        Assert.areEqual(StorageAccountService.MAX_ACCOUNTS, data.maxAccounts);
        Assert.areEqual(1, data.providers.size(), 'Only providers with an adapter');
        Assert.areEqual('Google_Drive', data.providers[0].value);
    }

    @IsTest
    static void canEditFollowsTheCustomPermission() {
        setUp();
        System.runAs(TestDataFactory.createUser('cfcnoprm', null)) {
            Assert.isFalse(ConnectorSettingsService.read().canEdit);
        }
        System.runAs(admin('cfcadmn0')) {
            Assert.isTrue(ConnectorSettingsService.read().canEdit);
        }
    }

    @IsTest
    static void adminCanSaveAndValuesAreDeployed() {
        FakeSettingsDeployer deployer = setUp();

        String jobId;
        System.runAs(admin('cfcadmin')) {
            jobId = ConnectorSettingsService.save(validInput());
        }

        Assert.areEqual(FakeSettingsDeployer.JOB_ID, jobId);
        Map<SObjectField, Object> values = deployer.lastValues;
        Assert.areEqual(true, values.get(Cloud_Connector_Setting__mdt.Active__c));
        Assert.areEqual(8, values.get(Cloud_Connector_Setting__mdt.Max_File_Size_MB__c));
        Assert.areEqual(4, values.get(Cloud_Connector_Setting__mdt.Max_Attempts__c));
        Assert.areEqual(false, values.get(Cloud_Connector_Setting__mdt.Share_With_Link__c));
        Assert.areEqual(6, values.size(), 'Every editable field is saved');
    }

    @IsTest
    static void saveWithoutPermissionIsRejected() {
        FakeSettingsDeployer deployer = setUp();
        System.runAs(TestDataFactory.createUser('cfcnoper', null)) {
            try {
                ConnectorSettingsService.save(validInput());
                Assert.fail('Expected SettingsException');
            } catch (ConnectorSettingsService.SettingsException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }
        Assert.areEqual(0, deployer.calls);
    }

    @IsTest
    static void invalidInputListsEveryProblem() {
        FakeSettingsDeployer deployer = setUp();
        ConnectorSettingsService.SettingsData input = validInput();
        input.delayMinutes = 11;
        input.maxFileSizeMb = 0;
        input.maxAttempts = null;

        System.runAs(admin('cfcadmn3')) {
            try {
                ConnectorSettingsService.save(input);
                Assert.fail('Expected SettingsException');
            } catch (ConnectorSettingsService.SettingsException e) {
                String message = e.getMessage();
                Assert.isTrue(message.contains(System.Label.CFC_Error_Delay), message);
                Assert.isTrue(message.contains(ConnectorSettingsService.maxSizeError()), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Max_Attempts), message);
            }
        }
        Assert.areEqual(0, deployer.calls, 'Nothing is deployed when input is invalid');
    }

    @IsTest
    static void maxSizeStopsAtWhatThisOrgCanMove() {
        setUp();
        ConnectorSettingsService.SettingsData input = validInput();

        input.maxFileSizeMb = FileSizeLimit.maxMb();
        Assert.isTrue(ConnectorSettingsService.validate(input).isEmpty(), 'The ceiling itself is allowed');

        input.maxFileSizeMb = FileSizeLimit.maxMb() + 1;
        List<String> errors = ConnectorSettingsService.validate(input);
        Assert.areEqual(new List<String>{ ConnectorSettingsService.maxSizeError() }, errors);
        Assert.isTrue(errors[0].contains(String.valueOf(FileSizeLimit.maxMb())), errors[0]);
    }

    @IsTest
    static void readNeverShowsMoreThanThisOrgCanMove() {
        setUp();
        CloudConnectorSettings.get().Max_File_Size_MB__c = 1000;

        Assert.areEqual(FileSizeLimit.maxMb(), ConnectorSettingsService.read().maxFileSizeMb);
    }

    @IsTest
    static void nullInputIsInvalid() {
        setUp();
        Assert.isFalse(ConnectorSettingsService.validate(null).isEmpty());
    }
}
