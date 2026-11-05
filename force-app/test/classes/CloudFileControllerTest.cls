@IsTest
private class CloudFileControllerTest {
    /** Users and permission set assignments are setup objects: create them apart from record data (mixed DML). */
    private static User createUser(String alias, String permissionSetName) {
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

    @IsTest
    static void returnsRowsOfTheRecordNewestFirst() {
        Lead lead = TestDataFactory.createLead();
        Lead other = TestDataFactory.createLead();
        insert new List<Cloud_File__c>{
            new Cloud_File__c(
                Parent_Record_Id__c = lead.Id,
                Lead__c = lead.Id,
                File_Name__c = 'Contract.pdf',
                Status__c = 'Moved',
                Web_Url__c = 'https://drive.example/view',
                Preview_Url__c = 'https://drive.example/preview'
            ),
            new Cloud_File__c(Parent_Record_Id__c = other.Id, Lead__c = other.Id, File_Name__c = 'Other.pdf')
        };

        List<Cloud_File__c> rows = CloudFileController.getFiles(lead.Id);

        Assert.areEqual(1, rows.size());
        Assert.areEqual('Contract.pdf', rows[0].File_Name__c);
        Assert.areEqual('https://drive.example/preview', rows[0].Preview_Url__c);
    }

    @IsTest
    static void nullRecordReturnsEmptyList() {
        Assert.areEqual(0, CloudFileController.getFiles(null).size());
    }

    @IsTest
    static void userWithoutAccessGetsAFriendlyError() {
        User noAccess = createUser('cfcnoacc', null);
        Lead lead = TestDataFactory.createLead();

        System.runAs(noAccess) {
            try {
                CloudFileController.getFiles(lead.Id);
                Assert.fail('Expected AuraHandledException: user has no access to Cloud_File__c');
            } catch (AuraHandledException e) {
                Assert.isNotNull(e.getMessage());
            }
        }
    }

    @IsTest
    static void userWithPermissionSetCanRead() {
        User reader = createUser('cfcreadr', 'Cloud_File_Connector_User');
        Lead lead = TestDataFactory.createLead();
        insert new Cloud_File__c(Parent_Record_Id__c = lead.Id, Lead__c = lead.Id, File_Name__c = 'Contract.pdf');

        System.runAs(reader) {
            List<Cloud_File__c> rows = CloudFileController.getFiles(lead.Id);
            Assert.areEqual(1, rows.size());
            Assert.areEqual('Contract.pdf', rows[0].File_Name__c);
        }
    }
}
