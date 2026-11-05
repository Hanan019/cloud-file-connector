@IsTest
private class CredentialServiceTest {
    private static FakeCredentialGateway useFake() {
        FakeCredentialGateway fake = new FakeCredentialGateway();
        CredentialService.gateway = fake;
        return fake;
    }

    @IsTest
    static void describeListsPrincipalsWithStatus() {
        useFake();

        CredentialService.ConnectionData data = CredentialService.describe(FakeCredentialGateway.NAMED_CREDENTIAL);

        Assert.isNull(data.error);
        Assert.areEqual('https://www.example.com', data.endpoint);
        Assert.areEqual(1, data.principals.size());
        CredentialService.PrincipalData principal = data.principals[0];
        Assert.areEqual('Test_Drive_EC/IntegrationUser', principal.key);
        Assert.areEqual('IntegrationUser', principal.name);
        Assert.areEqual('NamedPrincipal', principal.type);
        Assert.areEqual('Configured', principal.status);
        Assert.isTrue(principal.configured);
        Assert.isTrue(principal.canConnect);
    }

    @IsTest
    static void describeShowsNotConfiguredAndNonOAuth() {
        FakeCredentialGateway fake = useFake();
        fake.configured = false;
        fake.isOAuth = false;

        CredentialService.PrincipalData principal = CredentialService.describe(FakeCredentialGateway.NAMED_CREDENTIAL)
            .principals[0];

        Assert.isFalse(principal.configured);
        Assert.areEqual('NotConfigured', principal.status);
        Assert.isFalse(principal.canConnect, 'Only OAuth credentials have a browser sign-in');
    }

    @IsTest
    static void describeReturnsErrorInsteadOfThrowing() {
        useFake().fail = true;

        CredentialService.ConnectionData data = CredentialService.describe('Missing_NC');

        Assert.isTrue(data.error.contains('Missing_NC'), data.error);
        Assert.isTrue(data.principals.isEmpty());
    }

    @IsTest
    static void existsChecksTheCredential() {
        useFake();

        Assert.isTrue(CredentialService.exists(FakeCredentialGateway.NAMED_CREDENTIAL));
        Assert.isFalse(CredentialService.exists('Missing_NC'));
        Assert.isFalse(CredentialService.exists(' '));
    }

    @IsTest
    static void connectUrlBuildsOAuthRequestWithReturnUrl() {
        FakeCredentialGateway fake = useFake();

        String url = CredentialService.connectUrl(
            FakeCredentialGateway.NAMED_CREDENTIAL,
            'Test_Drive_EC/IntegrationUser',
            'https://example.my.salesforce.com/lightning/n/Cloud_Connector_Settings'
        );

        Assert.areEqual(FakeCredentialGateway.AUTH_URL, url);
        Assert.areEqual('Test_Drive_EC', fake.lastAuthInput.externalCredential);
        Assert.areEqual('IntegrationUser', fake.lastAuthInput.principalName);
        Assert.areEqual(ConnectApi.CredentialPrincipalType.NamedPrincipal, fake.lastAuthInput.principalType);
        Assert.isTrue(fake.lastAuthInput.returnUrl.endsWith('/lightning/n/Cloud_Connector_Settings'));
    }

    @IsTest
    static void connectUrlRejectsUnknownOrNonOAuthPrincipal() {
        FakeCredentialGateway fake = useFake();
        try {
            CredentialService.connectUrl(FakeCredentialGateway.NAMED_CREDENTIAL, 'Other/Nobody', null);
            Assert.fail('Expected CredentialException');
        } catch (CredentialService.CredentialException e) {
            Assert.isTrue(e.getMessage().contains('Other/Nobody'), e.getMessage());
        }

        fake.isOAuth = false;
        try {
            CredentialService.connectUrl(FakeCredentialGateway.NAMED_CREDENTIAL, 'Test_Drive_EC/IntegrationUser', null);
            Assert.fail('Expected CredentialException');
        } catch (CredentialService.CredentialException e) {
            Assert.isNull(fake.lastAuthInput, 'No sign-in URL requested');
        }
    }

    @IsTest
    static void realGatewayPassesThroughToConnectApi() {
        // ConnectApi isn't available in data-isolated tests; each call must still reach it.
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
        Assert.areEqual(3, reached, 'ConnectApi rejects every call in data-isolated tests');
    }
}
