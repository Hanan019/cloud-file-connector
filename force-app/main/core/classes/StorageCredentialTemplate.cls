/**
 * What a provider needs in a new Named/External Credential: callout base URL and OAuth scope.
 * Each provider adapter supplies one, so core never hard-codes provider endpoints (ADR-0011).
 */
public with sharing class StorageCredentialTemplate {
    public String calloutUrl;
    public String scope;

    public StorageCredentialTemplate(String calloutUrl, String scope) {
        this.calloutUrl = calloutUrl;
        this.scope = scope;
    }
}
