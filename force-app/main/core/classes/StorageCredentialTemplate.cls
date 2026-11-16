/**
 * What a provider needs in its credential slot (ADR-0013): callout base URL, OAuth scope and the Auth
 * Provider types that can sign in to it (AuthProvider.ProviderType values).
 * Each provider adapter supplies one, so core never hard-codes provider endpoints (ADR-0011).
 */
public with sharing class StorageCredentialTemplate {
    public String calloutUrl;
    public String scope;
    public Set<String> authProviderTypes;

    public StorageCredentialTemplate(String calloutUrl, String scope, Set<String> authProviderTypes) {
        this.calloutUrl = calloutUrl;
        this.scope = scope;
        this.authProviderTypes = authProviderTypes;
    }
}
