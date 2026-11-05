/**
 * Shared test data. Custom metadata can't be inserted, so settings are built in memory.
 */
@IsTest
public class TestDataFactory {
    public static final String TEST_NAMED_CREDENTIAL = 'Test_Drive_NC';

    public static Cloud_Connector_Setting__mdt settings(String provider, String namedCredential) {
        return new Cloud_Connector_Setting__mdt(
            DeveloperName = 'Test',
            Active__c = true,
            Provider__c = provider,
            Named_Credential__c = namedCredential,
            Root_Folder_Id__c = null,
            Enabled_Objects__c = 'Lead,Contact',
            Delay_Minutes__c = 2,
            Max_File_Size_MB__c = 10,
            Max_Attempts__c = 3,
            Delete_After_Verify__c = true
        );
    }

    public static Cloud_Connector_Setting__mdt googleDriveSettings() {
        return settings('Google_Drive', TEST_NAMED_CREDENTIAL);
    }

    /** Drive v3 file JSON as returned with FILE_FIELDS. */
    public static String driveFileJson(String id, String name, Long size, String md5, String parentId) {
        return JSON.serialize(
            new Map<String, Object>{
                'id' => id,
                'name' => name,
                'mimeType' => 'text/plain',
                'size' => String.valueOf(size),
                'md5Checksum' => md5,
                'webViewLink' => 'https://drive.example/' + id,
                'parents' => new List<String>{ parentId }
            }
        );
    }

    public static String driveErrorJson(Integer code, String message) {
        return JSON.serialize(
            new Map<String, Object>{ 'error' => new Map<String, Object>{ 'code' => code, 'message' => message } }
        );
    }
}
