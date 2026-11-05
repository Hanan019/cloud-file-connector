/**
 * Reads the active Cloud_Connector_Setting__mdt record ("Default").
 * Tests swap the record with setForTest() because custom metadata can't be inserted.
 */
public with sharing class CloudConnectorSettings {
    public static final String DEFAULT_RECORD = 'Default';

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

    @TestVisible
    private static void setForTest(Cloud_Connector_Setting__mdt setting) {
        cached = setting;
    }
}
