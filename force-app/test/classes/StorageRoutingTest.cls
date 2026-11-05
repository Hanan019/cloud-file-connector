@IsTest
private class StorageRoutingTest {
    @IsTest
    static void mapsActiveObjectsToTheirAccountIgnoringCase() {
        Cloud_Storage_Account__c account = TestDataFactory.createAccount('ROOT1');
        TestDataFactory.routeObject('Lead', account.Id);
        Cloud_Object_Setting__c contact = TestDataFactory.routeObject('Contact', account.Id);
        contact.Active__c = false;
        update contact;
        StorageRouting.reset();

        Map<String, Cloud_Storage_Account__c> routing = StorageRouting.accountsByObject();

        Assert.areEqual(new Set<String>{ 'lead' }, routing.keySet(), 'Inactive objects are left out');
        Cloud_Storage_Account__c routed = StorageRouting.accountFor('LEAD');
        Assert.areEqual(account.Id, routed.Id);
        Assert.areEqual(TestDataFactory.TEST_NAMED_CREDENTIAL, routed.Named_Credential__c);
        Assert.areEqual('ROOT1', routed.Root_Folder_Id__c);
        Assert.isNull(StorageRouting.accountFor('Contact'));
        Assert.isNull(StorageRouting.accountFor(null));
    }

    @IsTest
    static void cachesUntilReset() {
        Cloud_Storage_Account__c account = TestDataFactory.createAccount(null);
        StorageRouting.reset();
        Assert.isTrue(StorageRouting.accountsByObject().isEmpty());

        insert new Cloud_Object_Setting__c(
            Name = 'Lead',
            Object_API_Name__c = 'Lead',
            Storage_Account__c = account.Id,
            Active__c = true
        );
        Integer queries = Limits.getQueries();
        Assert.isTrue(StorageRouting.accountsByObject().isEmpty(), 'Cached for the transaction');
        Assert.areEqual(queries, Limits.getQueries(), 'No new query while cached');

        StorageRouting.reset();
        Assert.isNotNull(StorageRouting.accountFor('Lead'));
    }
}
