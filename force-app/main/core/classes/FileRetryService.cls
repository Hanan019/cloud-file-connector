/**
 * Retries files that didn't move (roadmap slice 6, ADR-0016).
 * - Hourly job: Failed files still under Max_Attempts__c, and Pending files the immediate job didn't reach
 *   (chain limit), once they have been untouched for a while. Runs as the admin who turned it on.
 * - Retry now: one Failed or Skipped file from the Cloud Files card, with its attempts reset.
 *
 * WITHOUT SHARING on purpose, like FileTransferService: the job must see every user's files. The single-file
 * retry first checks in user mode that the user can see the file.
 */
public without sharing class FileRetryService implements Schedulable {
    public static final String JOB_NAME = 'Cloud Connector retry';
    /** Every hour at minute 15. */
    @TestVisible
    private static final String HOURLY = '0 15 * * * ?';
    /** Files per run: one queueable chain moves them one by one. */
    @TestVisible
    private static final Integer BATCH_SIZE = 50;
    /** Leave fresh rows to the immediate job and give failures a pause before the next try. */
    @TestVisible
    private static Integer waitMinutes = 15;

    public void execute(SchedulableContext context) {
        retryDue();
    }

    /** Enqueues due files when moving is on. Returns how many. */
    public static Integer retryDue() {
        Cloud_Connector_Setting__mdt setting = CloudConnectorSettings.get();
        if (setting.Active__c != true) {
            return 0;
        }
        Decimal maxAttempts = setting.Max_Attempts__c == null
            ? ConnectorSettingsService.MAX_ATTEMPTS
            : setting.Max_Attempts__c;
        Datetime untouchedSince = Datetime.now().addMinutes(-waitMinutes);
        List<String> statuses = new List<String>{
            FileTransferService.STATUS_FAILED,
            FileTransferService.STATUS_PENDING
        };
        Map<Id, Cloud_File__c> due = new Map<Id, Cloud_File__c>(
            [
                SELECT Id
                FROM Cloud_File__c
                WHERE Status__c IN :statuses AND Attempts__c < :maxAttempts AND LastModifiedDate < :untouchedSince
                WITH SYSTEM_MODE
                ORDER BY LastModifiedDate
                LIMIT :BATCH_SIZE
            ]
        );
        FileTransferQueueable.enqueue(new List<Id>(due.keySet()), 0);
        return due.size();
    }

    public static Boolean isScheduled() {
        return [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME WITH SYSTEM_MODE] > 0;
    }

    /** Turns the hourly job on or off. Needs the manage permission. */
    public static void setScheduled(Boolean enabled) {
        ConnectorSettingsService.requireManage();
        for (CronTrigger job : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :JOB_NAME WITH SYSTEM_MODE]) {
            System.abortJob(job.Id);
        }
        if (enabled == true) {
            System.schedule(JOB_NAME, HOURLY, new FileRetryService());
        }
    }

    /** Retries one Failed or Skipped file now, starting its attempts again. */
    public static void retryNow(Id cloudFileId) {
        List<Cloud_File__c> visible;
        try {
            visible = [SELECT Id, Status__c FROM Cloud_File__c WHERE Id = :cloudFileId WITH USER_MODE];
        } catch (QueryException e) {
            throw new RetryException(System.Label.CFC_Error_Retry); // no access to Cloud Files
        }
        Boolean retryable =
            !visible.isEmpty() &&
            (visible[0].Status__c == FileTransferService.STATUS_FAILED ||
            visible[0].Status__c == FileTransferService.STATUS_SKIPPED);
        if (!retryable) {
            throw new RetryException(System.Label.CFC_Error_Retry);
        }
        // System mode: users only read Cloud_File__c; the query above proved they can see this file.
        Database.update(
            new Cloud_File__c(
                Id = cloudFileId,
                Status__c = FileTransferService.STATUS_PENDING,
                Attempts__c = 0,
                Error_Message__c = null
            ),
            AccessLevel.SYSTEM_MODE
        );
        FileTransferQueueable.enqueue(new List<Id>{ cloudFileId }, 0);
    }

    public class RetryException extends Exception {
    }
}
