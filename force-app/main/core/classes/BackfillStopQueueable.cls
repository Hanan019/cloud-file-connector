/**
 * Closes a stopped backfill. Runs a few minutes after the stop: by then the jobs have seen the flag and no file is
 * in progress, so aborting them and removing the waiting rows can't leave a copy in the cloud without a record.
 */
public inherited sharing class BackfillStopQueueable implements Queueable {
    private final Id runId;

    public BackfillStopQueueable(Id runId) {
        this.runId = runId;
    }

    public void execute(QueueableContext context) {
        List<Cloud_Backfill__c> runs = [
            SELECT Job_Ids__c
            FROM Cloud_Backfill__c
            WHERE Id = :runId AND Active_Key__c != NULL
            WITH SYSTEM_MODE
        ];
        if (runs.isEmpty()) {
            return;
        }
        List<String> jobIds = runs[0].Job_Ids__c == null ? new List<String>() : runs[0].Job_Ids__c.split(',');
        for (AsyncApexJob job : [
            SELECT Id
            FROM AsyncApexJob
            WHERE Id IN :jobIds AND Status IN ('Holding', 'Queued', 'Preparing', 'Processing')
            WITH SYSTEM_MODE
        ]) {
            System.abortJob(job.Id);
        }
        BackfillService.cleanUp(runId, BackfillService.STATUS_STOPPED);
    }
}
