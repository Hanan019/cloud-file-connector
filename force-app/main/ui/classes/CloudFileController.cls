/**
 * Backs the cloudFileList component: lists the Cloud_File__c rows of one record and retries one file.
 * Runs in user mode, so users only see rows and fields they have access to.
 */
public with sharing class CloudFileController {
    private static final Integer MAX_ROWS = 200;

    @AuraEnabled
    public static List<Cloud_File__c> getFiles(Id recordId) {
        if (recordId == null) {
            return new List<Cloud_File__c>();
        }
        String parentId = recordId;
        try {
            return [
                SELECT
                    Id,
                    File_Name__c,
                    File_Extension__c,
                    Size_Bytes__c,
                    Status__c,
                    Error_Message__c,
                    Web_Url__c,
                    Preview_Url__c,
                    Moved_On__c,
                    CreatedDate
                FROM Cloud_File__c
                WHERE Parent_Record_Id__c = :parentId
                WITH USER_MODE
                ORDER BY CreatedDate DESC
                LIMIT :MAX_ROWS
            ];
        } catch (QueryException e) {
            // Usually missing object/field access: tell the user instead of a generic error.
            throw new AuraHandledException(e.getMessage());
        }
    }

    /** Retry on a Failed or Skipped file (ADR-0016). */
    @AuraEnabled
    public static void retryFile(Id cloudFileId) {
        try {
            FileRetryService.retryNow(cloudFileId);
        } catch (Exception e) {
            AuraHandledException auraException = new AuraHandledException(e.getMessage());
            auraException.setMessage(e.getMessage());
            throw auraException;
        }
    }
}
