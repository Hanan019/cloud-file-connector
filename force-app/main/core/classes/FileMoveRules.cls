/**
 * Decides which Salesforce files must stay where they are because moving them would lose something
 * (ADR-0006 rules 4, 6 and 7, ADR-0003). Bulk, so a scan of many files can use the same rules as the transfer job.
 *
 * WITHOUT SHARING on purpose: a link, version or public link the running user can't see is still destroyed when
 * the file is deleted, so all of them must count.
 */
public without sharing class FileMoveRules {
    private static final Integer DEFAULT_MAX_MB = 10;
    private static final Long BYTES_PER_MB = 1024 * 1024;

    /**
     * Files that must stay in Salesforce, with the reason. Files that may move are not in the result.
     * @param parentIdByDocumentId ContentDocument Id → the record whose file it is
     * @param maxFileSizeMb size cap; null means the default (10 MB)
     */
    public static Map<Id, String> reasonsToStay(Map<Id, Id> parentIdByDocumentId, Decimal maxFileSizeMb) {
        Map<Id, String> reasons = new Map<Id, String>();
        // Lowest priority first: a later rule replaces the reason of an earlier one.
        addPublicLinks(parentIdByDocumentId.keySet(), reasons);
        addVersionsAndSize(
            parentIdByDocumentId.keySet(),
            maxFileSizeMb == null ? DEFAULT_MAX_MB : maxFileSizeMb,
            reasons
        );
        addLinkedElsewhere(parentIdByDocumentId, reasons);
        return reasons;
    }

    /**
     * Public links (Content Deliveries) stop working when the file is deleted. Expired ones don't count.
     * Dynamic on purpose: the feature can be off in an org, and the package must not depend on it.
     */
    private static void addPublicLinks(Set<Id> documentIds, Map<Id, String> reasons) {
        if (Type.forName('Schema.ContentDistribution') == null) {
            return;
        }
        for (
            SObject link : Database.queryWithBinds(
                'SELECT ContentDocumentId FROM ContentDistribution WHERE ContentDocumentId IN :documentIds ' +
                'AND (PreferencesExpires = FALSE OR ExpiryDate > :now)',
                new Map<String, Object>{ 'documentIds' => documentIds, 'now' => System.now() },
                AccessLevel.SYSTEM_MODE
            )
        ) {
            reasons.put(
                (Id) link.get('ContentDocumentId'),
                'File has a public link that would stop working, so it stays in Salesforce.'
            );
        }
    }

    /** Only the latest version is uploaded, but deleting the document removes every version. */
    private static void addVersionsAndSize(Set<Id> documentIds, Decimal maxMb, Map<Id, String> reasons) {
        Set<Id> tooLarge = new Set<Id>();
        for (ContentVersion version : [
            SELECT ContentDocumentId, ContentSize, IsLatest
            FROM ContentVersion
            WHERE ContentDocumentId IN :documentIds
            WITH SYSTEM_MODE
        ]) {
            if (!version.IsLatest) {
                reasons.put(
                    version.ContentDocumentId,
                    'File has older versions that would be lost, so it stays in Salesforce.'
                );
            } else if (version.ContentSize > maxMb * BYTES_PER_MB) {
                tooLarge.add(version.ContentDocumentId);
            }
        }
        for (Id documentId : tooLarge) {
            reasons.put(documentId, 'File is larger than ' + maxMb + ' MB (ADR-0003).');
        }
    }

    /**
     * Shared with anything besides the parent record and users (every file has a link to its owner).
     * Deleting it would remove it there too.
     */
    private static void addLinkedElsewhere(Map<Id, Id> parentIdByDocumentId, Map<Id, String> reasons) {
        for (ContentDocumentLink link : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE ContentDocumentId IN :parentIdByDocumentId.keySet()
            WITH SYSTEM_MODE
        ]) {
            Boolean isUser = link.LinkedEntityId.getSObjectType() == User.SObjectType;
            if (!isUser && link.LinkedEntityId != parentIdByDocumentId.get(link.ContentDocumentId)) {
                reasons.put(
                    link.ContentDocumentId,
                    'File is also linked to other records or libraries, so it stays in Salesforce.'
                );
            }
        }
    }
}
