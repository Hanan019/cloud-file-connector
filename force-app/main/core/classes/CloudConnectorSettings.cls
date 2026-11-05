/**
 * Reads the active Cloud_Connector_Setting__mdt record ("Default").
 * Tests swap the record with setForTest() because custom metadata can't be inserted.
 */
public with sharing class CloudConnectorSettings {
    public static final String DEFAULT_RECORD = 'Default';

    /** Objects the package can move files for (each has a lookup on Cloud_File__c). */
    public static final List<String> SUPPORTED_OBJECTS = new List<String>{ 'Lead', 'Contact' };

    @TestVisible
    private static String recordName = DEFAULT_RECORD;

    private static Cloud_Connector_Setting__mdt cached;

    public static Cloud_Connector_Setting__mdt get() {
        if (cached == null) {
            cached = Cloud_Connector_Setting__mdt.getInstance(recordName);
        }
        if (cached == null) {
            throw new StorageProviderException('Cloud_Connector_Setting__mdt record "' + recordName + '" is missing.');
        }
        return cached;
    }

    /** Enabled_Objects__c as lower-case object API names ("Lead, Contact" → {lead, contact}). */
    public static Set<String> enabledObjects(Cloud_Connector_Setting__mdt setting) {
        Set<String> names = new Set<String>();
        String configured = setting.Enabled_Objects__c == null ? '' : setting.Enabled_Objects__c;
        for (String name : configured.split(',')) {
            if (String.isNotBlank(name)) {
                names.add(name.trim().toLowerCase());
            }
        }
        return names;
    }

    @TestVisible
    private static void setForTest(Cloud_Connector_Setting__mdt setting) {
        cached = setting;
    }
}
