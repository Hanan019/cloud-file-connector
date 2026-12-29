/** The backfill's scan, start, move, stop and clean-up jobs. */
@IsTest
private class BackfillJobsTest {
    private static Cloud_Storage_Account__c account;

    private static void useSettings() {
        account = TestDataFactory.configureGoogleDrive('ROOT1');
        // Files are inserted while moving is off, so the trigger leaves them alone: they "already existed".
    }

    private static void turnMovingOn() {
        Cloud_Connector_Setting__mdt setting = TestDataFactory.googleDriveSettings();
        setting.Active__c = true;
        CloudConnectorSettings.setForTest(setting);
    }

    private static ContentVersion file(Id parentId, String title) {
        return TestDataFactory.createFile(parentId, title, 'txt', Blob.valueOf(title));
    }

    private static Cloud_Backfill__c insertRun(String mode, Integer maxFiles) {
        Cloud_Backfill__c run = new Cloud_Backfill__c(
            Object_API_Name__c = 'Lead',
            Mode__c = mode,
            Status__c = 'Scanning',
            Max_Files__c = maxFiles,
            Active_Key__c = 'ACTIVE'
        );
        insert run;
        return run;
    }

    private static Cloud_File__c queuedRow(Id runId, ContentVersion version, Id parentId) {
        Cloud_File__c row = FileTransferService.buildRecords(
            new Map<Id, Id>{ version.ContentDocumentId => parentId }
        )[0];
        row.Status__c = 'Queued';
        row.Backfill_Id__c = runId;
        row.Backfill_Lane__c = 0;
        insert row;
        return row;
    }

    private static Cloud_Backfill__c reload(Id runId) {
        return [
            SELECT
                Status__c,
                Active_Key__c,
                Stop_Requested__c,
                Lanes_Running__c,
                Job_Ids__c,
                Records_Scanned__c,
                Files_Eligible__c,
                Bytes_Eligible__c,
                Files_Moved__c,
                Bytes_Moved__c,
                Files_Failed__c,
                Files_Changed__c,
                Left_Linked__c,
                Left_Versions__c,
                Left_Too_Large__c,
                Message__c
            FROM Cloud_Backfill__c
            WHERE Id = :runId
        ];
    }

    private static List<Cloud_File__c> rows() {
        return [
            SELECT
                Status__c,
                Attempts__c,
                Error_Message__c,
                Backfill_Id__c,
                Backfill_Lane__c,
                Parent_Record_Id__c,
                Source_Created_Date__c,
                Source_Content_Document_Id__c
            FROM Cloud_File__c
        ];
    }

    // ---------- scan ----------

    @IsTest
    static void estimateCountsAndChangesNothing() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        Contact contact = TestDataFactory.createContact();
        ContentVersion plain = file(lead.Id, 'plain');
        ContentVersion versioned = file(lead.Id, 'versioned');
        insert new ContentVersion(
            ContentDocumentId = versioned.ContentDocumentId,
            Title = 'v2',
            PathOnClient = 'v2.txt',
            VersionData = Blob.valueOf('v2')
        );
        insert new ContentDocumentLink(
            ContentDocumentId = file(lead.Id, 'shared').ContentDocumentId,
            LinkedEntityId = contact.Id,
            ShareType = 'V'
        );
        file(contact.Id, 'other object');
        Cloud_Backfill__c run = insertRun('Estimate', null);

        Test.startTest();
        Database.executeBatch(new BackfillScanBatch(run), 100);
        Test.stopTest();

