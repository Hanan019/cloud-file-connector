/**
 * Gives users access to the sign-in (External Credential principal) of storage accounts the app creates.
 *
 * The transfer job runs as the user who uploaded the file, so uploaders need principal access. A packaged
 * permission set can't be edited in a subscriber org, so the app keeps an org-owned permission set
 * "Cloud Connector Storage Access" and adds each new principal to it (ADR-0011).
 *
 * Setup objects only, so it runs in the same transaction as the credential creation (step 1 of Add account).
 * System mode on purpose: callers have already checked Cloud_Connector_Manage_Settings, and the only
 * permission set touched is the app's own org-owned one (never a packaged or customer permission set).
 */
public with sharing class StorageAccessPermission {
    public static final String PERMISSION_SET_NAME = 'Cloud_Connector_Storage_Access';

    @TestVisible
    private static String permissionSetName = PERMISSION_SET_NAME;
    @TestVisible
    private static String permissionSetLabel = 'Cloud Connector Storage Access';

    public static void grant(Set<Id> principalIds, Id assigneeId) {
        Id permissionSetId = ensurePermissionSet();

        // Duplicate grants fail on their own and are only logged (partial insert).
        List<SetupEntityAccess> grants = new List<SetupEntityAccess>();
        for (Id principalId : principalIds) {
            if (principalId != null) {
                grants.add(new SetupEntityAccess(ParentId = permissionSetId, SetupEntityId = principalId));
            }
        }
        logFailures(Database.insert(grants, false));

        if (
            assigneeId != null &&
            [
                SELECT COUNT()
                FROM PermissionSetAssignment
                WHERE PermissionSetId = :permissionSetId AND AssigneeId = :assigneeId
            ] == 0
        ) {
            logFailures(
                Database.insert(
                    new List<PermissionSetAssignment>{
                        new PermissionSetAssignment(PermissionSetId = permissionSetId, AssigneeId = assigneeId)
                    },
                    false
                )
            );
        }
    }

    private static Id ensurePermissionSet() {
        List<PermissionSet> existing = [
            SELECT Id
            FROM PermissionSet
            // Org-owned in subscriber orgs; in the packaging org everything created gets the namespace.
            WHERE Name = :permissionSetName AND (NamespacePrefix = NULL OR NamespacePrefix = :ownNamespace())
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return existing[0].Id;
        }
        PermissionSet permissionSet = new PermissionSet(
            Name = permissionSetName,
            Label = permissionSetLabel,
            Description = 'Created by the Cloud Connector app. Lets users who upload files use the connected storage accounts. Assign to everyone who attaches files to configured objects.'
        );
        Database.insert(permissionSet, AccessLevel.SYSTEM_MODE);
        return permissionSet.Id;
    }

    private static String ownNamespace() {
        return PackageNamespace.prefix().removeEnd('__');
    }

    private static void logFailures(List<Database.SaveResult> results) {
        for (Database.SaveResult result : results) {
            if (!result.isSuccess()) {
                System.debug(
                    LoggingLevel.ERROR,
                    'Cloud Connector access grant failed: ' + result.getErrors()[0].getMessage()
                );
            }
        }
    }
}
