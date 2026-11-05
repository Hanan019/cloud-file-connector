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
}
