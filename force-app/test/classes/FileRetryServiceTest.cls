@IsTest
private class FileRetryServiceTest {
    private static void useSettings(Boolean active) {
        Cloud_Connector_Setting__mdt setting = TestDataFactory.googleDriveSettings();
        setting.Active__c = active;
        setting.Max_Attempts__c = 3;
        CloudConnectorSettings.setForTest(setting);
        FileRetryService.waitMinutes = -1; // rows created in the test count as untouched long enough
    }

    private static Cloud_File__c row(Id parentId, String status, Integer attempts) {
        return new Cloud_File__c(
            Parent_Record_Id__c = parentId,
            Lead__c = parentId,
            File_Name__c = status + attempts + '.pdf',
            Status__c = status,
            Attempts__c = attempts,
            Error_Message__c = 'Earlier error'
        );
    }

    @IsTest
    static void hourlyRunRetriesFailedUnderTheLimitAndStuckPending() {
        useSettings(true);
        Lead lead = TestDataFactory.createLead();
        insert new List<Cloud_File__c>{
            row(lead.Id, 'Failed', 1),
            row(lead.Id, 'Failed', 3), // used up its attempts
            row(lead.Id, 'Pending', 0),
            row(lead.Id, 'Moved', 1),
            row(lead.Id, 'Skipped', 1)
        };

        Test.startTest();
        Integer queued = FileRetryService.retryDue();
        Assert.areEqual(1, Limits.getQueueableJobs(), 'One chain for all due files');
        Test.stopTest();

        Assert.areEqual(2, queued, 'Failed under the limit + stuck Pending');
    }

    @IsTest
    static void hourlyRunDoesNothingWhileMovingIsOffOrNothingIsDue() {
        useSettings(false);
        Lead lead = TestDataFactory.createLead();
        insert row(lead.Id, 'Failed', 1);
        Assert.areEqual(0, FileRetryService.retryDue(), 'Move files automatically is off');

        useSettings(true);
        FileRetryService.waitMinutes = 15;
        Assert.areEqual(0, FileRetryService.retryDue(), 'Changed too recently');
        Assert.areEqual(0, Limits.getQueueableJobs());
    }

    @IsTest
    static void scheduledJobRunsTheRetry() {
        useSettings(true);
        Test.startTest();
        new FileRetryService().execute(null);
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Cloud_File__c], 'Nothing due, nothing created');
    }

    @IsTest
    static void adminsTurnTheHourlyJobOnAndOff() {
        User admin = TestDataFactory.createUser('cfcrtry1', 'Cloud_File_Connector_Admin');
        System.runAs(admin) {
            FileRetryService.setScheduled(true);
            Assert.isTrue(FileRetryService.isScheduled());
            FileRetryService.setScheduled(true); // again: still one job
            Assert.areEqual(1, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :FileRetryService.JOB_NAME]);
            FileRetryService.setScheduled(false);
            Assert.isFalse(FileRetryService.isScheduled());
        }
        System.runAs(TestDataFactory.createUser('cfcrtry2', null)) {
            try {
                FileRetryService.setScheduled(true);
                Assert.fail('Expected SettingsException');
            } catch (ConnectorSettingsService.SettingsException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }
    }

    @IsTest
    static void retryNowStartsAFailedFileAgain() {
        useSettings(true);
        Lead lead = TestDataFactory.createLead();
        Cloud_File__c failed = row(lead.Id, 'Failed', 3);
        Cloud_File__c moved = row(lead.Id, 'Moved', 1);
        insert new List<Cloud_File__c>{ failed, moved };

        Test.startTest();
        FileRetryService.retryNow(failed.Id);
        Assert.areEqual(1, Limits.getQueueableJobs());
        Cloud_File__c reset = [
            SELECT Status__c, Attempts__c, Error_Message__c
            FROM Cloud_File__c
            WHERE Id = :failed.Id
        ];
        Assert.areEqual('Pending', reset.Status__c);
        Assert.areEqual(0, reset.Attempts__c, 'Attempts start again');
        Assert.isNull(reset.Error_Message__c);
        try {
            FileRetryService.retryNow(moved.Id);
            Assert.fail('Expected RetryException: already moved');
        } catch (FileRetryService.RetryException e) {
            Assert.areEqual(System.Label.CFC_Error_Retry, e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void retryNowNeedsAccessToTheFile() {
        Lead lead = TestDataFactory.createLead();
        Cloud_File__c failed = row(lead.Id, 'Failed', 1);
        insert failed;

        System.runAs(TestDataFactory.createUser('cfcrtry3', null)) {
            try {
                FileRetryService.retryNow(failed.Id);
                Assert.fail('Expected RetryException: no access');
            } catch (FileRetryService.RetryException e) {
                Assert.areEqual(System.Label.CFC_Error_Retry, e.getMessage());
            }
        }
        Assert.areEqual('Failed', [SELECT Status__c FROM Cloud_File__c WHERE Id = :failed.Id].Status__c);
    }
}
