/**
 * In-memory ICredentialGateway. ConnectApi output objects can be built in tests (not outside them).
 * Records every update/disconnect so tests can assert on them.
 */
@IsTest
public class FakeCredentialGateway implements ICredentialGateway {
    public static final String AUTH_URL = 'https://example.my.salesforce.com/services/auth/xds/Test_Auth';
    public static final Id PRINCIPAL_ID = '0pu000000000001AAA';

    /** Named Credentials that "exist": the test credential and the packaged slots. */
    public Set<String> existing = new Set<String>{
        TestDataFactory.TEST_NAMED_CREDENTIAL,
        'CFC_Storage_1',
        'CFC_Storage_2',
        'CFC_Storage_3'
    };
    public Boolean fail = false;
    public Boolean isOAuth = true;
    public Boolean configured = true;
    public Boolean failDisconnect = false;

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

    public ConnectApi.ExternalCredential updateExternalCredential(
        String developerName,
        ConnectApi.ExternalCredentialInput input
    ) {
        calls.add('updateExternal:' + developerName + '/' + input.authenticationProtocol);
        lastExternalInput = input;
        ConnectApi.ExternalCredential updated = new ConnectApi.ExternalCredential();
        updated.developerName = developerName;
        updated.principals = new List<ConnectApi.ExternalCredentialPrincipal>{ principal() };
        return updated;
    }

    public ConnectApi.NamedCredential updateNamedCredential(
        String developerName,
        ConnectApi.NamedCredentialInput input
    ) {
        calls.add('updateNamed:' + developerName + '/' + input.calloutUrl);
        lastNamedInput = input;
        ConnectApi.NamedCredential updated = new ConnectApi.NamedCredential();
        updated.developerName = developerName;
        return updated;
    }

    public void deleteCredential(String externalCredential, String principalName) {
        calls.add('disconnect:' + externalCredential + '/' + principalName);
        if (failDisconnect) {
            throw new CredentialService.CredentialException('Not signed in');
        }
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
