/**
 * Moves files that were in Salesforce before their object was set up (ADR-0017). One Cloud_Backfill__c per run:
 *
 *   start ─► BackfillScanBatch ─► BackfillStartQueueable ─► BackfillMoveBatch × LANES ─► BackfillCleanupBatch
 *            (Estimate ends here)  (checks sign-in, folder)   (one file per transaction)    (closes the run)
 *   stop  ─► flag ─► BackfillStopQueueable, after files in progress have finished ─► BackfillCleanupBatch
 *
 * WITHOUT SHARING on purpose: the jobs must see every user's files, and admins only read Cloud_Backfill__c.
 * start and requestStop check the manage permission first.
 */
public without sharing class BackfillService {
    public static final String MODE_ESTIMATE = 'Estimate';
    public static final String MODE_MOVE = 'Move';

    public static final String STATUS_SCANNING = 'Scanning';
    public static final String STATUS_MOVING = 'Moving';
    public static final String STATUS_STOPPING = 'Stopping';
    public static final String STATUS_COMPLETED = 'Completed';
    public static final String STATUS_STOPPED = 'Stopped';
    public static final String STATUS_FAILED = 'Failed';

    /** Move jobs side by side. Salesforce runs at most 5 batch jobs at once, shared with the org's other apps. */
    public static final Integer LANES = 3;
    /** Longer than any single transfer can take, so no file is in progress when the run is cleaned up. */
    public static final Integer STOP_DELAY_MINUTES = 3;

    private static final Integer SCAN_SCOPE = 100;
    /** Cloud_Backfill__c.Active_Key__c is unique: a second active run can't be inserted. */
    private static final String ACTIVE_KEY = 'ACTIVE';
    private static final Integer LOCK_TRIES = 5;

    /** What one move job counted since it last saved its progress. */
    public class Progress {
        public Integer moved = 0;
        public Long movedBytes = 0;
        public Integer failed = 0;
        public Integer changed = 0;
    }

    /** The newest run and what a move would do under the current settings, for the Settings tab. */
    public class Overview {
        @AuraEnabled
        public RunData run;
        @AuraEnabled
        public Boolean movingOn;
        @AuraEnabled
        public Boolean deletesFiles;
        @AuraEnabled
        public Boolean sharesLinks;
    }

    public class RunData {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String objectApiName;
        @AuraEnabled
        public String objectLabel;
        @AuraEnabled
        public String mode;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Boolean active;
        @AuraEnabled
        public Decimal recordsScanned;
        @AuraEnabled
        public Decimal filesEligible;
        @AuraEnabled
        public Decimal bytesEligible;
        @AuraEnabled
        public Decimal filesMoved;
        @AuraEnabled
        public Decimal bytesMoved;
        @AuraEnabled
        public Decimal filesFailed;
        @AuraEnabled
        public Decimal filesChanged;
        @AuraEnabled
        public Decimal leftLinked;
        @AuraEnabled
        public Decimal leftVersions;
        @AuraEnabled
        public Decimal leftPublicLink;
        @AuraEnabled
        public Decimal leftTooLarge;
        @AuraEnabled
        public String message;
    }

    /** Needs read access to Cloud_Backfill__c (Cloud File Connector Admin). */
    public static Overview overview() {
        Cloud_Connector_Setting__mdt setting = CloudConnectorSettings.get();
        Overview result = new Overview();
        result.movingOn = setting.Active__c == true;
        result.deletesFiles = setting.Delete_After_Verify__c == true;
        result.sharesLinks = setting.Share_With_Link__c == true;
        for (Cloud_Backfill__c run : [
            SELECT
                Id,
                Object_API_Name__c,
                Mode__c,
                Status__c,
                Active_Key__c,
                Records_Scanned__c,
                Files_Eligible__c,
                Bytes_Eligible__c,
                Files_Moved__c,
                Bytes_Moved__c,
                Files_Failed__c,
                Files_Changed__c,
                Left_Linked__c,
                Left_Versions__c,
                Left_Public_Link__c,
                Left_Too_Large__c,
                Message__c
            FROM Cloud_Backfill__c
            WITH USER_MODE
            ORDER BY CreatedDate DESC, Name DESC
            LIMIT 1
        ]) {
            result.run = toData(run);
        }
        return result;
    }

    private static RunData toData(Cloud_Backfill__c run) {
        RunData data = new RunData();
        data.id = run.Id;
        data.objectApiName = run.Object_API_Name__c;
        SObjectType objectType = Schema.getGlobalDescribe().get(run.Object_API_Name__c);
        data.objectLabel = objectType == null ? run.Object_API_Name__c : objectType.getDescribe().getLabel();
        data.mode = run.Mode__c;
        data.status = run.Status__c;
        data.active = run.Active_Key__c != null;
        data.recordsScanned = zeroIfNull(run.Records_Scanned__c);
        data.filesEligible = zeroIfNull(run.Files_Eligible__c);
        data.bytesEligible = zeroIfNull(run.Bytes_Eligible__c);
        data.filesMoved = zeroIfNull(run.Files_Moved__c);
        data.bytesMoved = zeroIfNull(run.Bytes_Moved__c);
        data.filesFailed = zeroIfNull(run.Files_Failed__c);
        data.filesChanged = zeroIfNull(run.Files_Changed__c);
        data.leftLinked = zeroIfNull(run.Left_Linked__c);
        data.leftVersions = zeroIfNull(run.Left_Versions__c);
        data.leftPublicLink = zeroIfNull(run.Left_Public_Link__c);
        data.leftTooLarge = zeroIfNull(run.Left_Too_Large__c);
        data.message = run.Message__c;
        return data;
    }

    /**
     * Starts an estimate, or a move when moveFiles is true. Returns the run's Id.
     * @param maxFiles move at most this many files; null means all
     */
    public static Id start(String objectApiName, Boolean moveFiles, Integer maxFiles) {
        ConnectorSettingsService.requireManage();
        SObjectType objectType = objectApiName == null ? null : Schema.getGlobalDescribe().get(objectApiName);
        if (objectType == null || StorageRouting.accountFor(objectType.getDescribe().getName()) == null) {
            throw new BackfillException(System.Label.CFC_Error_Backfill_Object);
        }
        if (moveFiles == true && !isMovingOn()) {
            throw new BackfillException(System.Label.CFC_Error_Backfill_Inactive);
        }
        if (maxFiles != null && maxFiles < 1) {
            throw new BackfillException(System.Label.CFC_Error_Backfill_Max);
        }

        Cloud_Backfill__c run = new Cloud_Backfill__c(
            Object_API_Name__c = objectType.getDescribe().getName(),
            Mode__c = moveFiles == true ? MODE_MOVE : MODE_ESTIMATE,
            Status__c = STATUS_SCANNING,
            Max_Files__c = moveFiles == true ? maxFiles : null,
            Active_Key__c = ACTIVE_KEY
        );
        try {
            Database.insert(run, AccessLevel.SYSTEM_MODE);
        } catch (DmlException e) {
            if (e.getDmlType(0) == StatusCode.DUPLICATE_VALUE) {
                throw new BackfillException(System.Label.CFC_Error_Backfill_Running);
            }
            throw e;
        }
        run.Job_Ids__c = Database.executeBatch(new BackfillScanBatch(run), SCAN_SCOPE);
        Database.update(run, AccessLevel.SYSTEM_MODE);
        return run.Id;
    }

    /** Stops an active run. Files in progress finish; files still waiting are never touched. */
    public static void requestStop(Id runId) {
        ConnectorSettingsService.requireManage();
        Cloud_Backfill__c run = lockRun(runId);
        if (run == null || run.Active_Key__c == null) {
            throw new BackfillException(System.Label.CFC_Error_Backfill_Stop);
        }
        // Again on a run that is already stopping: allowed, in case its clean-up job was lost.
        flagStop(run, null);
    }

    // ---------- used by the jobs ----------

    /**
     * Stops the run from inside a job. Never throws: the file just handled must not be rolled back.
     * If the run can't be locked now, the next file tries again.
     */
    public static void autoStop(Id runId, String reason) {
        try {
            Cloud_Backfill__c run = lockRun(runId);
            Boolean canQueue = Limits.getQueueableJobs() < Limits.getLimitQueueableJobs();
            if (run != null && run.Active_Key__c != null && !run.Stop_Requested__c && canQueue) {
                flagStop(run, reason);
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Cloud File Connector: could not stop the backfill yet. ' + e);
        }
    }

    public static Boolean isStopping(Id runId) {
        List<Cloud_Backfill__c> runs = [
            SELECT Stop_Requested__c, Active_Key__c
            FROM Cloud_Backfill__c
            WHERE Id = :runId
            WITH SYSTEM_MODE
        ];
        return runs.isEmpty() || runs[0].Stop_Requested__c || runs[0].Active_Key__c == null;
    }

    public static Boolean isMovingOn() {
        return CloudConnectorSettings.get().Active__c == true;
    }

    /**
     * Adds a move job's counts to the run. Returns false when the run is locked by another job; the caller keeps
     * the counts for next time. Never throws, because that would roll back a file that already moved.
     */
    public static Boolean addProgress(Id runId, Progress progress) {
        try {
            Cloud_Backfill__c run = lockRun(runId);
            if (run != null) {
                run.Files_Moved__c = zeroIfNull(run.Files_Moved__c) + progress.moved;
                run.Bytes_Moved__c = zeroIfNull(run.Bytes_Moved__c) + progress.movedBytes;
                run.Files_Failed__c = zeroIfNull(run.Files_Failed__c) + progress.failed;
                run.Files_Changed__c = zeroIfNull(run.Files_Changed__c) + progress.changed;
                Database.update(run, AccessLevel.SYSTEM_MODE);
            }
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    /** Starts the move jobs, unless the run was stopped in the meantime. */
    public static void startLanes(Id runId) {
        Cloud_Backfill__c run = lockRun(runId);
        if (run == null || run.Active_Key__c == null || run.Stop_Requested__c) {
            return;
        }
        List<String> jobIds = new List<String>();
        for (Integer lane = 0; lane < LANES; lane++) {
            jobIds.add(Database.executeBatch(new BackfillMoveBatch(runId, lane), 1));
        }
        run.Status__c = STATUS_MOVING;
        run.Lanes_Running__c = LANES;
        run.Job_Ids__c = String.join(jobIds, ',');
        Database.update(run, AccessLevel.SYSTEM_MODE);
    }

    /** A move job is done. The last one closes the run. */
    public static void laneFinished(Id runId) {
        Cloud_Backfill__c run = lockRun(runId);
        if (run == null || run.Active_Key__c == null || run.Stop_Requested__c) {
            return; // BackfillStopQueueable closes a stopped run
        }
        run.Lanes_Running__c = zeroIfNull(run.Lanes_Running__c) - 1;
        Database.update(run, AccessLevel.SYSTEM_MODE);
        if (run.Lanes_Running__c <= 0) {
            cleanUp(runId, STATUS_COMPLETED);
        }
    }

    /** Removes the run's rows that are still waiting, then closes the run with this status. */
    public static void cleanUp(Id runId, String finalStatus) {
        Database.executeBatch(new BackfillCleanupBatch(runId, finalStatus), 2000);
    }

    /** Ends the run, so another one can start. A message that is already there (e.g. why it stopped) stays. */
    public static void close(Id runId, String finalStatus, String message) {
        Cloud_Backfill__c run = lockRun(runId);
        if (run == null || run.Active_Key__c == null) {
            return;
        }
        run.Status__c = finalStatus;
        run.Active_Key__c = null;
        run.Ended_On__c = System.now();
        if (String.isBlank(run.Message__c)) {
            run.Message__c = message;
        }
        Database.update(run, AccessLevel.SYSTEM_MODE);
    }

    /** The run, locked until the transaction ends; null when it was deleted. */
    public static Cloud_Backfill__c lockRun(Id runId) {
        for (Integer attempt = 1; true; attempt++) {
            try {
                List<Cloud_Backfill__c> runs = [
                    SELECT
                        Id,
                        Status__c,
                        Active_Key__c,
                        Stop_Requested__c,
                        Lanes_Running__c,
                        Job_Ids__c,
                        Message__c,
                        Files_Moved__c,
                        Bytes_Moved__c,
                        Files_Failed__c,
                        Files_Changed__c
                    FROM Cloud_Backfill__c
                    WHERE Id = :runId
                    WITH SYSTEM_MODE
                    FOR UPDATE
                ];
                return runs.isEmpty() ? null : runs[0];
            } catch (QueryException e) {
                if (attempt >= LOCK_TRIES) {
                    throw e;
                }
            }
        }
        return null;
    }

    private static void flagStop(Cloud_Backfill__c run, String reason) {
        run.Stop_Requested__c = true;
        run.Status__c = STATUS_STOPPING;
        if (reason != null) {
            run.Message__c = reason;
        }
        Database.update(run, AccessLevel.SYSTEM_MODE);
        System.enqueueJob(new BackfillStopQueueable(run.Id), STOP_DELAY_MINUTES);
    }

    private static Decimal zeroIfNull(Decimal value) {
        return value == null ? 0 : value;
    }

    public class BackfillException extends Exception {
    }
}
