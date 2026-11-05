/**
 * Thin wrapper over ConnectApi.NamedCredentials so the logic around it can be tested without
 * SeeAllData (ConnectApi calls aren't supported in data-isolated tests; ADR-0010).
 */
public interface ICredentialGateway {
    ConnectApi.NamedCredential getNamedCredential(String developerName);
    ConnectApi.ExternalCredential getExternalCredential(String developerName);
    ConnectApi.OAuthCredentialAuthUrl getOAuthCredentialAuthUrl(ConnectApi.OAuthCredentialAuthUrlInput input);
}
