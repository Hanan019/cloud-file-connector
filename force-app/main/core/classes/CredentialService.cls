/**
 * Salesforce credentials behind storage accounts (ADR-0010, ADR-0011): creates and deletes the
 * External + Named Credential pair for an account, reports the sign-in status of its principal,
 * builds the OAuth sign-in URL ("Connect") and removes stored tokens ("Disconnect").
 * Provider-agnostic: provider specifics come in a StorageCredentialTemplate.
 */
public with sharing class CredentialService {
    public static final String PRINCIPAL_NAME = 'IntegrationUser';
    public static final String STATUS_CONFIGURED = 'Configured';
    private static final String OAUTH = 'OAuth';

    @TestVisible
    private static ICredentialGateway gateway = new ConnectApiCredentialGateway();

    /** Sign-in state of one account's principal. */
    public class PrincipalStatus {
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Boolean configured = false;
        @AuraEnabled
        public Boolean canConnect = false;
        @AuraEnabled
        public String error;
    }

    /** Never throws: a missing credential or no access comes back in PrincipalStatus.error. */
    public static PrincipalStatus status(String externalCredential, String principalName) {
        PrincipalStatus result = new PrincipalStatus();
        try {
            ConnectApi.ExternalCredential external = gateway.getExternalCredential(externalCredential);
            result.canConnect = String.valueOf(external.authenticationProtocol) == OAUTH;
            for (ConnectApi.ExternalCredentialPrincipal principal : external.principals) {
                if (principal.principalName == principalName) {
                    result.status = String.valueOf(principal.authenticationStatus);
                    result.configured = result.status == STATUS_CONFIGURED;
                }
            }
        } catch (Exception e) {
            result.error = e.getMessage();
        }
        return result;
    }

    public static Boolean exists(String namedCredential) {
        if (String.isBlank(namedCredential)) {
            return false;
        }
        try {
            return gateway.getNamedCredential(namedCredential) != null;
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * Creates an OAuth External Credential (browser flow through the org's Auth Provider) with one named
     * principal, and a Named Credential that uses it. The OAuth scope is set once, on the External
     * Credential. Returns the principal Id for access grants.
     */
    public static Id createCredentials(
        String namedCredential,
        String externalCredential,
        String label,
        StorageCredentialTemplate template,
        String authProvider
    ) {
        ConnectApi.ExternalCredentialInput external = new ConnectApi.ExternalCredentialInput();
        external.developerName = externalCredential;
        external.masterLabel = label;
        external.authenticationProtocol = ConnectApi.CredentialAuthenticationProtocol.OAuth;
        external.parameters = new List<ConnectApi.ExternalCredentialParameterInput>{
            parameter('Scope', ConnectApi.ExternalCredentialParameterType.AuthParameter, template.scope),
            parameter('AuthProvider', ConnectApi.ExternalCredentialParameterType.AuthProvider, authProvider)
        };
        ConnectApi.ExternalCredentialPrincipalInput principal = new ConnectApi.ExternalCredentialPrincipalInput();
        principal.principalName = PRINCIPAL_NAME;
        principal.principalType = ConnectApi.CredentialPrincipalType.NamedPrincipal;
        principal.sequenceNumber = 1;
        // Scope lives only on the External Credential. Salesforce appends a principal Scope to it, so
        // setting both sent every scope twice to the provider (ADR-0012).
        principal.parameters = new List<ConnectApi.ExternalCredentialParameterInput>();
        external.principals = new List<ConnectApi.ExternalCredentialPrincipalInput>{ principal };
        ConnectApi.ExternalCredential created = gateway.createExternalCredential(external);

        ConnectApi.NamedCredentialInput named = new ConnectApi.NamedCredentialInput();
        named.developerName = namedCredential;
        named.masterLabel = label;
        named.type = ConnectApi.NamedCredentialType.SecuredEndpoint;
        named.calloutUrl = template.calloutUrl;
        ConnectApi.ExternalCredentialInput reference = new ConnectApi.ExternalCredentialInput();
        reference.developerName = externalCredential;
        named.externalCredentials = new List<ConnectApi.ExternalCredentialInput>{ reference };
        ConnectApi.NamedCredentialCalloutOptionsInput options = new ConnectApi.NamedCredentialCalloutOptionsInput();
        options.generateAuthorizationHeader = true;
        options.allowMergeFieldsInHeader = false;
        options.allowMergeFieldsInBody = false;
        named.calloutOptions = options;
        gateway.createNamedCredential(named);

        for (ConnectApi.ExternalCredentialPrincipal createdPrincipal : created.principals) {
            if (createdPrincipal.principalName == PRINCIPAL_NAME) {
                return createdPrincipal.id;
            }
        }
        return null;
    }

    /** OAuth sign-in URL. Salesforce shows the provider's consent screen, then returns to returnUrl. */
    public static String connectUrl(String externalCredential, String principalName, String returnUrl) {
        ConnectApi.OAuthCredentialAuthUrlInput input = new ConnectApi.OAuthCredentialAuthUrlInput();
        input.externalCredential = externalCredential;
        input.principalName = principalName;
        input.principalType = ConnectApi.CredentialPrincipalType.NamedPrincipal;
        input.returnUrl = returnUrl;
        return gateway.getOAuthCredentialAuthUrl(input).authenticationUrl;
    }

    /** Removes the stored tokens. The account stays configured and can be connected again. */
    public static void disconnect(String externalCredential, String principalName) {
        gateway.deleteCredential(externalCredential, principalName);
    }

    /** Deletes the Named Credential first (it depends on the External Credential). */
    public static void deleteCredentials(String namedCredential, String externalCredential) {
        gateway.deleteNamedCredential(namedCredential);
        gateway.deleteExternalCredential(externalCredential);
    }

    private static ConnectApi.ExternalCredentialParameterInput parameter(
        String name,
        ConnectApi.ExternalCredentialParameterType type,
        String value
    ) {
        ConnectApi.ExternalCredentialParameterInput input = new ConnectApi.ExternalCredentialParameterInput();
        input.parameterName = name;
        input.parameterType = type;
        input.parameterValue = value;
        return input;
    }

    public class CredentialException extends Exception {
    }
}
