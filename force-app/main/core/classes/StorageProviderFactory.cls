/**
 * Creates the IStorageProvider for a storage account (ADR-0001, ADR-0011).
 * Adding a provider = one new branch in create() and credentialTemplate().
 */
public with sharing class StorageProviderFactory {
    public static final String GOOGLE_DRIVE = 'Google_Drive';

    /** True when an adapter exists for this Provider__c value (the global value set may list more). */
    public static Boolean isSupported(String provider) {
        return provider == GOOGLE_DRIVE;
    }

    public static IStorageProvider create(Cloud_Storage_Account__c account) {
        if (account == null || String.isBlank(account.Named_Credential__c)) {
            throw new StorageProviderException('The storage account has no Named Credential.');
        }
        switch on account.Provider__c {
            when 'Google_Drive' {
                return new GoogleDriveProvider(account.Named_Credential__c);
            }
            when else {
                throw new StorageProviderException('Unsupported storage provider: ' + account.Provider__c);
            }
        }
    }

    /** Callout URL and OAuth scope for credentials the app creates for a new account. */
    public static StorageCredentialTemplate credentialTemplate(String provider) {
        switch on provider {
            when 'Google_Drive' {
                return GoogleDriveProvider.credentialTemplate();
            }
            when else {
                throw new StorageProviderException('Unsupported storage provider: ' + provider);
            }
        }
    }
}
