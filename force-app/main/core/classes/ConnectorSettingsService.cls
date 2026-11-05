/**
 * Reads, validates and saves Cloud_Connector_Setting__mdt "Default" for the Cloud Connector app
 * (ADR-0009). Saving needs the packaged custom permission Cloud_Connector_Manage_Settings.
 */
public with sharing class ConnectorSettingsService {
    public static final String MANAGE_PERMISSION = 'Cloud_Connector_Manage_Settings';

    public static final Integer MAX_DELAY_MINUTES = 10;
    /** Apex heap/callout limit for moving files (ADR-0003). */
    public static final Integer MAX_FILE_SIZE_MB = 10;
    public static final Integer MAX_ATTEMPTS = 10;

    @TestVisible
    private static ISettingsDeployer deployer = new MetadataSettingsDeployer();

    /** Settings as the app shows and edits them. */
    public class SettingsData {
        @AuraEnabled
        public Boolean active;
        @AuraEnabled
        public List<String> enabledObjects = new List<String>();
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
        public String rootFolderId;
        @AuraEnabled
        public String namedCredential;
        @AuraEnabled
        public String provider;
        // Read-only context for the UI
        @AuraEnabled
        public Boolean canEdit;
        @AuraEnabled
        public List<String> supportedObjects;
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

    public static SettingsData read() {
        Cloud_Connector_Setting__mdt setting = CloudConnectorSettings.get();
        SettingsData data = new SettingsData();
        data.active = setting.Active__c == true;
        data.enabledObjects = canonicalObjects(CloudConnectorSettings.enabledObjects(setting));
        data.delayMinutes = toInteger(setting.Delay_Minutes__c);
        data.maxFileSizeMb = toInteger(setting.Max_File_Size_MB__c);
        data.maxAttempts = toInteger(setting.Max_Attempts__c);
        data.deleteAfterVerify = setting.Delete_After_Verify__c == true;
        data.shareWithLink = setting.Share_With_Link__c == true;
        data.rootFolderId = setting.Root_Folder_Id__c;
        data.namedCredential = setting.Named_Credential__c;
        data.provider = setting.Provider__c;
        data.canEdit = canManage();
        data.supportedObjects = CloudConnectorSettings.SUPPORTED_OBJECTS;
        data.providers = providerOptions();
        return data;
    }

    /** Validates and starts the save. Returns the deployment job id. */
    public static String save(SettingsData input) {
        if (!canManage()) {
            throw new SettingsException(System.Label.CFC_Error_No_Permission);
        }
        List<String> errors = validate(input);
        if (!errors.isEmpty()) {
            throw new SettingsException(String.join(errors, ' '));
        }
        Map<SObjectField, Object> values = new Map<SObjectField, Object>{
            Cloud_Connector_Setting__mdt.Active__c => input.active == true,
            Cloud_Connector_Setting__mdt.Enabled_Objects__c => String.join(input.enabledObjects, ','),
            Cloud_Connector_Setting__mdt.Delay_Minutes__c => input.delayMinutes,
            Cloud_Connector_Setting__mdt.Max_File_Size_MB__c => input.maxFileSizeMb,
            Cloud_Connector_Setting__mdt.Max_Attempts__c => input.maxAttempts,
            Cloud_Connector_Setting__mdt.Delete_After_Verify__c => input.deleteAfterVerify == true,
            Cloud_Connector_Setting__mdt.Share_With_Link__c => input.shareWithLink == true,
            Cloud_Connector_Setting__mdt.Root_Folder_Id__c => String.isBlank(input.rootFolderId)
                ? null
                : input.rootFolderId.trim(),
            Cloud_Connector_Setting__mdt.Named_Credential__c => input.namedCredential.trim(),
            Cloud_Connector_Setting__mdt.Provider__c => input.provider
        };
        return deployer.deploy(values);
    }

    @TestVisible
    private static List<String> validate(SettingsData input) {
        List<String> errors = new List<String>();
        if (input == null) {
            errors.add(System.Label.CFC_Error_Provider);
            return errors;
        }
        if (input.enabledObjects == null) {
            input.enabledObjects = new List<String>();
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
        Set<String> supported = new Set<String>(CloudConnectorSettings.SUPPORTED_OBJECTS);
        for (String objectName : input.enabledObjects) {
            if (!supported.contains(objectName)) {
                errors.add(
                    LabelFormatter.format(System.Label.CFC_Error_Unsupported_Object, new List<Object>{ objectName })
                );
            }
        }
        if (input.active == true && input.enabledObjects.isEmpty()) {
            errors.add(System.Label.CFC_Error_Objects);
        }
        if (!StorageProviderFactory.isSupported(input.provider)) {
            errors.add(System.Label.CFC_Error_Provider);
        }
        if (String.isNotBlank(input.rootFolderId) && input.rootFolderId.trim().containsWhitespace()) {
            errors.add(System.Label.CFC_Error_Root_Folder);
        }
        if (!CredentialService.exists(input.namedCredential == null ? null : input.namedCredential.trim())) {
            errors.add(
                LabelFormatter.format(
                    System.Label.CFC_Error_Named_Credential,
                    new List<Object>{ input.namedCredential }
                )
            );
        }
        return errors;
    }

    /** Provider values from the global value set that have an adapter in this version. */
    private static List<Option> providerOptions() {
        List<Option> options = new List<Option>();
        for (PicklistEntry entry : Cloud_File__c.Provider__c.getDescribe().getPicklistValues()) {
            if (entry.isActive() && StorageProviderFactory.isSupported(entry.getValue())) {
                options.add(new Option(entry.getLabel(), entry.getValue()));
            }
        }
        return options;
    }

    /** Maps the lower-case names from settings back to the supported API names. */
    private static List<String> canonicalObjects(Set<String> lowerCaseNames) {
        List<String> names = new List<String>();
        for (String name : CloudConnectorSettings.SUPPORTED_OBJECTS) {
            if (lowerCaseNames.contains(name.toLowerCase())) {
                names.add(name);
            }
        }
        return names;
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
