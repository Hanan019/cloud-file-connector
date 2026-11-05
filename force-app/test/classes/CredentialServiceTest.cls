@IsTest
private class CredentialServiceTest {
    private static FakeCredentialGateway useFake() {
        FakeCredentialGateway fake = new FakeCredentialGateway();
        CredentialService.gateway = fake;
        return fake;
    }

    @IsTest
    static void statusReportsConfiguredOAuthPrincipal() {
        useFake();

        CredentialService.PrincipalStatus status = CredentialService.status('Test_Drive_EC', 'IntegrationUser');

        Assert.isNull(status.error);
        Assert.areEqual('Configured', status.status);
        Assert.isTrue(status.configured);
        Assert.isTrue(status.canConnect);
    }

    @IsTest
    static void statusShowsNotConfiguredNonOAuthAndErrors() {
        FakeCredentialGateway fake = useFake();
        fake.configured = false;
        fake.isOAuth = false;

        CredentialService.PrincipalStatus status = CredentialService.status('Test_Drive_EC', 'IntegrationUser');
        Assert.isFalse(status.configured);
        Assert.areEqual('NotConfigured', status.status);
        Assert.isFalse(status.canConnect, 'Only OAuth credentials have a browser sign-in');

        fake.fail = true;
        CredentialService.PrincipalStatus failed = CredentialService.status('Missing_EC', 'IntegrationUser');
        Assert.isTrue(failed.error.contains('Missing_EC'), failed.error);
        Assert.isFalse(failed.configured);
    }

    @IsTest
    static void existsChecksTheCredential() {
        useFake();
        Assert.isTrue(CredentialService.exists(TestDataFactory.TEST_NAMED_CREDENTIAL));
        Assert.isFalse(CredentialService.exists('Missing_NC'));
        Assert.isFalse(CredentialService.exists(' '));
    }

    @IsTest
    static void createCredentialsBuildsOAuthExternalAndNamedCredential() {
        FakeCredentialGateway fake = useFake();

        Id principalId = CredentialService.createCredentials(
            'CFC_Storage_1',
            'CFC_Storage_1_EC',
            'Cloud Connector Sales',
            new StorageCredentialTemplate('https://api.example.com', 'openid scope.a'),
            'Test_Auth'
        );

        Assert.areEqual(FakeCredentialGateway.PRINCIPAL_ID, principalId);
        ConnectApi.ExternalCredentialInput external = fake.lastExternalInput;
        Assert.areEqual('CFC_Storage_1_EC', external.developerName);
        Assert.areEqual(ConnectApi.CredentialAuthenticationProtocol.OAuth, external.authenticationProtocol);
        Map<String, String> parameters = new Map<String, String>();
        for (ConnectApi.ExternalCredentialParameterInput parameter : external.parameters) {
            parameters.put(parameter.parameterName, parameter.parameterValue);
        }
        Assert.areEqual('openid scope.a', parameters.get('Scope'));
        Assert.areEqual('Test_Auth', parameters.get('AuthProvider'));
        Assert.areEqual(CredentialService.PRINCIPAL_NAME, external.principals[0].principalName);
        Assert.isTrue(
            external.principals[0].parameters.isEmpty(),
            'Scope only on the External Credential, else Salesforce sends it twice'
        );

        ConnectApi.NamedCredentialInput named = fake.lastNamedInput;
        Assert.areEqual('CFC_Storage_1', named.developerName);
        Assert.areEqual('https://api.example.com', named.calloutUrl);
        Assert.areEqual('CFC_Storage_1_EC', named.externalCredentials[0].developerName);
        Assert.isTrue(named.calloutOptions.generateAuthorizationHeader);
        Assert.isFalse(named.calloutOptions.allowMergeFieldsInBody);
        Assert.areEqual(
            new List<String>{ 'createExternal:CFC_Storage_1_EC', 'createNamed:CFC_Storage_1' },
            fake.calls,
            'External Credential first: the Named Credential points to it'
        );
    }

    @IsTest
    static void connectUrlDisconnectAndDelete() {
        FakeCredentialGateway fake = useFake();

        String url = CredentialService.connectUrl('Test_Drive_EC', 'IntegrationUser', 'https://return.example');
        CredentialService.disconnect('Test_Drive_EC', 'IntegrationUser');
        CredentialService.deleteCredentials('CFC_Storage_1', 'CFC_Storage_1_EC');

        Assert.areEqual(FakeCredentialGateway.AUTH_URL, url);
        Assert.areEqual('Test_Drive_EC', fake.lastAuthInput.externalCredential);
        Assert.areEqual('IntegrationUser', fake.lastAuthInput.principalName);
        Assert.areEqual(ConnectApi.CredentialPrincipalType.NamedPrincipal, fake.lastAuthInput.principalType);
        Assert.areEqual('https://return.example', fake.lastAuthInput.returnUrl);
        Assert.areEqual(
            new List<String>{
                'disconnect:Test_Drive_EC/IntegrationUser',
                'deleteNamed:CFC_Storage_1',
                'deleteExternal:CFC_Storage_1_EC'
            },
            fake.calls,
            'Named Credential is deleted before the External Credential it depends on'
        );
    }

    @IsTest
    static void realGatewayPassesThroughToConnectApi() {
        // ConnectApi isn't available in data-isolated tests; every call must still reach it.
        ConnectApiCredentialGateway gateway = new ConnectApiCredentialGateway();
        Integer reached = 0;
        try {
            gateway.getNamedCredential('Any');
        } catch (Exception e) {
            reached++;
        }
        try {
            gateway.getExternalCredential('Any');
        } catch (Exception e) {
            reached++;
        }
        try {
            gateway.getOAuthCredentialAuthUrl(new ConnectApi.OAuthCredentialAuthUrlInput());
        } catch (Exception e) {
            reached++;
        }
        try {
            gateway.createExternalCredential(new ConnectApi.ExternalCredentialInput());
        } catch (Exception e) {
            reached++;
        }
        try {
            gateway.createNamedCredential(new ConnectApi.NamedCredentialInput());
        } catch (Exception e) {
            reached++;
        }
        try {
            gateway.deleteCredential('Any', 'Any');
        } catch (Exception e) {
            reached++;
        }
        try {
            gateway.deleteNamedCredential('Any');
        } catch (Exception e) {
            reached++;
        }
        try {
            gateway.deleteExternalCredential('Any');
        } catch (Exception e) {
            reached++;
        }
        Assert.areEqual(8, reached, 'ConnectApi rejects every call in data-isolated tests');
    }
}
