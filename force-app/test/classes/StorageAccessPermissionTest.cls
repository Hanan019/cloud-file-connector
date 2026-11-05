@IsTest
private class StorageAccessPermissionTest {
    @IsTest
    static void createsPermissionSetAndAssignsItOnce() {
        StorageAccessPermission.permissionSetName = 'CFC_Test_Storage_Access';
        StorageAccessPermission.permissionSetLabel = 'CFC Test Storage Access';
        User admin = TestDataFactory.createUser('cfcacces', null);

        System.runAs(new User(Id = UserInfo.getUserId())) {
            Test.startTest();
            // A fake principal id can't be granted; the failure is logged, not thrown.
            StorageAccessPermission.grant(new Set<Id>{ FakeCredentialGateway.PRINCIPAL_ID, null }, admin.Id);
            StorageAccessPermission.grant(new Set<Id>(), admin.Id);
            Test.stopTest();
        }

        List<PermissionSet> permissionSets = [
            SELECT Id, Label
            FROM PermissionSet
            WHERE Name = 'CFC_Test_Storage_Access'
        ];
        Assert.areEqual(1, permissionSets.size(), 'Created once, then reused');
        Assert.areEqual('CFC Test Storage Access', permissionSets[0].Label);
        Assert.areEqual(
            1,
            [
                SELECT COUNT()
                FROM PermissionSetAssignment
                WHERE PermissionSetId = :permissionSets[0].Id AND AssigneeId = :admin.Id
            ],
            'Assigned once'
        );
    }

    @IsTest
    static void noAssigneeOnlyEnsuresThePermissionSet() {
        StorageAccessPermission.permissionSetName = 'CFC_Test_Storage_Access';
        StorageAccessPermission.permissionSetLabel = 'CFC Test Storage Access';
        System.runAs(new User(Id = UserInfo.getUserId())) {
            StorageAccessPermission.grant(new Set<Id>(), null);
        }
        Assert.areEqual(1, [SELECT COUNT() FROM PermissionSet WHERE Name = 'CFC_Test_Storage_Access']);
    }
}
