@IsTest
private class BackfillServiceTest {
    private static void useSettings(Boolean active) {
        TestDataFactory.configureGoogleDrive('ROOT1');
        Cloud_Connector_Setting__mdt setting = TestDataFactory.googleDriveSettings();
        setting.Active__c = active;
        CloudConnectorSettings.setForTest(setting);
    }

    private static User admin(String alias) {
        return TestDataFactory.createUser(alias, 'Cloud_File_Connector_Admin');
    }

    private static Cloud_Backfill__c reload(Id runId) {
        return [
            SELECT
                Mode__c,
                Status__c,
                Active_Key__c,
                Stop_Requested__c,
                Max_Files__c,
                Object_API_Name__c,
                Job_Ids__c,
                Lanes_Running__c,
                Files_Moved__c,
                Bytes_Moved__c,
                Files_Failed__c,
                Files_Changed__c,
                Message__c,
                Ended_On__c
            FROM Cloud_Backfill__c
            WHERE Id = :runId
        ];
    }

    private static Cloud_Backfill__c insertRun(String status) {
        Cloud_Backfill__c run = new Cloud_Backfill__c(
            Object_API_Name__c = 'Lead',
            Mode__c = 'Move',
            Status__c = status,
            Active_Key__c = 'ACTIVE'
        );
        insert run;
        return run;
    }

    private static String startError(String objectName, Boolean moveFiles, Integer maxFiles) {
        try {
            BackfillService.start(objectName, moveFiles, maxFiles);
            return null;
        } catch (Exception e) {
            return e.getMessage();
        }
    }

    @IsTest
    static void adminStartsOneRunAtATime() {
        User admin = admin('cfcbf1');
        System.runAs(admin) {
            useSettings(true);
            Test.startTest();
            Id runId = BackfillService.start('lead', true, 50);
            Assert.areEqual(System.Label.CFC_Error_Backfill_Running, startError('Contact', false, null));

            Cloud_Backfill__c run = reload(runId);
            Assert.areEqual('Lead', run.Object_API_Name__c, 'Name as in describe');
            Assert.areEqual('Move', run.Mode__c);
            Assert.areEqual('Scanning', run.Status__c);
            Assert.areEqual(50, run.Max_Files__c);
            Assert.isNotNull(run.Job_Ids__c);
            Test.stopTest();
            Assert.areEqual('Completed', reload(runId).Status__c, 'Nothing to move');
            Assert.isNull(startError('Contact', false, null), 'The next run can start');
        }
    }

