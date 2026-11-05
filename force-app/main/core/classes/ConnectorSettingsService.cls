/**
 * Reads, validates and saves the global switches in Cloud_Connector_Setting__mdt "Default" for the
 * Cloud Connector app (ADR-0009). Storage accounts and per-object routing live in records (ADR-0011).
 * Every change needs the packaged custom permission Cloud_Connector_Manage_Settings.
 */
public with sharing class ConnectorSettingsService {
    public static final String MANAGE_PERMISSION = 'Cloud_Connector_Manage_Settings';

    public static final Integer MAX_DELAY_MINUTES = 10;
    /** Apex heap/callout limit for moving files (ADR-0003). */
    public static final Integer MAX_FILE_SIZE_MB = 10;
    public static final Integer MAX_ATTEMPTS = 10;

    @TestVisible
    private static ISettingsDeployer deployer = new MetadataSettingsDeployer();

    /** Global settings as the app shows and edits them. */
    public class SettingsData {
        @AuraEnabled
        public Boolean active;
        @AuraEnabled
        public Integer delayMinutes;
        @AuraEnabled
        public Integer maxFileSizeMb;
        @AuraEnabled
        public Integer maxAttempts;
        @AuraEnabled
        public Boolean deleteAfterVerify;
        @AuraEnabled
        public Boolean shareWithLink;
        @AuraEnabled
        public String authProvider;
        // Read-only context for the UI
        @AuraEnabled
        public Boolean canEdit;
        @AuraEnabled
        public Integer maxAccounts;
        @AuraEnabled
        public List<Option> providers;
    }

    public class Option {
        @AuraEnabled
        public String label;
        @AuraEnabled
        public String value;

        public Option(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    public static Boolean canManage() {
        return FeatureManagement.checkPermission(MANAGE_PERMISSION);
    }

    /** Throws when the running user lacks the manage permission. Used by every change in the app. */
    public static void requireManage() {
        if (!canManage()) {
            throw new SettingsException(System.Label.CFC_Error_No_Permission);
        }
    }

    public static SettingsData read() {
        Cloud_Connector_Setting__mdt setting = CloudConnectorSettings.get();
        SettingsData data = new SettingsData();
        data.active = setting.Active__c == true;
        data.delayMinutes = toInteger(setting.Delay_Minutes__c);
        data.maxFileSizeMb = toInteger(setting.Max_File_Size_MB__c);
        data.maxAttempts = toInteger(setting.Max_Attempts__c);
        data.deleteAfterVerify = setting.Delete_After_Verify__c == true;
        data.shareWithLink = setting.Share_With_Link__c == true;
        data.authProvider = setting.Auth_Provider__c;
        data.canEdit = canManage();
        data.maxAccounts = StorageAccountService.MAX_ACCOUNTS;
        data.providers = providerOptions();
        return data;
    }

    /** Validates and starts the save. Returns the deployment job id. */
    public static String save(SettingsData input) {
        requireManage();
        List<String> errors = validate(input);
        if (!errors.isEmpty()) {
            throw new SettingsException(String.join(errors, ' '));
        }
        Map<SObjectField, Object> values = new Map<SObjectField, Object>{
            Cloud_Connector_Setting__mdt.Active__c => input.active == true,
            Cloud_Connector_Setting__mdt.Delay_Minutes__c => input.delayMinutes,
            Cloud_Connector_Setting__mdt.Max_File_Size_MB__c => input.maxFileSizeMb,
            Cloud_Connector_Setting__mdt.Max_Attempts__c => input.maxAttempts,
            Cloud_Connector_Setting__mdt.Delete_After_Verify__c => input.deleteAfterVerify == true,
            Cloud_Connector_Setting__mdt.Share_With_Link__c => input.shareWithLink == true,
            Cloud_Connector_Setting__mdt.Auth_Provider__c => String.isBlank(input.authProvider)
                ? null
                : input.authProvider.trim()
        };
        return deployer.deploy(values);
    }

    @TestVisible
    private static List<String> validate(SettingsData input) {
        List<String> errors = new List<String>();
        if (input == null) {
            errors.add(System.Label.CFC_Error_Delay);
            return errors;
        }
        if (!inRange(input.delayMinutes, 0, MAX_DELAY_MINUTES)) {
            errors.add(System.Label.CFC_Error_Delay);
        }
        if (!inRange(input.maxFileSizeMb, 1, MAX_FILE_SIZE_MB)) {
            errors.add(System.Label.CFC_Error_Max_Size);
        }
        if (!inRange(input.maxAttempts, 1, MAX_ATTEMPTS)) {
            errors.add(System.Label.CFC_Error_Max_Attempts);
        }
        if (String.isNotBlank(input.authProvider) && input.authProvider.trim().containsWhitespace()) {
            errors.add(System.Label.CFC_Error_Auth_Provider);
        }
        return errors;
    }

    /** Provider values from the global value set that have an adapter in this version. */
    private static List<Option> providerOptions() {
        List<Option> options = new List<Option>();
        for (PicklistEntry entry : Cloud_Storage_Account__c.Provider__c.getDescribe().getPicklistValues()) {
            if (entry.isActive() && StorageProviderFactory.isSupported(entry.getValue())) {
                options.add(new Option(entry.getLabel(), entry.getValue()));
            }
        }
        return options;
    }

    private static Boolean inRange(Integer value, Integer low, Integer high) {
        return value != null && value >= low && value <= high;
    }

    private static Integer toInteger(Decimal value) {
        return value == null ? null : value.intValue();
    }

    public class SettingsException extends Exception {
    }
}
