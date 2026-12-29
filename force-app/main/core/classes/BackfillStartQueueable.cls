/**
 * Backfill, between scan and move: checks that the storage account is signed in and creates the object's folder.
 * Without this, the parallel move jobs would each create that folder, or each fail on an expired sign-in.
 */
public inherited sharing class BackfillStartQueueable implements Queueable, Database.AllowsCallouts {
    private final Id runId;
    private final String objectName;

    public BackfillStartQueueable(Id runId, String objectName) {
        this.runId = runId;
        this.objectName = objectName;
    }

    public void execute(QueueableContext context) {
        if (BackfillService.isStopping(runId)) {
            return;
        }
        try {
            new FileTransferService().prepareObjectFolder(objectName);
        } catch (Exception e) {
            Database.update(
                new Cloud_Backfill__c(
                    Id = runId,
                    Message__c = 'No files were moved: the storage account could not be used. ' + e.getMessage()
                ),
                AccessLevel.SYSTEM_MODE
            );
            BackfillService.cleanUp(runId, BackfillService.STATUS_FAILED);
            return;
        }
        BackfillService.startLanes(runId);
    }
}
