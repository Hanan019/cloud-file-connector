/**
 * Backfill, last step: removes rows of the run that are still Queued and closes the run. Only the waiting rows go;
 * their files were never touched and a later run finds them again.
 */
public inherited sharing class BackfillCleanupBatch implements Database.Batchable<SObject>, Database.Stateful {
    private final Id runId;
    private final String finalStatus;
    private Integer waiting = 0;

    public BackfillCleanupBatch(Id runId, String finalStatus) {
        this.runId = runId;
        this.finalStatus = finalStatus;
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        return Database.getQueryLocator(
            [
                SELECT Id
                FROM Cloud_File__c
                WHERE Backfill_Id__c = :runId AND Status__c = :FileTransferService.STATUS_QUEUED
                WITH SYSTEM_MODE
            ]
        );
    }

    public void execute(Database.BatchableContext context, List<Cloud_File__c> scope) {
        waiting += scope.size();
        Database.delete(scope, false, AccessLevel.SYSTEM_MODE);
    }

    public void finish(Database.BatchableContext context) {
        Boolean unexpected = waiting > 0 && finalStatus == BackfillService.STATUS_COMPLETED;
        BackfillService.close(
            runId,
            finalStatus,
            unexpected
                ? waiting + ' file(s) could not be processed and stay in Salesforce. Run it again to retry.'
                : null
        );
    }
}
