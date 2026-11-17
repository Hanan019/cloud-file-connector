@IsTest
private class StorageAccountServiceTest {
    private static FakeCredentialGateway setUp() {
        CloudConnectorSettings.setForTest(TestDataFactory.googleDriveSettings());
        StorageAccountService.authProvidersForTest = TestDataFactory.authProviderOptions();
        FakeCredentialGateway fake = new FakeCredentialGateway();
        CredentialService.gateway = fake;
        return fake;
    }

    private static User admin(String alias) {
        return TestDataFactory.createUser(alias, 'Cloud_File_Connector_Admin');
    }

    @IsTest
    static void listShowsStatusProviderAndObjectCount() {
        setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount('ROOT1');
        TestDataFactory.routeObject('Lead', account.Id);

        List<StorageAccountService.AccountData> accounts = StorageAccountService.listAccounts();

        Assert.areEqual(1, accounts.size());
        StorageAccountService.AccountData data = accounts[0];
        Assert.areEqual(account.Id, data.id);
        Assert.areEqual('Test Drive', data.name);
        Assert.areEqual('Google Drive', data.providerLabel);
        Assert.areEqual('ROOT1', data.rootFolderId);
        Assert.isTrue(data.connected);
        Assert.isTrue(data.canConnect);
        Assert.areEqual('Configured', data.status);
        Assert.areEqual(1, data.objectCount);
    }

    @IsTest
    static void addAccountClaimsASlotThenRegistersTheRecord() {
        FakeCredentialGateway fake = setUp();

        Id accountId;
        StorageAccountService.CredentialSetup setup;
        System.runAs(admin('cfcacct1')) {
            setup = StorageAccountService.prepareAccount(
                ' Sales Drive ',
                'Google_Drive',
                ' ROOT2 ',
                TestDataFactory.TEST_AUTH_PROVIDER
            );
            accountId = StorageAccountService.registerAccount(
                ' Sales Drive ',
                'Google_Drive',
                ' ROOT2 ',
                setup.namedCredential,
                TestDataFactory.TEST_AUTH_PROVIDER
            );
        }

        Assert.areEqual(StorageAccountService.slotName(1), setup.namedCredential, 'First free packaged slot');
        Assert.areEqual((StorageAccountService.slotName(1) + '_EC'), setup.externalCredential);
        Assert.isTrue(
            fake.calls.contains('updateExternal:' + StorageAccountService.slotName(1) + '_EC/OAuth'),
            String.valueOf(fake.calls)
        );
        Assert.areEqual(TestDataFactory.TEST_AUTH_PROVIDER, fake.lastExternalInput.parameters[1].parameterValue);
        Cloud_Storage_Account__c saved = [
            SELECT Name, Provider__c, Root_Folder_Id__c, Named_Credential__c, External_Credential__c, Managed_By_App__c
            FROM Cloud_Storage_Account__c
            WHERE Id = :accountId
        ];
        Assert.areEqual('Sales Drive', saved.Name);
        Assert.areEqual('ROOT2', saved.Root_Folder_Id__c);
        Assert.areEqual((StorageAccountService.slotName(1) + '_EC'), saved.External_Credential__c);
        Assert.isTrue(saved.Managed_By_App__c);
    }

