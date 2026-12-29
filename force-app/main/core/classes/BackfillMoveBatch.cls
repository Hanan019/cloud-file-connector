/**
 * Backfill, move step: transfers one file per transaction (scope 1). A batch, not a chain of queueables, because
 * Developer and trial orgs stop chains at depth 5. BackfillService.LANES of these run side by side.
 *
 * Rows whose transaction died (e.g. a limit) stay Queued; BackfillCleanupBatch reports them.
 */
public inherited sharing class BackfillMoveBatch implements Database.Batchable<SObject>, Database.Stateful, Database.AllowsCallouts {
    /** Stop the run after this many failures in a row, e.g. an expired sign-in. */
    @TestVisible
    private static final Integer MAX_FAILURES_IN_A_ROW = 10;

    private final Id runId;
    private final Integer lane;
    @TestVisible
    private Integer failuresInARow = 0;
    private BackfillService.Progress unsaved = new BackfillService.Progress();

    public BackfillMoveBatch(Id runId, Integer lane) {
        this.runId = runId;
        this.lane = lane;
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        return Database.getQueryLocator(
            [
                SELECT Id
                FROM Cloud_File__c
                WHERE
                    Backfill_Id__c = :runId
                    AND Backfill_Lane__c = :lane
                    AND Status__c = :FileTransferService.STATUS_QUEUED
                WITH SYSTEM_MODE
            ]
        );
    }

    public void execute(Database.BatchableContext context, List<Cloud_File__c> scope) {
        if (BackfillService.isStopping(runId)) {
            return;
        }
        if (!BackfillService.isMovingOn()) {
            BackfillService.autoStop(runId, 'Stopped because Move files automatically was turned off.');
            return;
        }
        for (Cloud_File__c row : scope) {
            count(transfer(row.Id));
        }
        if (BackfillService.addProgress(runId, unsaved)) {
            unsaved = new BackfillService.Progress();
        }
    }

    public void finish(Database.BatchableContext context) {
        BackfillService.addProgress(runId, unsaved);
        BackfillService.laneFinished(runId);
    }

    /** The row after the transfer, or a Failed one when even saving the result failed. */
    private static Cloud_File__c transfer(Id cloudFileId) {
        try {
            return new FileTransferService().transfer(cloudFileId);
        } catch (Exception e) {
            return new Cloud_File__c(Status__c = FileTransferService.STATUS_FAILED, Error_Message__c = e.getMessage());
        }
    }

    private void count(Cloud_File__c row) {
        if (row == null) {
            return; // deleted meanwhile
        }
        if (row.Status__c == FileTransferService.STATUS_FAILED) {
            unsaved.failed++;
            failuresInARow++;
            if (failuresInARow >= MAX_FAILURES_IN_A_ROW) {
                BackfillService.autoStop(
                    runId,
                    'Stopped after ' + failuresInARow + ' failures in a row. Last error: ' + row.Error_Message__c
                );
            }
            return;
        }
        failuresInARow = 0;
        if (row.Status__c == FileTransferService.STATUS_MOVED) {
            unsaved.moved++;
            unsaved.movedBytes += row.Size_Bytes__c == null ? 0 : row.Size_Bytes__c.longValue();
        } else {
            unsaved.changed++;
        }
    }
}
