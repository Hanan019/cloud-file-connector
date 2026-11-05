/**
 * Provider-neutral account info returned by IStorageProvider.getAccount() ("Test connection").
 */
public with sharing class StorageAccount {
    @AuraEnabled
    public String email;
    @AuraEnabled
    public String displayName;
    /** Bytes used. Null if the provider doesn't report it. */
    @AuraEnabled
    public Long usageBytes;
    /** Storage limit in bytes. Null means unlimited or not reported. */
    @AuraEnabled
    public Long limitBytes;
}
