@IsTest
private class PackageNamespaceTest {
    @IsTest
    static void prefixIsEmptyWithoutNamespace() {
        Assert.areEqual('', PackageNamespace.prefix(), 'Unpackaged dev org');
    }

    @IsTest
    static void prefixUsesTheNamespaceOfAQualifiedName() {
        Assert.areEqual('cfc__', PackageNamespace.prefixOf('cfc.PackageNamespace'));
        Assert.areEqual('', PackageNamespace.prefixOf('PackageNamespace'));
    }
}
