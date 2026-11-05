/**
 * Real ICredentialGateway: one-line pass-throughs to ConnectApi.NamedCredentials.
 */
public with sharing class ConnectApiCredentialGateway implements ICredentialGateway {
    public ConnectApi.NamedCredential getNamedCredential(String developerName) {
        return ConnectApi.NamedCredentials.getNamedCredential(developerName);
    }

    public ConnectApi.ExternalCredential getExternalCredential(String developerName) {
        return ConnectApi.NamedCredentials.getExternalCredential(developerName);
    }

    public ConnectApi.OAuthCredentialAuthUrl getOAuthCredentialAuthUrl(ConnectApi.OAuthCredentialAuthUrlInput input) {
        return ConnectApi.NamedCredentials.getOAuthCredentialAuthUrl(input);
    }

    public ConnectApi.ExternalCredential createExternalCredential(ConnectApi.ExternalCredentialInput input) {
        return ConnectApi.NamedCredentials.createExternalCredential(input);
    }

    public ConnectApi.NamedCredential createNamedCredential(ConnectApi.NamedCredentialInput input) {
        return ConnectApi.NamedCredentials.createNamedCredential(input);
    }

    public void deleteCredential(String externalCredential, String principalName) {
        ConnectApi.NamedCredentials.deleteCredential(
            externalCredential,
            principalName,
            ConnectApi.CredentialPrincipalType.NamedPrincipal
        );
    }

    public void deleteNamedCredential(String developerName) {
        ConnectApi.NamedCredentials.deleteNamedCredential(developerName);
    }

    public void deleteExternalCredential(String developerName) {
        ConnectApi.NamedCredentials.deleteExternalCredential(developerName);
    }
}
