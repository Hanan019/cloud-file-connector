@IsTest
private class ObjectSettingServiceTest {
    private static User admin(String alias) {
        return TestDataFactory.createUser(alias, 'Cloud_File_Connector_Admin');
    }

    private static ObjectSettingService.ObjectData input(String objectApiName, Id accountId, Boolean active) {
        ObjectSettingService.ObjectData data = new ObjectSettingService.ObjectData();
        data.objectApiName = objectApiName;
        data.accountId = accountId;
        data.active = active;
        return data;
    }

    @IsTest
    static void availableObjectsAreFileEnabledBusinessObjects() {
        List<ObjectSettingService.ObjectOption> options = ObjectSettingService.availableObjects();

        Set<String> names = new Set<String>();
        for (ObjectSettingService.ObjectOption option : options) {
            names.add(option.value);
        }
        Assert.isTrue(names.contains('Lead'));
        Assert.isTrue(names.contains('Contact'));
        Assert.isTrue(names.contains('Account'));
        Assert.isFalse(names.contains('User'), 'Not a business record');
        Assert.isFalse(names.contains(Cloud_File__c.SObjectType.getDescribe().getName()), 'Own objects excluded');
        for (Integer i = 1; i < options.size(); i++) {
            Assert.isTrue(options[i - 1].label.compareTo(options[i].label) <= 0, 'Sorted by label');
        }
    }

    @IsTest
    static void saveCreatesThenEditsAndNeverAddsTheSameObjectTwice() {
        Cloud_Storage_Account__c first = TestDataFactory.createAccount(null);
        Cloud_Storage_Account__c second = new Cloud_Storage_Account__c(
            Name = 'Second',
            Provider__c = 'Google_Drive',
            Named_Credential__c = 'CFC_Storage_2',
            External_Credential__c = 'CFC_Storage_2_EC',
            Principal_Name__c = 'IntegrationUser'
        );
        insert second;

        System.runAs(admin('cfcobj1')) {
            Id settingId = ObjectSettingService.saveSetting(input('account', first.Id, true));
            // Adding the same object again (second tab, direct API call) must not move it silently.
            try {
                ObjectSettingService.saveSetting(input('Account', second.Id, true));
                Assert.fail('Expected ObjectSettingException: already set up');
            } catch (ObjectSettingService.ObjectSettingException e) {
                Assert.isTrue(e.getMessage().startsWith('Account'), e.getMessage());
            }
            // Editing an object with another setting's Id is refused too.
            ObjectSettingService.ObjectData wrongId = input('Lead', second.Id, true);
            wrongId.id = settingId;
            try {
                ObjectSettingService.saveSetting(wrongId);
                Assert.fail('Expected ObjectSettingException: Id belongs to another object');
            } catch (ObjectSettingService.ObjectSettingException e) {
                Assert.isTrue(e.getMessage().startsWith('Lead'), e.getMessage());
            }
            ObjectSettingService.ObjectData edit = input('Account', second.Id, false);
            edit.id = settingId;
            Assert.areEqual(settingId, ObjectSettingService.saveSetting(edit), 'Edit keeps the record');
        }

        List<ObjectSettingService.ObjectData> settings = ObjectSettingService.listSettings();
        Assert.areEqual(1, settings.size(), 'One setting per object');
        Assert.areEqual('Account', settings[0].objectApiName, 'Stored with the real API name');
        Assert.areEqual(second.Id, settings[0].accountId);
        Assert.areEqual('Second', settings[0].accountName);
        Assert.isFalse(settings[0].active);
        Assert.isNull(StorageRouting.accountFor('Account'), 'Inactive objects are not routed');
    }

    @IsTest
    static void saveRejectsUnknownObjectOrAccount() {
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        System.runAs(admin('cfcobj2')) {
            try {
                ObjectSettingService.saveSetting(input('User', account.Id, true));
                Assert.fail('Expected ObjectSettingException');
            } catch (ObjectSettingService.ObjectSettingException e) {
                Assert.areEqual(System.Label.CFC_Error_Object, e.getMessage());
            }
            try {
                ObjectSettingService.saveSetting(input('Lead', null, true));
                Assert.fail('Expected ObjectSettingException');
            } catch (ObjectSettingService.ObjectSettingException e) {
                Assert.areEqual(System.Label.CFC_Error_Account_Required, e.getMessage());
            }
            try {
                ObjectSettingService.saveSetting(null);
                Assert.fail('Expected ObjectSettingException');
            } catch (ObjectSettingService.ObjectSettingException e) {
                Assert.areEqual(System.Label.CFC_Error_Object, e.getMessage());
            }
        }
    }

    @IsTest
    static void removeDeletesTheSettingAndNeedsPermission() {
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        Cloud_Object_Setting__c setting = TestDataFactory.routeObject('Lead', account.Id);

        System.runAs(TestDataFactory.createUser('cfcobj3', null)) {
            try {
                ObjectSettingService.removeSetting(setting.Id);
                Assert.fail('Expected SettingsException');
            } catch (ConnectorSettingsService.SettingsException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }
        System.runAs(admin('cfcobj4')) {
            ObjectSettingService.removeSetting(setting.Id);
        }

        Assert.areEqual(0, [SELECT COUNT() FROM Cloud_Object_Setting__c]);
        Assert.isNull(StorageRouting.accountFor('Lead'));
    }
}
