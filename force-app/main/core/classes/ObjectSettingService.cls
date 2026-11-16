/**
 * Per-object configuration for the Cloud Connector app (ADR-0011): which objects move their files and to
 * which storage account. Any object that can have files (ContentDocumentLink.LinkedEntityId) is allowed.
 */
public with sharing class ObjectSettingService {
    /** Objects that can hold files but are not business records. */
    private static final Set<String> EXCLUDED = new Set<String>{
        'user',
        'group',
        'collaborationgroup',
        'contentworkspace',
        'contentdocument',
        'contentversion',
        'network',
        'site',
        'organization',
        'topic'
    };

    public class ObjectData {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String objectApiName;
        @AuraEnabled
        public String objectLabel;
        @AuraEnabled
        public Id accountId;
        @AuraEnabled
        public String accountName;
        @AuraEnabled
        public Boolean active;
    }

    public class ObjectOption implements Comparable {
        @AuraEnabled
        public String label;
        @AuraEnabled
        public String value;

        public ObjectOption(String label, String value) {
            this.label = label;
            this.value = value;
        }

        public Integer compareTo(Object other) {
            return label.compareTo(((ObjectOption) other).label);
        }
    }

    public static List<ObjectData> listSettings() {
        List<ObjectData> result = new List<ObjectData>();
        for (Cloud_Object_Setting__c setting : [
            SELECT Id, Name, Object_API_Name__c, Storage_Account__c, Storage_Account__r.Name, Active__c
            FROM Cloud_Object_Setting__c
            WITH USER_MODE
            ORDER BY Name
        ]) {
            ObjectData data = new ObjectData();
            data.id = setting.Id;
            data.objectApiName = setting.Object_API_Name__c;
            data.objectLabel = setting.Name;
            data.accountId = setting.Storage_Account__c;
            data.accountName = setting.Storage_Account__r?.Name;
            data.active = setting.Active__c;
            result.add(data);
        }
        return result;
    }

    /** Objects users can attach files to, sorted by label. */
    public static List<ObjectOption> availableObjects() {
        Set<String> ownObjects = new Set<String>{
            Cloud_File__c.SObjectType.getDescribe().getName().toLowerCase(),
            Cloud_Folder__c.SObjectType.getDescribe().getName().toLowerCase(),
            Cloud_Storage_Account__c.SObjectType.getDescribe().getName().toLowerCase(),
            Cloud_Object_Setting__c.SObjectType.getDescribe().getName().toLowerCase()
        };
        List<ObjectOption> options = new List<ObjectOption>();
        for (SObjectType type : ContentDocumentLink.LinkedEntityId.getDescribe().getReferenceTo()) {
            DescribeSObjectResult describe = type.getDescribe(SObjectDescribeOptions.DEFERRED);
            String name = describe.getName().toLowerCase();
            // Business records only: system, log and history objects are read-only or not in Recent Items.
            if (
                describe.isQueryable() &&
                describe.isAccessible() &&
                describe.isCreateable() &&
                describe.isUpdateable() &&
                describe.isDeletable() &&
                (describe.isMruEnabled() || describe.isCustom()) &&
                !describe.isDeprecatedAndHidden() &&
                !describe.isCustomSetting() &&
                !EXCLUDED.contains(name) &&
                !ownObjects.contains(name)
            ) {
                options.add(new ObjectOption(describe.getLabel().trim(), describe.getName()));
            }
        }
        options.sort();
        return options;
    }

    /**
     * Creates (input.id empty) or updates (input.id set) the setting for one object. Each object has at most
     * one setting (unique Object_API_Name__c), so it always goes to exactly one account. Adding an object that
     * is already set up is refused instead of silently moving it; edit the existing setting to change it.
     */
    public static Id saveSetting(ObjectData input) {
        ConnectorSettingsService.requireManage();
        ObjectOption target;
        for (ObjectOption option : availableObjects()) {
            if (input != null && option.value.equalsIgnoreCase(input.objectApiName)) {
                target = option;
            }
        }
        if (target == null) {
            throw new ObjectSettingException(System.Label.CFC_Error_Object);
        }
        if (
            input.accountId == null ||
            [SELECT COUNT() FROM Cloud_Storage_Account__c WHERE Id = :input.accountId WITH USER_MODE] == 0
        ) {
            throw new ObjectSettingException(System.Label.CFC_Error_Account_Required);
        }
        List<Cloud_Object_Setting__c> existing = [
            SELECT Id
            FROM Cloud_Object_Setting__c
            WHERE Object_API_Name__c = :target.value
            WITH SYSTEM_MODE
        ];
        Id existingId = existing.isEmpty() ? null : existing[0].Id;
        if (existingId != input.id) {
            throw new ObjectSettingException(
                LabelFormatter.format(System.Label.CFC_Error_Object_Configured, new List<Object>{ target.label })
            );
        }
        Cloud_Object_Setting__c setting = new Cloud_Object_Setting__c(
            Name = target.label.left(80),
            Object_API_Name__c = target.value,
            Storage_Account__c = input.accountId,
            Active__c = input.active != false
        );
        Database.upsert(setting, Cloud_Object_Setting__c.Object_API_Name__c, AccessLevel.USER_MODE);
        StorageRouting.reset();
        return setting.Id;
    }

    public static void removeSetting(Id settingId) {
        ConnectorSettingsService.requireManage();
        Database.delete(new Cloud_Object_Setting__c(Id = settingId), AccessLevel.USER_MODE);
        StorageRouting.reset();
    }

    public class ObjectSettingException extends Exception {
    }
}