    @IsTest
    static void addAccountValidatesInputAndLimit() {
        setUp();
        List<Cloud_Storage_Account__c> full = new List<Cloud_Storage_Account__c>();
        for (Integer i = 0; i < StorageAccountService.MAX_ACCOUNTS; i++) {
            full.add(
                new Cloud_Storage_Account__c(
                    Name = 'A' + i,
                    Provider__c = 'Google_Drive',
                    Named_Credential__c = 'Existing_' + i,
                    External_Credential__c = 'Existing_' + i + '_EC',
                    Principal_Name__c = 'IntegrationUser'
                )
            );
        }
        insert full;

        System.runAs(admin('cfcacct2')) {
            try {
                StorageAccountService.prepareAccount(
                    ' ',
                    'SharePoint',
                    'has space',
                    TestDataFactory.TEST_AUTH_PROVIDER
                );
                Assert.fail('Expected AccountException');
            } catch (StorageAccountService.AccountException e) {
                String message = e.getMessage();
                Assert.isTrue(message.contains(System.Label.CFC_Error_Account_Name), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Provider), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Root_Folder), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Auth_Provider), message);
                Assert.isTrue(message.contains(String.valueOf(StorageAccountService.MAX_ACCOUNTS)), message);
            }
            // Step 2 repeats the checks, so it can't bypass the limit or save a bad account.
            try {
                StorageAccountService.registerAccount(
                    null,
                    'SharePoint',
                    null,
                    StorageAccountService.slotName(1),
                    TestDataFactory.TEST_AUTH_PROVIDER
                );
                Assert.fail('Expected AccountException from registerAccount');
            } catch (StorageAccountService.AccountException e) {
                String message = e.getMessage();
                Assert.isTrue(message.contains(System.Label.CFC_Error_Account_Name), message);
                Assert.isTrue(message.contains(System.Label.CFC_Error_Provider), message);
                Assert.isTrue(message.contains(String.valueOf(StorageAccountService.MAX_ACCOUNTS)), message);
            }
        }
        Assert.areEqual(StorageAccountService.MAX_ACCOUNTS, [SELECT COUNT() FROM Cloud_Storage_Account__c]);
    }

    @IsTest
    static void registerRejectsForeignOrDuplicateCredentials() {
        setUp();
        TestDataFactory.createAccount(null);
        System.runAs(admin('cfcacct3')) {
            for (String credential : new List<String>{ 'Google_Drive', 'CFC_Storage_9', null }) {
                try {
                    StorageAccountService.registerAccount(
                        'X',
                        'Google_Drive',
                        null,
                        credential,
                        TestDataFactory.TEST_AUTH_PROVIDER
                    );
                    Assert.fail('Expected AccountException for ' + credential);
                } catch (StorageAccountService.AccountException e) {
                    Assert.areEqual(System.Label.CFC_Error_Account_Required, e.getMessage());
                }
            }
        }
    }

    @IsTest
    static void changesNeedThePermission() {
        setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        System.runAs(TestDataFactory.createUser('cfcacct4', null)) {
            try {
                StorageAccountService.prepareAccount('X', 'Google_Drive', null, TestDataFactory.TEST_AUTH_PROVIDER);
                Assert.fail('Expected SettingsException');
            } catch (ConnectorSettingsService.SettingsException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
            try {
                StorageAccountService.disconnect(account.Id);
                Assert.fail('Expected SettingsException');
            } catch (ConnectorSettingsService.SettingsException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }
    }

    @IsTest
    static void connectAndDisconnectUseTheAccountPrincipal() {
        FakeCredentialGateway fake = setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);

        String url;
        System.runAs(admin('cfcacct5')) {
            url = StorageAccountService.connectUrl(account.Id, 'https://return.example');
            StorageAccountService.disconnect(account.Id);
        }

        Assert.areEqual(FakeCredentialGateway.AUTH_URL, url);
        Assert.areEqual(TestDataFactory.TEST_EXTERNAL_CREDENTIAL, fake.lastAuthInput.externalCredential);
        Assert.isTrue(fake.calls.contains('disconnect:Test_Drive_EC/IntegrationUser'), String.valueOf(fake.calls));
    }

    @IsTest
    static void removeIsBlockedWhileObjectsUseTheAccount() {
        setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        TestDataFactory.routeObject('Lead', account.Id);

        System.runAs(admin('cfcacct6')) {
            try {
                StorageAccountService.removeAccount(account.Id);
                Assert.fail('Expected AccountException');
            } catch (StorageAccountService.AccountException e) {
                Assert.areEqual(System.Label.CFC_Error_Account_In_Use, e.getMessage());
            }
        }
        Assert.areEqual(1, [SELECT COUNT() FROM Cloud_Storage_Account__c]);
    }

    @IsTest
    static void removeDeletesRecordThenReleasesTheSlot() {
        FakeCredentialGateway fake = setUp();
        Cloud_Storage_Account__c account = new Cloud_Storage_Account__c(
            Name = 'Sales',
            Provider__c = 'Google_Drive',
            Named_Credential__c = StorageAccountService.slotName(1),
            External_Credential__c = (StorageAccountService.slotName(1) + '_EC'),
            Principal_Name__c = 'IntegrationUser',
            Managed_By_App__c = true
        );
        insert account;

        String cleanup;
        System.runAs(admin('cfcacct7')) {
            cleanup = StorageAccountService.removeAccount(account.Id);
            StorageAccountService.releaseAccountCredentials(cleanup);
        }

        Assert.areEqual(StorageAccountService.slotName(1), cleanup);
        Assert.areEqual(0, [SELECT COUNT() FROM Cloud_Storage_Account__c]);
        Assert.isTrue(
            fake.calls.contains('updateExternal:' + StorageAccountService.slotName(1) + '_EC/Custom'),
            String.valueOf(fake.calls)
        );
        Assert.areEqual('Cloud Connector storage slot 1', fake.lastNamedInput.masterLabel);
    }

    @IsTest
    static void addAccountSkipsUsedSlotsAndFailsWhenNoneIsLeft() {
        FakeCredentialGateway fake = setUp();
        insert new Cloud_Storage_Account__c(
            Name = 'First',
            Provider__c = 'Google_Drive',
            Named_Credential__c = StorageAccountService.slotName(1),
            External_Credential__c = (StorageAccountService.slotName(1) + '_EC'),
            Principal_Name__c = 'IntegrationUser'
        );

        System.runAs(admin('cfcacct9')) {
            Assert.areEqual(
                StorageAccountService.slotName(2),
                StorageAccountService.prepareAccount('Second', 'Google_Drive', null, TestDataFactory.TEST_AUTH_PROVIDER)
                    .namedCredential
            );
            // Slots missing from the org (e.g. deleted in Setup) can't be claimed.
            fake.existing.remove(StorageAccountService.slotName(2));
            fake.existing.remove(StorageAccountService.slotName(3));
            try {
                StorageAccountService.prepareAccount('Third', 'Google_Drive', null, TestDataFactory.TEST_AUTH_PROVIDER);
                Assert.fail('Expected AccountException: no free slot');
            } catch (StorageAccountService.AccountException e) {
                Assert.isTrue(
                    e.getMessage().contains(String.valueOf(StorageAccountService.MAX_ACCOUNTS)),
                    e.getMessage()
                );
            }
        }
    }

    @IsTest
    static void slotNamesFollowTheSlotPrefix() {
        Assert.areEqual(PackageNamespace.prefix() + 'CFC_Storage_3', StorageAccountService.slotName(3));
    }

    @IsTest
    static void removeKeepsCredentialsTheAppDidNotCreate() {
        setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        account.Managed_By_App__c = false;
        update account;

        System.runAs(admin('cfcacct8')) {
            Assert.isNull(StorageAccountService.removeAccount(account.Id));
            try {
                StorageAccountService.releaseAccountCredentials(TestDataFactory.TEST_NAMED_CREDENTIAL);
                Assert.fail('Expected AccountException: not an app credential');
            } catch (StorageAccountService.AccountException e) {
                Assert.areEqual(System.Label.CFC_Error_Account_Required, e.getMessage());
            }
        }
    }

    @IsTest
    static void testAccountSavesTheSignedInEmail() {
        setUp();
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock()
                .add(200, '{"user":{"emailAddress":"ada@example.com"},"storageQuota":{"usage":"5","limit":"10"}}')
        );

        Test.startTest();
        StorageAccount result = StorageAccountService.testAccount(account.Id);
        Test.stopTest();

        Assert.areEqual('ada@example.com', result.email);
        Assert.areEqual('ada@example.com', [SELECT Email__c FROM Cloud_Storage_Account__c].Email__c);
    }

    @IsTest
    static void unknownAccountIsRejected() {
        setUp();
        try {
            StorageAccountService.find(FakeCredentialGateway.PRINCIPAL_ID);
            Assert.fail('Expected AccountException');
        } catch (StorageAccountService.AccountException e) {
            Assert.areEqual(System.Label.CFC_Error_Account_Required, e.getMessage());
        }
    }

    @IsTest
    static void authProvidersPreselectTheOneInUseOrTheOnlyMatch() {
        setUp();
        StorageAccountService.authProvidersForTest.add(new ConnectorSettingsService.Option('Other', 'Other_Auth'));

        System.runAs(admin('cfcauth1')) {
            StorageAccountService.AuthProviderChoice none = StorageAccountService.authProviders('Google_Drive');
            Assert.areEqual(2, none.options.size());
            Assert.isNull(none.defaultValue, 'Two matches and no account yet: the admin chooses');
            Assert.isTrue(StorageAccountService.authProviders('SharePoint').options.isEmpty(), 'No adapter yet');
        }
        insert new Cloud_Storage_Account__c(
            Name = 'First',
            Provider__c = 'Google_Drive',
            Named_Credential__c = StorageAccountService.slotName(1),
            External_Credential__c = (StorageAccountService.slotName(1) + '_EC'),
            Principal_Name__c = 'IntegrationUser',
            Auth_Provider__c = 'Other_Auth'
        );
        System.runAs(admin('cfcauth2')) {
            Assert.areEqual('Other_Auth', StorageAccountService.authProviders('Google_Drive').defaultValue);
        }

        StorageAccountService.authProvidersForTest = TestDataFactory.authProviderOptions();
        delete [SELECT Id FROM Cloud_Storage_Account__c];
        System.runAs(admin('cfcauth3')) {
            Assert.areEqual(
                TestDataFactory.TEST_AUTH_PROVIDER,
                StorageAccountService.authProviders('Google_Drive').defaultValue,
                'Only match'
            );
        }
    }

    @IsTest
    static void addAccountRejectsAnAuthProviderThatDoesNotFit() {
        setUp();
        System.runAs(admin('cfcauth4')) {
            for (String authProvider : new List<String>{ 'GoogleWorkspaceAuthProvider', ' ', null }) {
                try {
                    StorageAccountService.prepareAccount('Sales', 'Google_Drive', null, authProvider);
                    Assert.fail('Expected AccountException for ' + authProvider);
                } catch (StorageAccountService.AccountException e) {
                    Assert.areEqual(System.Label.CFC_Error_Auth_Provider, e.getMessage());
                }
            }
        }
    }

    @IsTest
    static void authProvidersQueryTheOrgByProviderType() {
        setUp();
        StorageAccountService.authProvidersForTest = null;
        Integer expected = [SELECT COUNT() FROM AuthProvider WHERE ProviderType IN ('OpenIdConnect', 'Google')];
        System.runAs(admin('cfcauth5')) {
            // Setup data is visible to tests: only OpenID Connect and Google typed providers are offered.
            List<ConnectorSettingsService.Option> options = StorageAccountService.authProviders('Google_Drive').options;
            Assert.areEqual(expected, options.size());
            for (ConnectorSettingsService.Option option : options) {
                Assert.isNotNull(option.value);
            }
        }
    }
}
