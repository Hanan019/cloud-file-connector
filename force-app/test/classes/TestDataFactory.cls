/**
 * Shared test data. Custom metadata can't be inserted, so settings are built in memory.
 */
@IsTest
public class TestDataFactory {
    public static final String TEST_NAMED_CREDENTIAL = 'Test_Drive_NC';

    /** Active__c and Share_With_Link__c are false so tests opt in to the trigger and the sharing call. */
    public static Cloud_Connector_Setting__mdt settings(String provider, String namedCredential) {
        return new Cloud_Connector_Setting__mdt(
            DeveloperName = 'Test',
            Active__c = false,
            Provider__c = provider,
            Named_Credential__c = namedCredential,
            Root_Folder_Id__c = null,
            Enabled_Objects__c = 'Lead,Contact',
            Delay_Minutes__c = 0,
            Share_With_Link__c = false,
            Max_File_Size_MB__c = 10,
            Max_Attempts__c = 3,
            Delete_After_Verify__c = true
        );
    }

    public static Cloud_Connector_Setting__mdt googleDriveSettings() {
        return settings('Google_Drive', TEST_NAMED_CREDENTIAL);
    }

    /**
     * Standard User, optionally with one permission set. Users and permission set assignments are setup
     * objects, so they are created in their own runAs block (avoids mixed DML with record data).
     */
    public static User createUser(String alias, String permissionSetName) {
        User user = new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]
            .Id,
            LastName = alias,
            Email = alias + '@example.com',
            Username = alias + '.' + System.currentTimeMillis() + '@example.com',
            Alias = alias.left(8),
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert user;
            if (permissionSetName != null) {
                insert new PermissionSetAssignment(
                    AssigneeId = user.Id,
                    PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = :permissionSetName]
                    .Id
                );
            }
        }
        return user;
    }

    public static Lead createLead() {
        Lead record = new Lead(FirstName = 'Ada', LastName = 'Lovelace', Company = 'Analytical Engines');
        insert fillRequiredFields(record);
        return record;
    }

    public static Contact createContact() {
        Contact record = new Contact(FirstName = 'Alan', LastName = 'Turing');
        insert fillRequiredFields(record);
        return record;
    }

    /**
     * Subscriber orgs can make custom fields on standard objects required. Fill any required,
     * still-empty field with a valid dummy value so our tests don't break on install.
     */
    public static SObject fillRequiredFields(SObject record) {
        Map<String, Object> populated = record.getPopulatedFieldsAsMap();
        for (SObjectField field : record.getSObjectType().getDescribe().fields.getMap().values()) {
            DescribeFieldResult d = field.getDescribe();
            if (!d.isCreateable() || d.isNillable() || d.isDefaultedOnCreate() || populated.containsKey(d.getName())) {
                continue;
            }
            Object value = dummyValue(d);
            if (value != null) {
                record.put(field, value);
            }
        }
        return record;
    }

    private static Object dummyValue(DescribeFieldResult d) {
        switch on d.getType() {
            when PICKLIST, MULTIPICKLIST {
                for (PicklistEntry entry : d.getPicklistValues()) {
                    if (entry.isActive()) {
                        return entry.getValue();
                    }
                }
                return null;
            }
            when STRING, TEXTAREA, PHONE {
                return 'Test'.left(d.getLength());
            }
            when EMAIL {
                return 'test@example.com';
            }
            when URL {
                return 'https://example.com';
            }
            when DOUBLE, CURRENCY, PERCENT {
                return 1;
            }
            when INTEGER {
                return 1;
            }
            when DATE {
                return Date.today();
            }
            when DATETIME {
                return Datetime.now();
            }
            when else {
                return null; // lookups etc. can't be invented
            }
        }
    }

    /** Inserts a file attached to the parent record. Returns the version with ContentDocumentId, size and checksum. */
    public static ContentVersion createFile(Id parentId, String title, String extension, Blob body) {
        ContentVersion version = new ContentVersion(
            Title = title,
            PathOnClient = title + '.' + extension,
            VersionData = body,
            FirstPublishLocationId = parentId
        );
        insert version;
        return [
            SELECT Id, ContentDocumentId, ContentSize, Checksum, FileExtension, Title
            FROM ContentVersion
            WHERE Id = :version.Id
        ];
    }

    public static String md5(Blob body) {
        return EncodingUtil.convertToHex(Crypto.generateDigest('MD5', body));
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
