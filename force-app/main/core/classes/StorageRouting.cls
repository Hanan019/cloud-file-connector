/**
 * Which storage account receives each object's files (Cloud_Object_Setting__c, ADR-0011).
 *
 * INHERITED SHARING: called from the file trigger and the transfer job (system context) and must see
 * every active setting, whoever uploads the file.
 */
public inherited sharing class StorageRouting {
    private static Map<String, Cloud_Storage_Account__c> cache;

    /** Active objects (lower-case API name) → their storage account. Cached per transaction. */
    public static Map<String, Cloud_Storage_Account__c> accountsByObject() {
        if (cache == null) {
            cache = new Map<String, Cloud_Storage_Account__c>();
            for (Cloud_Object_Setting__c setting : [
                SELECT
                    Object_API_Name__c,
                    Storage_Account__r.Id,
                    Storage_Account__r.Name,
                    Storage_Account__r.Provider__c,
                    Storage_Account__r.Named_Credential__c,
                    Storage_Account__r.Root_Folder_Id__c
                FROM Cloud_Object_Setting__c
                WHERE Active__c = TRUE AND Storage_Account__c != NULL
                WITH SYSTEM_MODE
            ]) {
                cache.put(setting.Object_API_Name__c.toLowerCase(), setting.Storage_Account__r);
            }
        }
        return cache;
    }

    /** The account for an object, or null when the object isn't configured or not active. */
    public static Cloud_Storage_Account__c accountFor(String objectApiName) {
        return objectApiName == null ? null : accountsByObject().get(objectApiName.toLowerCase());
    }

    /** Tests and services that change settings in the same transaction call this. */
    public static void reset() {
        cache = null;
    }
}
