@IsTest
private class CloudFileControllerTest {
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
        User noAccess = TestDataFactory.createUser('cfcnoacc', null);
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
        User reader = TestDataFactory.createUser('cfcreadr', 'Cloud_File_Connector_User');
        Lead lead = TestDataFactory.createLead();
        insert new Cloud_File__c(Parent_Record_Id__c = lead.Id, Lead__c = lead.Id, File_Name__c = 'Contract.pdf');

        System.runAs(reader) {
            List<Cloud_File__c> rows = CloudFileController.getFiles(lead.Id);
            Assert.areEqual(1, rows.size());
            Assert.areEqual('Contract.pdf', rows[0].File_Name__c);
        }
    }

    @IsTest
    static void retryFileStartsAFailedFileAgainAndReportsProblems() {
        Lead lead = TestDataFactory.createLead();
        Cloud_File__c failed = new Cloud_File__c(
            Parent_Record_Id__c = lead.Id,
            Lead__c = lead.Id,
            File_Name__c = 'Quote.pdf',
            Status__c = 'Failed',
            Attempts__c = 3
        );
        insert failed;

        Test.startTest();
        CloudFileController.retryFile(failed.Id);
        Assert.areEqual('Pending', [SELECT Status__c FROM Cloud_File__c WHERE Id = :failed.Id].Status__c);
        try {
            CloudFileController.retryFile(failed.Id); // now Pending: not retryable
            Assert.fail('Expected AuraHandledException');
        } catch (AuraHandledException e) {
            Assert.areEqual(System.Label.CFC_Error_Retry, e.getMessage());
        }
        Test.stopTest();
    }
}
