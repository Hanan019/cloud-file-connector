@IsTest
private class ConnectorSettingsServiceTest {
    private static FakeSettingsDeployer setUp() {
        CloudConnectorSettings.setForTest(TestDataFactory.googleDriveSettings());
        CredentialService.gateway = new FakeCredentialGateway();
        FakeSettingsDeployer deployer = new FakeSettingsDeployer();
        ConnectorSettingsService.deployer = deployer;
        return deployer;
    }

    private static ConnectorSettingsService.SettingsData validInput() {
        ConnectorSettingsService.SettingsData input = new ConnectorSettingsService.SettingsData();
        input.active = true;
        input.enabledObjects = new List<String>{ 'Lead', 'Contact' };
        input.delayMinutes = 0;
        input.maxFileSizeMb = 8;
        input.maxAttempts = 4;
        input.deleteAfterVerify = true;
        input.shareWithLink = false;
        input.rootFolderId = ' ROOT1 ';
        input.namedCredential = FakeCredentialGateway.NAMED_CREDENTIAL;
        input.provider = StorageProviderFactory.GOOGLE_DRIVE;
        return input;
    }

    @IsTest
    static void readMapsSettingsForTheApp() {
        setUp();

        ConnectorSettingsService.SettingsData data;
        System.runAs(TestDataFactory.createUser('cfcread1', null)) {
            data = ConnectorSettingsService.read();
        }

        Assert.isFalse(data.active);
        Assert.areEqual(new List<String>{ 'Lead', 'Contact' }, data.enabledObjects);
        Assert.areEqual(0, data.delayMinutes);
        Assert.areEqual(10, data.maxFileSizeMb);
        Assert.areEqual(3, data.maxAttempts);
        Assert.isTrue(data.deleteAfterVerify);
        Assert.isFalse(data.shareWithLink);
        Assert.areEqual(TestDataFactory.TEST_NAMED_CREDENTIAL, data.namedCredential);
        Assert.areEqual('Google_Drive', data.provider);
        Assert.areEqual(CloudConnectorSettings.SUPPORTED_OBJECTS, data.supportedObjects);
        Assert.areEqual(1, data.providers.size(), 'Only providers with an adapter');
        Assert.areEqual('Google_Drive', data.providers[0].value);
        Assert.isFalse(data.canEdit, 'User without the permission set has no custom permission');
    }

    @IsTest
    static void adminCanSaveAndValuesAreDeployed() {
        FakeSettingsDeployer deployer = setUp();
        User admin = TestDataFactory.createUser('cfcadmin', 'Cloud_File_Connector_Admin');

        String jobId;
        System.runAs(admin) {
            Assert.isTrue(ConnectorSettingsService.read().canEdit);
            jobId = ConnectorSettingsService.save(validInput());
        }

        Assert.areEqual(FakeSettingsDeployer.JOB_ID, jobId);
        Map<SObjectField, Object> values = deployer.lastValues;
        Assert.areEqual(true, values.get(Cloud_Connector_Setting__mdt.Active__c));
        Assert.areEqual('Lead,Contact', values.get(Cloud_Connector_Setting__mdt.Enabled_Objects__c));
        Assert.areEqual(8, values.get(Cloud_Connector_Setting__mdt.Max_File_Size_MB__c));
        Assert.areEqual(4, values.get(Cloud_Connector_Setting__mdt.Max_Attempts__c));
        Assert.areEqual(false, values.get(Cloud_Connector_Setting__mdt.Share_With_Link__c));
        Assert.areEqual('ROOT1', values.get(Cloud_Connector_Setting__mdt.Root_Folder_Id__c), 'Trimmed');
        Assert.areEqual(10, values.size(), 'Every editable field is saved');
    }

    @IsTest
    static void blankRootFolderIsSavedAsNull() {
        FakeSettingsDeployer deployer = setUp();
        ConnectorSettingsService.SettingsData input = validInput();
        input.rootFolderId = '';

        System.runAs(TestDataFactory.createUser('cfcadmn2', 'Cloud_File_Connector_Admin')) {
            ConnectorSettingsService.save(input);
        }

        Assert.isNull(deployer.lastValues.get(Cloud_Connector_Setting__mdt.Root_Folder_Id__c));
    }

    @IsTest
    static void saveWithoutPermissionIsRejected() {
        FakeSettingsDeployer deployer = setUp();
        System.runAs(TestDataFactory.createUser('cfcnoprm', null)) {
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
        input.enabledObjects = new List<String>{ 'Account' };
        input.provider = 'SharePoint';
        input.rootFolderId = 'has space';
        input.namedCredential = 'Missing_NC';

        System.runAs(TestDataFactory.createUser('cfcadmn3', 'Cloud_File_Connector_Admin')) {
            try {
                ConnectorSettingsService.save(input);
                Assert.fail('Expected SettingsException');
            } catch (ConnectorSettingsService.SettingsException e) {
                String message = e.getMessage();
                Assert.isTrue(message.contains(System.Label.CFC_Error_Delay), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Max_Size), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Max_Attempts), message);
                Assert.isTrue(message.contains('Account'), message);
                Assert.isFalse(message.contains('{0}'), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Provider), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Root_Folder), message);
                Assert.isTrue(message.contains('Missing_NC'), message);
            }
        }
        Assert.areEqual(0, deployer.calls, 'Nothing is deployed when input is invalid');
    }

    @IsTest
    static void activeNeedsAtLeastOneObject() {
        setUp();
        ConnectorSettingsService.SettingsData input = validInput();
        input.enabledObjects = null;

        List<String> errors = ConnectorSettingsService.validate(input);

        Assert.areEqual(new List<String>{ System.Label.CFC_Error_Objects }, errors);
        input.active = false;
        Assert.isTrue(ConnectorSettingsService.validate(input).isEmpty(), 'Inactive with no objects is fine');
    }

    @IsTest
    static void nullInputIsInvalid() {
        setUp();
        Assert.isFalse(ConnectorSettingsService.validate(null).isEmpty());
    }
}
