/**
 * Returns the IStorageProvider configured in Cloud_Connector_Setting__mdt.Provider__c (ADR-0001).
 * Adding a provider = one new branch in create().
 */
public with sharing class StorageProviderFactory {
    public static final String GOOGLE_DRIVE = 'Google_Drive';

    public static IStorageProvider create() {
        return create(CloudConnectorSettings.get());
    }

    /** True when an adapter exists for this Provider__c value (the global value set may list more). */
    public static Boolean isSupported(String provider) {
        return provider == GOOGLE_DRIVE;
    }

    public static IStorageProvider create(Cloud_Connector_Setting__mdt setting) {
        if (String.isBlank(setting.Named_Credential__c)) {
            throw new StorageProviderException('Named_Credential__c is not set in Cloud Connector Settings.');
        }
        switch on setting.Provider__c {
            when 'Google_Drive' {
                return new GoogleDriveProvider(setting.Named_Credential__c);
            }
            when else {
                throw new StorageProviderException('Unsupported storage provider: ' + setting.Provider__c);
            }
        }
    }
}
