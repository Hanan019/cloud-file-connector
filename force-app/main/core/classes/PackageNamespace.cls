/**
 * The managed package namespace as an API-name prefix ("ns__"), or "" in an unpackaged org. Needed for
 * names Salesforce resolves at runtime, such as Named Credentials and tabs.
 */
public with sharing class PackageNamespace {
    public static String prefix() {
        return prefixOf(PackageNamespace.class.getName());
    }

    @TestVisible
    private static String prefixOf(String qualifiedClassName) {
        return qualifiedClassName.contains('.') ? qualifiedClassName.substringBefore('.') + '__' : '';
    }
}