    @IsTest
    static void startChecksItsInput() {
        User admin = admin('cfcbf2');
        System.runAs(admin) {
            useSettings(false);
            Assert.areEqual(System.Label.CFC_Error_Backfill_Object, startError(null, false, null));
            Assert.areEqual(System.Label.CFC_Error_Backfill_Object, startError('NoSuchObject', false, null));
            Assert.areEqual(System.Label.CFC_Error_Backfill_Object, startError('Case', false, null), 'Not set up');
            Assert.areEqual(System.Label.CFC_Error_Backfill_Inactive, startError('Lead', true, null));
            useMovingOn();
            Assert.areEqual(System.Label.CFC_Error_Backfill_Max, startError('Lead', true, 0));
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Cloud_Backfill__c]);
    }

    private static void useMovingOn() {
        Cloud_Connector_Setting__mdt setting = TestDataFactory.googleDriveSettings();
        setting.Active__c = true;
        CloudConnectorSettings.setForTest(setting);
    }

    @IsTest
    static void startAndStopNeedTheManagePermission() {
        Cloud_Backfill__c run = insertRun('Moving');
        User user = TestDataFactory.createUser('cfcbf3', 'Cloud_File_Connector_User');
        System.runAs(user) {
            Assert.areEqual(System.Label.CFC_Error_No_Permission, startError('Lead', false, null));
            try {
                BackfillService.requestStop(run.Id);
                Assert.fail('Expected an exception');
            } catch (ConnectorSettingsService.SettingsException e) {
                Assert.areEqual(System.Label.CFC_Error_No_Permission, e.getMessage());
            }
        }
        Assert.isFalse(reload(run.Id).Stop_Requested__c);
    }

    @IsTest
    static void adminStopsAnActiveRunOnly() {
        Cloud_Backfill__c run = insertRun('Moving');
        User admin = admin('cfcbf4');
        System.runAs(admin) {
            Test.startTest();
            BackfillService.requestStop(run.Id);
            Assert.areEqual(1, Limits.getQueueableJobs(), 'Clean-up is planned');
            Assert.areEqual('Stopping', reload(run.Id).Status__c);
            Assert.isTrue(BackfillService.isStopping(run.Id));

            BackfillService.close(run.Id, 'Stopped', null);
            try {
                BackfillService.requestStop(run.Id);
                Assert.fail('Expected an exception');
            } catch (BackfillService.BackfillException e) {
                Assert.areEqual(System.Label.CFC_Error_Backfill_Stop, e.getMessage());
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void progressAddsUp() {
        Cloud_Backfill__c run = insertRun('Moving');
        BackfillService.Progress progress = new BackfillService.Progress();
        progress.moved = 2;
        progress.movedBytes = 300;
        progress.failed = 1;
        progress.changed = 1;

        Assert.isTrue(BackfillService.addProgress(run.Id, progress));
        Assert.isTrue(BackfillService.addProgress(run.Id, progress));

        Cloud_Backfill__c result = reload(run.Id);
        Assert.areEqual(4, result.Files_Moved__c);
        Assert.areEqual(600, result.Bytes_Moved__c);
        Assert.areEqual(2, result.Files_Failed__c);
        Assert.areEqual(2, result.Files_Changed__c);
    }

    /** A counting problem must never roll back a file that already moved. */
    @IsTest
    static void progressAndAutoStopNeverThrow() {
        Cloud_Backfill__c run = insertRun('Moving');
        Assert.isFalse(BackfillService.addProgress(run.Id, null), 'Caller keeps the counts');
        BackfillService.autoStop(run.Id, 'x'.repeat(40000)); // too long to save
        Assert.isFalse(reload(run.Id).Stop_Requested__c, 'Not stopped, next file tries again');
    }

    @IsTest
    static void lastLaneClosesTheRun() {
        Cloud_Backfill__c run = insertRun('Moving');
        run.Lanes_Running__c = 2;
        update run;

        Test.startTest();
        BackfillService.laneFinished(run.Id);
        Assert.areEqual(1, reload(run.Id).Lanes_Running__c);
        Assert.areEqual(0, Limits.getAsyncCalls() + batchJobs(), 'Another lane is still busy');
        BackfillService.laneFinished(run.Id);
        Test.stopTest();

        Cloud_Backfill__c result = reload(run.Id);
        Assert.areEqual('Completed', result.Status__c);
        Assert.isNull(result.Active_Key__c);
        Assert.isNotNull(result.Ended_On__c);
    }

    private static Integer batchJobs() {
        return [
            SELECT COUNT()
            FROM AsyncApexJob
            WHERE JobType = 'BatchApex' AND ApexClass.Name = 'BackfillCleanupBatch'
        ];
    }

    @IsTest
    static void stoppedOrDeletedRunsAreLeftAlone() {
        Cloud_Backfill__c run = insertRun('Stopping');
        run.Stop_Requested__c = true;
        run.Lanes_Running__c = 1;
        update run;
        BackfillService.laneFinished(run.Id);
        BackfillService.startLanes(run.Id);
        Assert.areEqual('Stopping', reload(run.Id).Status__c);
        Assert.areEqual(1, reload(run.Id).Lanes_Running__c);

        delete run;
        Assert.isTrue(BackfillService.isStopping(run.Id), 'Jobs of a deleted run must not go on');
        BackfillService.close(run.Id, 'Completed', null);
        Assert.areEqual(0, batchJobs());
    }
}
