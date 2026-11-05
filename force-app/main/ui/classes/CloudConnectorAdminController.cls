/**
 * Backs the Cloud Connector app's Settings tab: settings, storage accounts, connect and test.
 * Logic lives in ConnectorSettingsService / CredentialService; this class only adapts errors for the UI.
 */
public with sharing class CloudConnectorAdminController {
    @TestVisible
    private static final String SETTINGS_TAB = 'Cloud_Connector_Settings';

    @AuraEnabled
    public static ConnectorSettingsService.SettingsData getSettings() {
        try {
            return ConnectorSettingsService.read();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Starts saving; the tab confirms by reading the settings back. Returns the deployment job id. */
    @AuraEnabled
    public static String saveSettings(String settingsJson) {
        try {
            ConnectorSettingsService.SettingsData input = (ConnectorSettingsService.SettingsData) JSON.deserialize(
                settingsJson,
                ConnectorSettingsService.SettingsData.class
            );
            return ConnectorSettingsService.save(input);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static CredentialService.ConnectionData getConnection() {
        try {
            return CredentialService.describe(CloudConnectorSettings.get().Named_Credential__c);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** OAuth sign-in URL for one account; the user comes back to the Settings tab afterwards. */
    @AuraEnabled
    public static String getConnectUrl(String principalKey) {
        try {
            if (!ConnectorSettingsService.canManage()) {
                throw new ConnectorSettingsService.SettingsException(System.Label.CFC_Error_No_Permission);
            }
            return CredentialService.connectUrl(
                CloudConnectorSettings.get().Named_Credential__c,
                principalKey,
                settingsTabUrl()
            );
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Calls the provider with the configured credential and returns the signed-in account. */
    @AuraEnabled
    public static StorageAccount testConnection() {
        try {
            return StorageProviderFactory.create().getAccount();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Works with or without a package namespace (tab API names get the prefix). */
    @TestVisible
    private static String settingsTabUrl() {
        String className = CloudConnectorAdminController.class.getName();
        String prefix = className.contains('.') ? className.substringBefore('.') + '__' : '';
        return URL.getOrgDomainUrl().toExternalForm() + '/lightning/n/' + prefix + SETTINGS_TAB;
    }

    private static AuraHandledException toAuraException(Exception e) {
        AuraHandledException auraException = new AuraHandledException(e.getMessage());
        auraException.setMessage(e.getMessage());
        return auraException;
    }
}
