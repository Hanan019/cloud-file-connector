/**
 * Salesforce credentials behind storage accounts (ADR-0010, ADR-0011, ADR-0013): claims and releases the
 * packaged External + Named Credential slot of an account, reports the sign-in status of its principal,
 * builds the OAuth sign-in URL ("Connect") and removes stored tokens ("Disconnect").
 * Provider-agnostic: provider specifics come in a StorageCredentialTemplate.
 */
public with sharing class CredentialService {
    public static final String PRINCIPAL_NAME = 'IntegrationUser';
    public static final String STATUS_CONFIGURED = 'Configured';
    private static final String OAUTH = 'OAuth';
    /** URL of an unclaimed slot; same as in the packaged Named Credential metadata. */
    public static final String SLOT_URL = 'https://cloud-connector.invalid';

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
     * Claims a packaged credential slot (ADR-0013) for a provider: the slot's External Credential becomes
     * OAuth through the org's Auth Provider with the provider's scope, and its Named Credential points at the
     * provider's callout URL. Callouts stay enabled (set in the packaged metadata; Apex can't set it).
     * Returns the principal Id for access grants (it doesn't change when the slot is updated).
     */
    public static Id configureSlot(
        String namedCredential,
        String externalCredential,
        String label,
        StorageCredentialTemplate template,
        String authProvider
    ) {
        // Scope only on the External Credential: Salesforce appends a principal Scope to it (ADR-0012).
        ConnectApi.ExternalCredential updated = gateway.updateExternalCredential(
            externalCredential,
            externalInput(
                externalCredential,
                label,
                ConnectApi.CredentialAuthenticationProtocol.OAuth,
                new List<ConnectApi.ExternalCredentialParameterInput>{
                    parameter('Scope', ConnectApi.ExternalCredentialParameterType.AuthParameter, template.scope),
                    parameter('AuthProvider', ConnectApi.ExternalCredentialParameterType.AuthProvider, authProvider)
                }
            )
        );
        gateway.updateNamedCredential(
            namedCredential,
            namedInput(namedCredential, externalCredential, label, template.calloutUrl)
        );
        for (ConnectApi.ExternalCredentialPrincipal principal : updated.principals) {
            if (principal.principalName == PRINCIPAL_NAME) {
                return principal.id;
            }
        }
        return null;
    }

    /**
     * Returns a slot to its unclaimed packaged state: stored tokens removed, Custom protocol without
     * parameters, placeholder URL. The slot can then be claimed by the next account.
     */
    public static void releaseSlot(String namedCredential, String externalCredential, String label) {
        try {
            gateway.deleteCredential(externalCredential, PRINCIPAL_NAME);
        } catch (Exception e) {
            // Never signed in: there are no tokens to remove.
        }
        gateway.updateExternalCredential(
            externalCredential,
            externalInput(
                externalCredential,
                label,
                ConnectApi.CredentialAuthenticationProtocol.Custom,
                new List<ConnectApi.ExternalCredentialParameterInput>()
            )
        );
        gateway.updateNamedCredential(
            namedCredential,
            namedInput(namedCredential, externalCredential, label, SLOT_URL)
        );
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

    private static ConnectApi.ExternalCredentialInput externalInput(
        String developerName,
        String label,
        ConnectApi.CredentialAuthenticationProtocol protocol,
        List<ConnectApi.ExternalCredentialParameterInput> parameters
    ) {
        ConnectApi.ExternalCredentialInput input = new ConnectApi.ExternalCredentialInput();
        input.developerName = developerName;
        input.masterLabel = label;
        input.authenticationProtocol = protocol;
        input.parameters = parameters;
        ConnectApi.ExternalCredentialPrincipalInput principal = new ConnectApi.ExternalCredentialPrincipalInput();
        principal.principalName = PRINCIPAL_NAME;
        principal.principalType = ConnectApi.CredentialPrincipalType.NamedPrincipal;
        principal.sequenceNumber = 1;
        principal.parameters = new List<ConnectApi.ExternalCredentialParameterInput>();
        input.principals = new List<ConnectApi.ExternalCredentialPrincipalInput>{ principal };
        return input;
    }

    private static ConnectApi.NamedCredentialInput namedInput(
        String developerName,
        String externalCredential,
        String label,
        String calloutUrl
    ) {
        ConnectApi.NamedCredentialInput input = new ConnectApi.NamedCredentialInput();
        input.developerName = developerName;
        input.masterLabel = label;
        input.type = ConnectApi.NamedCredentialType.SecuredEndpoint;
        input.calloutUrl = calloutUrl;
        ConnectApi.ExternalCredentialInput reference = new ConnectApi.ExternalCredentialInput();
        reference.developerName = externalCredential;
        input.externalCredentials = new List<ConnectApi.ExternalCredentialInput>{ reference };
        ConnectApi.NamedCredentialCalloutOptionsInput options = new ConnectApi.NamedCredentialCalloutOptionsInput();
        options.generateAuthorizationHeader = true;
        options.allowMergeFieldsInHeader = false;
        options.allowMergeFieldsInBody = false;
        input.calloutOptions = options;
        return input;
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
