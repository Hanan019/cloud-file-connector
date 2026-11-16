/**
 * Thin wrapper over ConnectApi.NamedCredentials so the logic around it can be tested without
 * SeeAllData (ConnectApi calls aren't supported in data-isolated tests; ADR-0010, ADR-0013).
 */
public interface ICredentialGateway {
    ConnectApi.NamedCredential getNamedCredential(String developerName);
    ConnectApi.ExternalCredential getExternalCredential(String developerName);
    ConnectApi.OAuthCredentialAuthUrl getOAuthCredentialAuthUrl(ConnectApi.OAuthCredentialAuthUrlInput input);
    ConnectApi.ExternalCredential updateExternalCredential(
        String developerName,
        ConnectApi.ExternalCredentialInput input
    );
    ConnectApi.NamedCredential updateNamedCredential(String developerName, ConnectApi.NamedCredentialInput input);
    /** Removes the stored sign-in (tokens) of one principal. */
    void deleteCredential(String externalCredential, String principalName);
}
