/**
 * When a file is attached to an object configured in the Cloud Connector app, creates a Pending Cloud_File__c
 * and enqueues the transfer job right away (Delay_Minutes__c, default 0 — ADR-0008).
 *
 * WITHOUT SHARING on purpose: the duplicate check must see every Cloud_File__c, not only the ones the
 * uploading user can see, and the user doesn't need access to Cloud_File__c to attach files.
 *
 * Never throws: a problem here must not stop users from attaching files. The file then simply
 * stays in Salesforce.
 */
public without sharing class ContentDocumentLinkTriggerHandler {
    /** Salesforce Enhanced Notes are ContentDocuments too; they are not files to move. */
    private static final String NOTE_FILE_TYPE = 'SNOTE';

    public static void afterInsert(List<ContentDocumentLink> links) {
        try {
            handle(links);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Cloud File Connector: could not queue files. ' + e);
        }
    }

    private static void handle(List<ContentDocumentLink> links) {
        Cloud_Connector_Setting__mdt setting = CloudConnectorSettings.get();
        if (setting.Active__c != true) {
            return;
        }

        Set<String> enabledObjects = StorageRouting.accountsByObject().keySet();
        Map<Id, Id> parentIdByDocumentId = new Map<Id, Id>();
        for (ContentDocumentLink link : links) {
            String objectName = link.LinkedEntityId.getSObjectType().getDescribe().getName().toLowerCase();
            if (enabledObjects.contains(objectName) && !parentIdByDocumentId.containsKey(link.ContentDocumentId)) {
                parentIdByDocumentId.put(link.ContentDocumentId, link.LinkedEntityId);
            }
        }
        if (parentIdByDocumentId.isEmpty()) {
            return;
        }

        removeNotes(parentIdByDocumentId);
        removeAlreadyTracked(parentIdByDocumentId);
        if (parentIdByDocumentId.isEmpty()) {
            return;
        }

        List<Cloud_File__c> rows = FileTransferService.createPendingRecords(parentIdByDocumentId);
        enqueue(rows, setting);
    }

    private static void removeNotes(Map<Id, Id> parentIdByDocumentId) {
        for (ContentDocument document : [
            SELECT Id
            FROM ContentDocument
            WHERE Id IN :parentIdByDocumentId.keySet() AND FileType = :NOTE_FILE_TYPE
            WITH SYSTEM_MODE
        ]) {
            parentIdByDocumentId.remove(document.Id);
        }
    }

    /** A file linked again (e.g. to a second record) already has a row; don't queue it twice. */
    private static void removeAlreadyTracked(Map<Id, Id> parentIdByDocumentId) {
        Set<String> documentIds = new Set<String>();
        for (Id documentId : parentIdByDocumentId.keySet()) {
            documentIds.add(documentId);
        }
        for (Cloud_File__c existing : [
            SELECT Source_Content_Document_Id__c
            FROM Cloud_File__c
            WHERE Source_Content_Document_Id__c IN :documentIds
            WITH SYSTEM_MODE
        ]) {
            parentIdByDocumentId.remove((Id) existing.Source_Content_Document_Id__c);
        }
    }

    /** One job for the whole batch. If no job can be enqueued here, rows stay Pending for the retry job. */
    private static void enqueue(List<Cloud_File__c> rows, Cloud_Connector_Setting__mdt setting) {
        if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
            System.debug(LoggingLevel.WARN, 'Cloud File Connector: queueable limit reached; rows stay Pending.');
            return;
        }
        List<Id> ids = new List<Id>();
        for (Cloud_File__c row : rows) {
            ids.add(row.Id);
        }
        Integer delay = setting.Delay_Minutes__c == null ? null : setting.Delay_Minutes__c.intValue();
        FileTransferQueueable.enqueue(ids, delay);
    }
}
