/**
 * Storage accounts behind the configured Named Credential: lists External Credential principals with
 * their status and builds the OAuth sign-in URL for "Connect" (ADR-0010). Provider-agnostic: it only
 * knows Salesforce credentials, not Google.
 */
public with sharing class CredentialService {
    private static final String OAUTH = 'OAuth';

    @TestVisible
    private static ICredentialGateway gateway = new ConnectApiCredentialGateway();

    public class ConnectionData {
        @AuraEnabled
        public String namedCredential;
        @AuraEnabled
        public String endpoint;
        @AuraEnabled
        public List<PrincipalData> principals = new List<PrincipalData>();
        @AuraEnabled
        public String error;
    }

    public class PrincipalData {
        /** "<External Credential>/<principal>" so it is unique across external credentials. */
        @AuraEnabled
        public String key;
        @AuraEnabled
        public String externalCredential;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String type;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Boolean configured;
        /** Only OAuth credentials have a browser sign-in. */
        @AuraEnabled
        public Boolean canConnect;
    }

    /** Never throws: problems (missing credential, no access) come back in ConnectionData.error. */
    public static ConnectionData describe(String namedCredential) {
        ConnectionData data = new ConnectionData();
        data.namedCredential = namedCredential;
        try {
            ConnectApi.NamedCredential credential = gateway.getNamedCredential(namedCredential);
            data.endpoint = credential.calloutUrl;
            for (ConnectApi.ExternalCredential reference : credential.externalCredentials) {
                ConnectApi.ExternalCredential external = gateway.getExternalCredential(reference.developerName);
                Boolean isOAuth = String.valueOf(external.authenticationProtocol) == OAUTH;
                for (ConnectApi.ExternalCredentialPrincipal principal : external.principals) {
                    data.principals.add(toPrincipal(external.developerName, principal, isOAuth));
                }
            }
        } catch (Exception e) {
            data.error = e.getMessage();
        }
        return data;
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
     * Sign-in URL for one principal. Salesforce sends the user to the provider's consent screen and
     * then back to returnUrl.
     */
    public static String connectUrl(String namedCredential, String principalKey, String returnUrl) {
        PrincipalData target;
        for (PrincipalData principal : describe(namedCredential).principals) {
            if (principal.key == principalKey) {
                target = principal;
            }
        }
        if (target == null || target.canConnect != true) {
            throw new CredentialException(
                LabelFormatter.format(System.Label.CFC_Error_Principal, new List<Object>{ principalKey })
            );
        }
        ConnectApi.OAuthCredentialAuthUrlInput input = new ConnectApi.OAuthCredentialAuthUrlInput();
        input.externalCredential = target.externalCredential;
        input.principalName = target.name;
        input.principalType = ConnectApi.CredentialPrincipalType.valueOf(target.type);
        input.returnUrl = returnUrl;
        return gateway.getOAuthCredentialAuthUrl(input).authenticationUrl;
    }

    private static PrincipalData toPrincipal(
        String externalCredential,
        ConnectApi.ExternalCredentialPrincipal principal,
        Boolean isOAuth
    ) {
        PrincipalData data = new PrincipalData();
        data.externalCredential = externalCredential;
        data.name = principal.principalName;
        data.key = externalCredential + '/' + principal.principalName;
        data.type = String.valueOf(principal.principalType);
        data.status = String.valueOf(principal.authenticationStatus);
        data.configured = data.status == 'Configured';
        data.canConnect = isOAuth;
        return data;
    }

    public class CredentialException extends Exception {
    }
}
