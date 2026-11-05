/**
 * In-memory ICredentialGateway. ConnectApi output objects can be built in tests (not outside them).
 * Records every create/delete so tests can assert on them.
 */
@IsTest
public class FakeCredentialGateway implements ICredentialGateway {
    public static final String AUTH_URL = 'https://example.my.salesforce.com/services/auth/xds/Test_Auth';
    public static final Id PRINCIPAL_ID = '0pu000000000001AAA';

    /** Named Credentials that "exist". */
    public Set<String> existing = new Set<String>{ TestDataFactory.TEST_NAMED_CREDENTIAL };
    public Boolean fail = false;
    public Boolean isOAuth = true;
    public Boolean configured = true;

    public ConnectApi.OAuthCredentialAuthUrlInput lastAuthInput;
    public ConnectApi.ExternalCredentialInput lastExternalInput;
    public ConnectApi.NamedCredentialInput lastNamedInput;
    public List<String> calls = new List<String>();

    public ConnectApi.NamedCredential getNamedCredential(String developerName) {
        if (fail || !existing.contains(developerName)) {
            throw new CredentialService.CredentialException('Named credential not found: ' + developerName);
        }
        ConnectApi.NamedCredential credential = new ConnectApi.NamedCredential();
        credential.developerName = developerName;
        credential.calloutUrl = 'https://www.example.com';
        return credential;
    }

    public ConnectApi.ExternalCredential getExternalCredential(String developerName) {
        if (fail) {
            throw new CredentialService.CredentialException('External credential not found: ' + developerName);
        }
        ConnectApi.ExternalCredential external = new ConnectApi.ExternalCredential();
        external.developerName = developerName;
        external.authenticationProtocol = isOAuth
            ? ConnectApi.CredentialAuthenticationProtocol.OAuth
            : ConnectApi.CredentialAuthenticationProtocol.Custom;
        external.principals = new List<ConnectApi.ExternalCredentialPrincipal>{ principal() };
        return external;
    }

    public ConnectApi.OAuthCredentialAuthUrl getOAuthCredentialAuthUrl(ConnectApi.OAuthCredentialAuthUrlInput input) {
        lastAuthInput = input;
        ConnectApi.OAuthCredentialAuthUrl result = new ConnectApi.OAuthCredentialAuthUrl();
        result.authenticationUrl = AUTH_URL;
        return result;
    }

    public ConnectApi.ExternalCredential createExternalCredential(ConnectApi.ExternalCredentialInput input) {
        calls.add('createExternal:' + input.developerName);
        lastExternalInput = input;
        ConnectApi.ExternalCredential created = new ConnectApi.ExternalCredential();
        created.developerName = input.developerName;
        created.principals = new List<ConnectApi.ExternalCredentialPrincipal>{ principal() };
        return created;
    }

    public ConnectApi.NamedCredential createNamedCredential(ConnectApi.NamedCredentialInput input) {
        calls.add('createNamed:' + input.developerName);
        lastNamedInput = input;
        existing.add(input.developerName);
        ConnectApi.NamedCredential created = new ConnectApi.NamedCredential();
        created.developerName = input.developerName;
        return created;
    }

    public void deleteCredential(String externalCredential, String principalName) {
        calls.add('disconnect:' + externalCredential + '/' + principalName);
    }

    public void deleteNamedCredential(String developerName) {
        calls.add('deleteNamed:' + developerName);
        existing.remove(developerName);
    }

    public void deleteExternalCredential(String developerName) {
        calls.add('deleteExternal:' + developerName);
    }

    private ConnectApi.ExternalCredentialPrincipal principal() {
        ConnectApi.ExternalCredentialPrincipal principal = new ConnectApi.ExternalCredentialPrincipal();
        principal.id = PRINCIPAL_ID;
        principal.principalName = CredentialService.PRINCIPAL_NAME;
        principal.principalType = ConnectApi.CredentialPrincipalType.NamedPrincipal;
        principal.authenticationStatus = configured
            ? ConnectApi.CredentialAuthenticationStatus.Configured
            : ConnectApi.CredentialAuthenticationStatus.NotConfigured;
        return principal;
    }
}
