/**
 * Moves files one per execution and chains itself for the rest, so each file gets its own
 * callout, heap and CPU limits (ARCHITECTURE §5).
 */
public with sharing class FileTransferQueueable implements Queueable, Database.AllowsCallouts {
    @TestVisible
    private static final Integer MAX_DELAY_MINUTES = 10;

    private final List<Id> cloudFileIds;

    public FileTransferQueueable(List<Id> cloudFileIds) {
        this.cloudFileIds = cloudFileIds == null ? new List<Id>() : new List<Id>(cloudFileIds);
    }

    /** Enqueues the job. Delay is clamped to 0–10 minutes (platform limit). Returns null for an empty list. */
    public static Id enqueue(List<Id> cloudFileIds, Integer delayMinutes) {
        if (cloudFileIds == null || cloudFileIds.isEmpty()) {
            return null;
        }
        Integer delay = delayMinutes == null ? 0 : Math.max(0, Math.min(MAX_DELAY_MINUTES, delayMinutes));
        return System.enqueueJob(new FileTransferQueueable(cloudFileIds), delay);
    }

    public void execute(QueueableContext context) {
        if (cloudFileIds.isEmpty()) {
            return;
        }
        Id current = cloudFileIds.remove(0);
        new FileTransferService().transfer(current);

        if (!cloudFileIds.isEmpty()) {
            chain();
        }
    }

    /**
     * Some orgs cap chain depth (Developer/trial orgs: 5; tests: 1). If chaining isn't possible the
     * remaining rows stay Pending and the scheduled retry job (slice 6) picks them up.
     */
    private void chain() {
        // Going over the enqueue limit throws an uncatchable LimitException, so check it first.
        // A too-deep chain throws a catchable AsyncException.
        Boolean underLimit = Limits.getQueueableJobs() < Limits.getLimitQueueableJobs();
        String reason = 'queueable limit reached';
        try {
            if (underLimit) {
                System.enqueueJob(new FileTransferQueueable(cloudFileIds));
                return;
            }
        } catch (AsyncException e) {
            reason = e.getMessage();
        }
        System.debug(
            LoggingLevel.WARN,
            'Could not chain (' + reason + '); ' + cloudFileIds.size() + ' file(s) stay Pending for the retry job.'
        );
    }
}
