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

    public ConnectApi.ExternalCredential updateExternalCredential(
        String developerName,
        ConnectApi.ExternalCredentialInput input
    ) {
        return ConnectApi.NamedCredentials.updateExternalCredential(developerName, input);
    }

    public ConnectApi.NamedCredential updateNamedCredential(
        String developerName,
        ConnectApi.NamedCredentialInput input
    ) {
        return ConnectApi.NamedCredentials.updateNamedCredential(developerName, input);
    }

    public void deleteCredential(String externalCredential, String principalName) {
        ConnectApi.NamedCredentials.deleteCredential(
            externalCredential,
            principalName,
            ConnectApi.CredentialPrincipalType.NamedPrincipal
        );
    }
}
