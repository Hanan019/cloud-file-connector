@IsTest
private class PackageNamespaceTest {
    @IsTest
    static void prefixMatchesTheOrgNamespace() {
        // "" in an unpackaged dev org, "ns__" in the packaging org and when installed.
        String namespace = PackageNamespace.class.getName().substringBefore('PackageNamespace').removeEnd('.');
        Assert.areEqual(String.isBlank(namespace) ? '' : namespace + '__', PackageNamespace.prefix());
    }

    @IsTest
    static void prefixUsesTheNamespaceOfAQualifiedName() {
        Assert.areEqual('cfc__', PackageNamespace.prefixOf('cfc.PackageNamespace'));
        Assert.areEqual('', PackageNamespace.prefixOf('PackageNamespace'));
    }
}
