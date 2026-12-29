/**
 * Backfill, first step: goes through an object's records, counts the files that can move and the ones that must
 * stay (FileMoveRules) and, in Move mode, creates a Queued Cloud_File__c for each file that can move.
 *
 * Files that must stay get no row, so a later run finds them again when the rules or the size cap change.
 *
 * WITHOUT SHARING and system mode on purpose: private records and other users' files must be found too.
 */
public without sharing class BackfillScanBatch implements Database.Batchable<SObject>, Database.Stateful {
    /** Salesforce Enhanced Notes are ContentDocuments too; they are not files to move. */
    private static final String NOTE_FILE_TYPE = 'SNOTE';

    private final Id runId;
    private final String objectName;
    private final Boolean moveFiles;
    private final Integer maxFiles;

    private Integer records = 0;
    private Integer files = 0;
    private Long bytes = 0;
    private Map<String, Integer> left = new Map<String, Integer>();
    /** Files per move job so far; a record goes to the job with the fewest. */
    private List<Integer> laneSizes = new List<Integer>();

    public BackfillScanBatch(Cloud_Backfill__c run) {
        runId = run.Id;
        objectName = run.Object_API_Name__c;
        moveFiles = run.Mode__c == BackfillService.MODE_MOVE;
        maxFiles = run.Max_Files__c == null ? null : run.Max_Files__c.intValue();
        for (Integer lane = 0; lane < BackfillService.LANES; lane++) {
            laneSizes.add(0);
        }
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        // objectName comes from describe (BackfillService.start), not user input; escaped anyway.
        return Database.getQueryLocator(
            'SELECT Id FROM ' + String.escapeSingleQuotes(objectName),
            AccessLevel.SYSTEM_MODE
        );
    }

    public void execute(Database.BatchableContext context, List<SObject> scope) {
        if (isFull() || BackfillService.isStopping(runId)) {
            return;
        }
        records += scope.size();
        Map<Id, Id> parentIdByDocumentId = linkedDocuments(new Map<Id, SObject>(scope).keySet());
        Map<Id, Cloud_File__c> skippedRows = removeTracked(parentIdByDocumentId);
        if (!parentIdByDocumentId.isEmpty()) {
            Map<Id, Id> selected = pickFiles(parentIdByDocumentId);
            if (moveFiles && !selected.isEmpty()) {
                queue(selected, skippedRows);
            }
        }
        saveCounts();
    }

    public void finish(Database.BatchableContext context) {
        if (BackfillService.isStopping(runId)) {
            return; // BackfillStopQueueable closes the run
        }
        Integer errors = context == null
            ? 0
            : [SELECT NumberOfErrors FROM AsyncApexJob WHERE Id = :context.getJobId() WITH SYSTEM_MODE].NumberOfErrors;
        if (errors > 0) {
            Database.update(
                new Cloud_Backfill__c(
                    Id = runId,
                    Message__c = errors +
                        ' group(s) of records could not be scanned, so some files may be missing from the counts.'
                ),
                AccessLevel.SYSTEM_MODE
            );
        }
        if (moveFiles && files > 0) {
            System.enqueueJob(new BackfillStartQueueable(runId, objectName));
        } else {
            BackfillService.close(runId, BackfillService.STATUS_COMPLETED, null);
        }
    }

    private Boolean isFull() {
        return moveFiles && maxFiles != null && files >= maxFiles;
    }

    /** Files (not notes) on these records → the record. */
    private static Map<Id, Id> linkedDocuments(Set<Id> recordIds) {
        Map<Id, Id> parentIdByDocumentId = new Map<Id, Id>();
        for (ContentDocumentLink link : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :recordIds AND ContentDocument.FileType != :NOTE_FILE_TYPE
            WITH SYSTEM_MODE
        ]) {
            parentIdByDocumentId.put(link.ContentDocumentId, link.LinkedEntityId);
        }
        return parentIdByDocumentId;
    }

    /**
     * Removes files that already have a Cloud_File__c. Exception: files whose only rows are Skipped are checked
     * again; the returned rows (same record) are reused instead of creating a second one.
     */
    private static Map<Id, Cloud_File__c> removeTracked(Map<Id, Id> parentIdByDocumentId) {
        Set<String> documentIds = new Set<String>();
        for (Id documentId : parentIdByDocumentId.keySet()) {
            documentIds.add(documentId);
        }
        Map<Id, Cloud_File__c> skipped = new Map<Id, Cloud_File__c>();
        Set<Id> tracked = new Set<Id>();
        for (Cloud_File__c row : [
            SELECT Id, Status__c, Parent_Record_Id__c, Source_Content_Document_Id__c
            FROM Cloud_File__c
            WHERE Source_Content_Document_Id__c IN :documentIds
            WITH SYSTEM_MODE
        ]) {
            Id documentId = (Id) row.Source_Content_Document_Id__c;
            if (row.Status__c != FileTransferService.STATUS_SKIPPED) {
                tracked.add(documentId);
            } else if (row.Parent_Record_Id__c == parentIdByDocumentId.get(documentId)) {
                skipped.put(documentId, row);
            }
        }
        parentIdByDocumentId.keySet().removeAll(tracked);
        return skipped;
    }

    /** Applies the rules, counts, and returns the files that can move, up to the maximum. */
    private Map<Id, Id> pickFiles(Map<Id, Id> parentIdByDocumentId) {
        Map<Id, FileMoveRules.Reason> reasons = FileMoveRules.evaluate(
            parentIdByDocumentId,
            CloudConnectorSettings.get().Max_File_Size_MB__c
        );
        Map<Id, Id> selected = new Map<Id, Id>();
        for (ContentDocument document : [
            SELECT Id, ContentSize
            FROM ContentDocument
            WHERE Id IN :parentIdByDocumentId.keySet()
            WITH SYSTEM_MODE
        ]) {
            FileMoveRules.Reason reason = reasons.get(document.Id);
            if (reason != null) {
                left.put(reason.name(), leftCount(reason) + 1);
            } else if (!isFull()) {
                files++;
                bytes += document.ContentSize;
                selected.put(document.Id, parentIdByDocumentId.get(document.Id));
            }
        }
        return selected;
    }

    /**
     * All files of a record go to the same move job: two jobs would each create the record's folder.
     * A record's files are always in one scope, so the choice only has to hold within this call.
     */
    private void queue(Map<Id, Id> parentIdByDocumentId, Map<Id, Cloud_File__c> skippedRows) {
        Map<Id, Integer> laneByParent = new Map<Id, Integer>();
        List<Cloud_File__c> created = new List<Cloud_File__c>();
        List<Cloud_File__c> reused = new List<Cloud_File__c>();
        for (Cloud_File__c row : FileTransferService.buildRecords(parentIdByDocumentId)) {
            Id parentId = (Id) row.Parent_Record_Id__c;
            if (!laneByParent.containsKey(parentId)) {
                laneByParent.put(parentId, smallestLane());
            }
            Integer lane = laneByParent.get(parentId);
            laneSizes[lane] = laneSizes[lane] + 1;
            row.Status__c = FileTransferService.STATUS_QUEUED;
            row.Backfill_Id__c = runId;
            row.Backfill_Lane__c = lane;
            Cloud_File__c skipped = skippedRows.get((Id) row.Source_Content_Document_Id__c);
            if (skipped == null) {
                created.add(row);
            } else {
                row.Id = skipped.Id;
                row.Error_Message__c = null;
                reused.add(row);
            }
        }
        Database.insert(created, AccessLevel.SYSTEM_MODE);
        Database.update(reused, AccessLevel.SYSTEM_MODE);
    }

    private Integer smallestLane() {
        Integer smallest = 0;
        for (Integer lane = 1; lane < laneSizes.size(); lane++) {
            if (laneSizes[lane] < laneSizes[smallest]) {
                smallest = lane;
            }
        }
        return smallest;
    }

    private Integer leftCount(FileMoveRules.Reason reason) {
        Integer count = left.get(reason.name());
        return count == null ? 0 : count;
    }

    /** Only count fields, so a stop requested meanwhile isn't overwritten. */
    private void saveCounts() {
        Database.update(
            new Cloud_Backfill__c(
                Id = runId,
                Records_Scanned__c = records,
                Files_Eligible__c = files,
                Bytes_Eligible__c = bytes,
                Left_Linked__c = leftCount(FileMoveRules.Reason.LINKED_ELSEWHERE),
                Left_Versions__c = leftCount(FileMoveRules.Reason.OLDER_VERSIONS),
                Left_Public_Link__c = leftCount(FileMoveRules.Reason.PUBLIC_LINK),
                Left_Too_Large__c = leftCount(FileMoveRules.Reason.TOO_LARGE)
            ),
            AccessLevel.SYSTEM_MODE
        );
    }
}
