/**
 * In-memory ICredentialGateway. ConnectApi output objects can be built in tests (not outside them).
 */
@IsTest
public class FakeCredentialGateway implements ICredentialGateway {
    public static final String NAMED_CREDENTIAL = TestDataFactory.TEST_NAMED_CREDENTIAL;
    public static final String EXTERNAL_CREDENTIAL = 'Test_Drive_EC';
    public static final String AUTH_URL = 'https://example.my.salesforce.com/services/auth/xds/Test_Auth';

    public Boolean fail = false;
    public Boolean isOAuth = true;
    public Boolean configured = true;
    public ConnectApi.OAuthCredentialAuthUrlInput lastAuthInput;

    public ConnectApi.NamedCredential getNamedCredential(String developerName) {
        if (fail || developerName != NAMED_CREDENTIAL) {
            throw new CredentialService.CredentialException('Named credential not found: ' + developerName);
        }
        ConnectApi.NamedCredential credential = new ConnectApi.NamedCredential();
        credential.developerName = NAMED_CREDENTIAL;
        credential.calloutUrl = 'https://www.example.com';
        ConnectApi.ExternalCredential reference = new ConnectApi.ExternalCredential();
        reference.developerName = EXTERNAL_CREDENTIAL;
        credential.externalCredentials = new List<ConnectApi.ExternalCredential>{ reference };
        return credential;
    }

    public ConnectApi.ExternalCredential getExternalCredential(String developerName) {
        ConnectApi.ExternalCredential external = new ConnectApi.ExternalCredential();
        external.developerName = developerName;
        external.authenticationProtocol = isOAuth
            ? ConnectApi.CredentialAuthenticationProtocol.OAuth
            : ConnectApi.CredentialAuthenticationProtocol.Custom;
        ConnectApi.ExternalCredentialPrincipal principal = new ConnectApi.ExternalCredentialPrincipal();
        principal.principalName = 'IntegrationUser';
        principal.principalType = ConnectApi.CredentialPrincipalType.NamedPrincipal;
        principal.authenticationStatus = configured
            ? ConnectApi.CredentialAuthenticationStatus.Configured
            : ConnectApi.CredentialAuthenticationStatus.NotConfigured;
        external.principals = new List<ConnectApi.ExternalCredentialPrincipal>{ principal };
        return external;
    }

    public ConnectApi.OAuthCredentialAuthUrl getOAuthCredentialAuthUrl(ConnectApi.OAuthCredentialAuthUrlInput input) {
        lastAuthInput = input;
        ConnectApi.OAuthCredentialAuthUrl result = new ConnectApi.OAuthCredentialAuthUrl();
        result.authenticationUrl = AUTH_URL;
        return result;
    }
}