        Cloud_Backfill__c result = reload(run.Id);
        Assert.areEqual('Completed', result.Status__c, 'Message: ' + result.Message__c);
        Assert.isNull(result.Active_Key__c);
        Assert.areEqual(1, result.Records_Scanned__c);
        Assert.areEqual(1, result.Files_Eligible__c);
        Assert.areEqual(plain.ContentSize, result.Bytes_Eligible__c);
        Assert.areEqual(1, result.Left_Versions__c);
        Assert.areEqual(1, result.Left_Linked__c);
        Assert.areEqual(0, result.Left_Too_Large__c);
        Assert.areEqual(0, rows().size(), 'An estimate creates no rows');
    }

    @IsTest
    static void moveQueuesARecordsFilesInOneLane() {
        useSettings();
        Lead first = TestDataFactory.createLead();
        Lead second = TestDataFactory.createLead();
        file(first.Id, 'a');
        file(first.Id, 'b');
        file(second.Id, 'c');
        Cloud_Backfill__c run = insertRun('Move', null);

        new BackfillScanBatch(run).execute(null, new List<SObject>{ first, second });

        Map<String, Set<Decimal>> lanesByParent = new Map<String, Set<Decimal>>();
        for (Cloud_File__c row : rows()) {
            Assert.areEqual('Queued', row.Status__c);
            Assert.areEqual(run.Id, row.Backfill_Id__c);
            Assert.areEqual(0, row.Attempts__c);
            Assert.isNotNull(row.Source_Created_Date__c, 'Original upload date is kept');
            if (!lanesByParent.containsKey(row.Parent_Record_Id__c)) {
                lanesByParent.put(row.Parent_Record_Id__c, new Set<Decimal>());
            }
            lanesByParent.get(row.Parent_Record_Id__c).add(row.Backfill_Lane__c);
        }
        Assert.areEqual(3, rows().size());
        Assert.areEqual(1, lanesByParent.get(first.Id).size(), 'One lane per record, so its folder is created once');
        Assert.areNotEqual(lanesByParent.get(first.Id), lanesByParent.get(second.Id), 'Records are spread');
    }

    @IsTest
    static void moveStopsAtTheMaximum() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        file(lead.Id, 'a');
        file(lead.Id, 'b');
        Cloud_Backfill__c run = insertRun('Move', 1);
        BackfillScanBatch scan = new BackfillScanBatch(run);

        scan.execute(null, new List<SObject>{ lead });
        scan.execute(null, new List<SObject>{ lead }); // full: does nothing

        Assert.areEqual(1, rows().size());
        Assert.areEqual(1, reload(run.Id).Files_Eligible__c);
    }

    @IsTest
    static void trackedFilesAreLeftAloneAndSkippedRowsReused() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        Map<Id, Id> parents = new Map<Id, Id>();
        for (String title : new List<String>{ 'Moved', 'Failed', 'Skipped' }) {
            parents.put(file(lead.Id, title).ContentDocumentId, lead.Id);
        }
        List<Cloud_File__c> existing = FileTransferService.createPendingRecords(parents);
        for (Cloud_File__c row : existing) {
            row.Status__c = row.File_Name__c.removeEnd('.txt');
            row.Attempts__c = 2;
            row.Error_Message__c = 'Earlier';
        }
        update existing;
        Cloud_Backfill__c run = insertRun('Move', null);

        new BackfillScanBatch(run).execute(null, new List<SObject>{ lead });

        List<Cloud_File__c> queued = [
            SELECT File_Name__c, Attempts__c, Error_Message__c
            FROM Cloud_File__c
            WHERE Status__c = 'Queued'
        ];
        Assert.areEqual(3, rows().size(), 'No second row for a file');
        Assert.areEqual(1, queued.size());
        Assert.areEqual('Skipped.txt', queued[0].File_Name__c);
        Assert.areEqual(0, queued[0].Attempts__c);
        Assert.isNull(queued[0].Error_Message__c);
    }

    @IsTest
    static void scanFinishStartsTheMoveUnlessStopped() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        file(lead.Id, 'a');
        Cloud_Backfill__c run = insertRun('Move', null);
        BackfillScanBatch scan = new BackfillScanBatch(run);
        scan.execute(null, new List<SObject>{ lead });
        run.Stop_Requested__c = true;
        update run;
        Integer before = Limits.getQueueableJobs(); // other apps in the org may queue jobs for new files

        scan.finish(null);
        scan.execute(null, new List<SObject>{ lead });
        Assert.areEqual(before, Limits.getQueueableJobs(), 'Stopped');

        run.Stop_Requested__c = false;
        update run;
        Test.setMock(HttpCalloutMock.class, new GoogleDriveCalloutMock().add(401, '{}').add(401, '{}'));
        Test.startTest();
        scan.finish(null);
        Assert.areEqual(1, Limits.getQueueableJobs());
        Test.stopTest();
    }

    // ---------- start ----------

    @IsTest
    static void startCreatesTheObjectFolderOnceThenThreeLanes() {
        useSettings();
        Cloud_Backfill__c run = insertRun('Move', null);
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock()
            .add(200, '{"user":{"emailAddress":"a@example.com"}}')
            .add(200, '{"files":[]}')
            .add(200, '{"id":"OBJFOLDER","name":"Lead"}');
        Test.setMock(HttpCalloutMock.class, m);

        Test.startTest();
        new BackfillStartQueueable(run.Id, 'Lead').execute(null);

        Cloud_Backfill__c result = reload(run.Id);
        Assert.areEqual('Moving', result.Status__c, 'Message: ' + result.Message__c);
        Assert.areEqual(3, result.Lanes_Running__c);
        Assert.areEqual(3, result.Job_Ids__c.split(',').size());
        Assert.areEqual('OBJFOLDER', [SELECT External_Folder_Id__c FROM Cloud_Folder__c].External_Folder_Id__c);
        Test.stopTest();
    }

    @IsTest
    static void startFailsTheRunWhenTheAccountIsSignedOut() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = file(lead.Id, 'a');
        Cloud_Backfill__c run = insertRun('Move', null);
        queuedRow(run.Id, version, lead.Id);
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock().add(401, TestDataFactory.driveErrorJson(401, 'Invalid Credentials'))
        );

        Test.startTest();
        new BackfillStartQueueable(run.Id, 'Lead').execute(null);
        Test.stopTest();

        Cloud_Backfill__c result = reload(run.Id);
        Assert.areEqual('Failed', result.Status__c);
        Assert.isTrue(result.Message__c.contains('No files were moved'), result.Message__c);
        Assert.areEqual(0, rows().size(), 'Waiting rows are removed');
        Assert.areEqual(1, [SELECT COUNT() FROM ContentDocument WHERE Id = :version.ContentDocumentId]);
    }

    @IsTest
    static void startDoesNothingWhenStopped() {
        useSettings();
        Cloud_Backfill__c run = insertRun('Move', null);
        run.Stop_Requested__c = true;
        update run;
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock();
        Test.setMock(HttpCalloutMock.class, m);
        new BackfillStartQueueable(run.Id, 'Lead').execute(null);
        Assert.areEqual(0, m.requests.size());
        Assert.areEqual('Scanning', reload(run.Id).Status__c);
    }

    // ---------- move ----------

    @IsTest
    static void laneMovesAFileAndCounts() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = file(lead.Id, 'a');
        Cloud_Backfill__c run = insertRun('Move', null);
        run.Lanes_Running__c = 1;
        update run;
        queuedRow(run.Id, version, lead.Id);
        TestDataFactory.cacheFolders(account.Id, 'Lead', lead.Id);
        turnMovingOn();
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock()
                .add(200, '{"id":"FILE1"}')
                .add(200, TestDataFactory.driveFileJson('FILE1', 'a.txt', version.ContentSize, version.Checksum, 'REC'))
        );

        Test.startTest();
        Database.executeBatch(new BackfillMoveBatch(run.Id, 0), 1);
        Test.stopTest();

        Cloud_Backfill__c result = reload(run.Id);
        Assert.areEqual('Moved', rows()[0].Status__c, 'Error: ' + rows()[0].Error_Message__c);
        Assert.areEqual(1, result.Files_Moved__c);
        Assert.areEqual(version.ContentSize, result.Bytes_Moved__c);
        Assert.areEqual(0, result.Lanes_Running__c);
        Assert.areEqual(0, [SELECT COUNT() FROM ContentDocument WHERE Id = :version.ContentDocumentId]);
    }

    @IsTest
    static void tenFailuresInARowStopTheRun() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = file(lead.Id, 'a');
        Cloud_Backfill__c run = insertRun('Move', null);
        Cloud_File__c row = queuedRow(run.Id, version, lead.Id);
        TestDataFactory.cacheFolders(account.Id, 'Lead', lead.Id);
        turnMovingOn();
        Test.setMock(
            HttpCalloutMock.class,
            new GoogleDriveCalloutMock().add(401, TestDataFactory.driveErrorJson(401, 'Invalid Credentials'))
        );
        BackfillMoveBatch lane = new BackfillMoveBatch(run.Id, 0);
        lane.failuresInARow = BackfillMoveBatch.MAX_FAILURES_IN_A_ROW - 1;

        Test.startTest();
        lane.execute(null, new List<Cloud_File__c>{ row });
        Cloud_Backfill__c result = reload(run.Id);
        Assert.areEqual('Stopping', result.Status__c);
        Assert.isTrue(result.Message__c.contains('10 failures in a row'), result.Message__c);
        Assert.areEqual(1, result.Files_Failed__c);
        Assert.areEqual('Failed', rows()[0].Status__c, 'The normal retry takes it from here');

        lane.execute(null, new List<Cloud_File__c>{ row }); // stopping: no callout, the mock would complain
        Test.stopTest();
        Assert.areEqual(1, [SELECT COUNT() FROM ContentDocument WHERE Id = :version.ContentDocumentId]);
    }

    @IsTest
    static void fileThatChangedSinceTheScanIsNotMoved() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = file(lead.Id, 'a');
        Cloud_Backfill__c run = insertRun('Move', null);
        Cloud_File__c row = queuedRow(run.Id, version, lead.Id);
        insert new ContentVersion(
            ContentDocumentId = version.ContentDocumentId,
            Title = 'v2',
            PathOnClient = 'v2.txt',
            VersionData = Blob.valueOf('v2')
        );
        turnMovingOn();
        BackfillMoveBatch lane = new BackfillMoveBatch(run.Id, 0);

        lane.execute(null, new List<Cloud_File__c>{ row });

        Assert.areEqual('Skipped', rows()[0].Status__c);
        Assert.areEqual(1, reload(run.Id).Files_Changed__c);
        delete row;
        lane.execute(null, new List<Cloud_File__c>{ row }); // deleted meanwhile
        Assert.areEqual(1, reload(run.Id).Files_Changed__c);
    }

    @IsTest
    static void turningMovingOffStopsTheRun() {
        useSettings(); // moving is off
        Lead lead = TestDataFactory.createLead();
        Cloud_Backfill__c run = insertRun('Move', null);
        Cloud_File__c row = queuedRow(run.Id, file(lead.Id, 'a'), lead.Id);
        Test.startTest();
        new BackfillMoveBatch(run.Id, 0).execute(null, new List<Cloud_File__c>{ row });
        Assert.areEqual('Stopping', reload(run.Id).Status__c);
        Assert.areEqual('Queued', rows()[0].Status__c);
        Test.stopTest();
    }

    // ---------- stop and clean-up ----------

    @IsTest
    static void stopRemovesWaitingRowsAndKeepsFiles() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        ContentVersion version = file(lead.Id, 'a');
        Cloud_Backfill__c run = insertRun('Move', null);
        run.Stop_Requested__c = true;
        run.Job_Ids__c = '707000000000001AAA';
        update run;
        queuedRow(run.Id, version, lead.Id);

        Test.startTest();
        new BackfillStopQueueable(run.Id).execute(null);
        Test.stopTest();

        Cloud_Backfill__c result = reload(run.Id);
        Assert.areEqual('Stopped', result.Status__c);
        Assert.isNull(result.Active_Key__c);
        Assert.isNull(result.Message__c);
        Assert.areEqual(0, rows().size());
        Assert.areEqual(1, [SELECT COUNT() FROM ContentDocument WHERE Id = :version.ContentDocumentId]);

        new BackfillStopQueueable(run.Id).execute(null); // already closed: nothing to do
        Assert.areEqual('Stopped', reload(run.Id).Status__c);
    }

    @IsTest
    static void stopAbortsJobsThatAreStillWaiting() {
        useSettings();
        Cloud_Backfill__c run = insertRun('Move', null);
        run.Stop_Requested__c = true;
        Test.startTest();
        run.Job_Ids__c = Database.executeBatch(new BackfillMoveBatch(run.Id, 0), 1);
        update run;

        new BackfillStopQueueable(run.Id).execute(null);

        Assert.areEqual('Aborted', [SELECT Status FROM AsyncApexJob WHERE Id = :run.Job_Ids__c].Status);
        Test.stopTest();
        Assert.areEqual('Stopped', reload(run.Id).Status__c);
    }

    @IsTest
    static void completedRunReportsRowsThatWereNeverProcessed() {
        useSettings();
        Lead lead = TestDataFactory.createLead();
        Cloud_Backfill__c run = insertRun('Move', null);
        queuedRow(run.Id, file(lead.Id, 'a'), lead.Id);

        Test.startTest();
        BackfillService.cleanUp(run.Id, 'Completed');
        Test.stopTest();

        Assert.areEqual('Completed', reload(run.Id).Status__c);
        Assert.isTrue(reload(run.Id).Message__c.startsWith('1 file(s) could not be processed'));
    }
}
