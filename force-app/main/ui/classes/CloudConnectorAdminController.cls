/**
 * Backs the Cloud Connector app's Settings tab: global settings, storage accounts and object routing.
 * Logic lives in ConnectorSettingsService, StorageAccountService, ObjectSettingService and BackfillService; this class only
 * adapts input and errors for the UI.
 */
public with sharing class CloudConnectorAdminController {
    @TestVisible
    private static final String SETTINGS_TAB = 'Cloud_Connector_Settings';

    // ---------- global settings ----------

    @AuraEnabled
    public static ConnectorSettingsService.SettingsData getSettings() {
        try {
            return ConnectorSettingsService.read();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Turns the hourly retry of failed files on or off (ADR-0016). */
    @AuraEnabled
    public static void setRetrySchedule(Boolean enabled) {
        try {
            FileRetryService.setScheduled(enabled);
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

    // ---------- storage accounts ----------

    @AuraEnabled
    public static List<StorageAccountService.AccountData> getAccounts() {
        try {
            return StorageAccountService.listAccounts();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Add account, step 1: creates the credentials (setup objects only). */
    @AuraEnabled
    public static StorageAccountService.CredentialSetup prepareAccount(
        String name,
        String provider,
        String rootFolderId,
        String authProvider
    ) {
        try {
            return StorageAccountService.prepareAccount(name, provider, rootFolderId, authProvider);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Add account, step 2: saves the account record in its own transaction. */
    @AuraEnabled
    public static Id registerAccount(
        String name,
        String provider,
        String rootFolderId,
        String namedCredential,
        String authProvider
    ) {
        try {
            return StorageAccountService.registerAccount(name, provider, rootFolderId, namedCredential, authProvider);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Auth Providers that fit a storage provider, for the Add account dialog. */
    @AuraEnabled
    public static StorageAccountService.AuthProviderChoice getAuthProviders(String provider) {
        try {
            return StorageAccountService.authProviders(provider);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** OAuth sign-in URL for an account; the user comes back to the Settings tab afterwards. */
    @AuraEnabled
    public static String getConnectUrl(Id accountId) {
        try {
            return StorageAccountService.connectUrl(accountId, settingsTabUrl());
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static void disconnectAccount(Id accountId) {
        try {
            StorageAccountService.disconnect(accountId);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Remove, step 1: deletes the record. Returns the credential to clean up in step 2 (or null). */
    @AuraEnabled
    public static String removeAccount(Id accountId) {
        try {
            return StorageAccountService.removeAccount(accountId);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Remove, step 2: deletes the app-created credentials in their own transaction. */
    @AuraEnabled
    public static void releaseAccountCredentials(String namedCredential) {
        try {
            StorageAccountService.releaseAccountCredentials(namedCredential);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Calls the provider with the account's credential and returns the signed-in account. */
    @AuraEnabled
    public static StorageAccount testAccount(Id accountId) {
        try {
            return StorageAccountService.testAccount(accountId);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    // ---------- objects ----------

    @AuraEnabled
    public static List<ObjectSettingService.ObjectData> getObjectSettings() {
        try {
            return ObjectSettingService.listSettings();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<ObjectSettingService.ObjectOption> getAvailableObjects() {
        try {
            return ObjectSettingService.availableObjects();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static Id saveObjectSetting(String settingJson) {
        try {
            return ObjectSettingService.saveSetting(
                (ObjectSettingService.ObjectData) JSON.deserialize(settingJson, ObjectSettingService.ObjectData.class)
            );
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static void removeObjectSetting(Id settingId) {
        try {
            ObjectSettingService.removeSetting(settingId);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    // ---------- existing files (backfill, ADR-0017) ----------

    @AuraEnabled
    public static BackfillService.Overview getBackfill() {
        try {
            return BackfillService.overview();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Estimate (moveFiles false) or move. maxFiles null means all. */
    @AuraEnabled
    public static Id startBackfill(String objectApiName, Boolean moveFiles, Integer maxFiles) {
        try {
            return BackfillService.start(objectApiName, moveFiles, maxFiles);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static void stopBackfill(Id runId) {
        try {
            BackfillService.requestStop(runId);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /** Settings tab path without the leading '/', which Salesforce adds to the return URL. Namespace-aware. */
    @TestVisible
    private static String settingsTabUrl() {
        return 'lightning/n/' + PackageNamespace.prefix() + SETTINGS_TAB;
    }

    private static AuraHandledException toAuraException(Exception e) {
        AuraHandledException auraException = new AuraHandledException(e.getMessage());
        auraException.setMessage(e.getMessage());
        return auraException;
    }
}
