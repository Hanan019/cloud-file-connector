/**
 * Gives users access to the sign-in (External Credential principal) of storage accounts the app creates.
 *
 * The transfer job runs as the user who uploaded the file, so uploaders need principal access. A packaged
 * permission set can't be edited in a subscriber org, so the app keeps an org-owned permission set
 * "Cloud Connector Storage Access" and adds each new principal to it (ADR-0011).
 *
 * Setup objects only, so it runs in the same transaction as the credential creation (step 1 of Add account).
 */
public with sharing class StorageAccessPermission {
    public static final String PERMISSION_SET_NAME = 'Cloud_Connector_Storage_Access';

    public static void grant(Set<Id> principalIds, Id assigneeId) {
        Id permissionSetId = ensurePermissionSet();

        Set<Id> alreadyGranted = new Set<Id>();
        for (SetupEntityAccess access : [
            SELECT SetupEntityId
            FROM SetupEntityAccess
            WHERE ParentId = :permissionSetId AND SetupEntityId IN :principalIds
        ]) {
            alreadyGranted.add(access.SetupEntityId);
        }
        List<SetupEntityAccess> grants = new List<SetupEntityAccess>();
        for (Id principalId : principalIds) {
            if (principalId != null && !alreadyGranted.contains(principalId)) {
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
        List<PermissionSet> existing = [SELECT Id FROM PermissionSet WHERE Name = :PERMISSION_SET_NAME LIMIT 1];
        if (!existing.isEmpty()) {
            return existing[0].Id;
        }
        PermissionSet permissionSet = new PermissionSet(
            Name = PERMISSION_SET_NAME,
            Label = 'Cloud Connector Storage Access',
            Description = 'Created by the Cloud Connector app. Lets users who upload files use the connected storage accounts. Assign to everyone who attaches files to configured objects.'
        );
        insert permissionSet;
        return permissionSet.Id;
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
