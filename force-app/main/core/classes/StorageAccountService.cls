/**
 * Storage accounts for the Cloud Connector app (ADR-0011): list with sign-in status, add (claims one of the
 * packaged credential slots, ADR-0013, no Setup work), connect, disconnect, test and remove. Up to MAX_ACCOUNTS per org.
 * Changes need the Cloud_Connector_Manage_Settings custom permission.
 */
public with sharing class StorageAccountService {
    public static final Integer MAX_ACCOUNTS = 3;
    /** Packaged slots: CFC_Storage_1 to CFC_Storage_<MAX_ACCOUNTS>, each with a "<name>_EC" External Credential. */
    @TestVisible
    private static final String SLOT_PREFIX = 'CFC_Storage_';
    private static final String SLOT_LABEL = 'Cloud Connector storage slot ';

    public class AccountData {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String provider;
        @AuraEnabled
        public String providerLabel;
        @AuraEnabled
        public String rootFolderId;
        @AuraEnabled
        public String email;
        @AuraEnabled
        public String namedCredential;
        @AuraEnabled
        public Boolean connected;
        @AuraEnabled
        public Boolean canConnect;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public String error;
        @AuraEnabled
        public Integer objectCount;
    }

    public static List<AccountData> listAccounts() {
        Map<String, String> providerLabels = providerLabels();
        List<AccountData> result = new List<AccountData>();
        for (Cloud_Storage_Account__c account : [
            SELECT
                Id,
                Name,
                Provider__c,
                Root_Folder_Id__c,
                Email__c,
                Named_Credential__c,
                External_Credential__c,
                Principal_Name__c,
                (SELECT Id FROM Object_Settings__r)
            FROM Cloud_Storage_Account__c
            WITH USER_MODE
            ORDER BY CreatedDate
        ]) {
            CredentialService.PrincipalStatus status = CredentialService.status(
                account.External_Credential__c,
                account.Principal_Name__c
            );
            AccountData data = new AccountData();
            data.id = account.Id;
            data.name = account.Name;
            data.provider = account.Provider__c;
            data.providerLabel = providerLabels.get(account.Provider__c);
            data.rootFolderId = account.Root_Folder_Id__c;
            data.email = account.Email__c;
            data.namedCredential = account.Named_Credential__c;
            data.connected = status.configured;
            data.canConnect = status.canConnect;
            data.status = status.status;
            data.error = status.error;
            data.objectCount = account.Object_Settings__r.size();
            result.add(data);
        }
        return result;
    }

    /** Auth Providers that can sign in to a storage provider, and the one to preselect. */
    public class AuthProviderChoice {
        @AuraEnabled
        public List<ConnectorSettingsService.Option> options = new List<ConnectorSettingsService.Option>();
        @AuraEnabled
        public String defaultValue;
    }

    /** Stands in for the AuthProvider query in tests (AuthProvider rows can't be created in Apex). */
    @TestVisible
    private static List<ConnectorSettingsService.Option> authProvidersForTest;

    /**
     * The org's Auth Providers whose type fits the storage provider (e.g. OpenID Connect or Google for
     * Google Drive). Preselects the one the newest account of that provider uses, or the only match.
     */
    public static AuthProviderChoice authProviders(String provider) {
        ConnectorSettingsService.requireManage();
        AuthProviderChoice choice = new AuthProviderChoice();
        if (!StorageProviderFactory.isSupported(provider)) {
            return choice;
        }
        choice.options = matchingAuthProviders(provider);
        Set<String> names = new Set<String>();
        for (ConnectorSettingsService.Option option : choice.options) {
            names.add(option.value);
        }
        for (Cloud_Storage_Account__c account : [
            SELECT Auth_Provider__c
            FROM Cloud_Storage_Account__c
            WHERE Provider__c = :provider AND Auth_Provider__c != NULL
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 1
        ]) {
            if (names.contains(account.Auth_Provider__c)) {
                choice.defaultValue = account.Auth_Provider__c;
            }
        }
        if (choice.defaultValue == null && choice.options.size() == 1) {
            choice.defaultValue = choice.options[0].value;
        }
        return choice;
    }

    private static List<ConnectorSettingsService.Option> matchingAuthProviders(String provider) {
        if (authProvidersForTest != null) {
            return authProvidersForTest;
        }
        Set<String> types = StorageProviderFactory.credentialTemplate(provider).authProviderTypes;
        List<ConnectorSettingsService.Option> options = new List<ConnectorSettingsService.Option>();
        for (AuthProvider authProvider : [
            SELECT DeveloperName, FriendlyName
            FROM AuthProvider
            WHERE ProviderType IN :types
            // System mode on purpose: reading Auth Providers needs "View Setup", which admins of this app may
            // lack. Only names are read, and authProviders() already requires the manage permission.
            WITH SYSTEM_MODE
            ORDER BY FriendlyName
        ]) {
            String label = authProvider.FriendlyName == authProvider.DeveloperName
                ? authProvider.DeveloperName
                : authProvider.FriendlyName + ' (' + authProvider.DeveloperName + ')';
            options.add(new ConnectorSettingsService.Option(label, authProvider.DeveloperName));
        }
        return options;
    }

    private static Boolean isMatchingAuthProvider(String provider, String authProvider) {
        if (String.isBlank(authProvider) || !StorageProviderFactory.isSupported(provider)) {
            return false;
        }
        for (ConnectorSettingsService.Option option : matchingAuthProviders(provider)) {
            if (option.value == authProvider) {
                return true;
            }
        }
        return false;
    }

    /** Credentials prepared by step 1 of "Add account". */
    public class CredentialSetup {
        @AuraEnabled
        public String namedCredential;
        @AuraEnabled
        public String externalCredential;
    }

    /**
     * Step 1 of "Add account": validates, claims a free packaged credential slot and grants principal
     * access. Setup objects only: Salesforce doesn't allow them in the same transaction as the account
     * record (mixed DML), so the UI calls registerAccount() next, in its own transaction (ADR-0011).
     */
    public static CredentialSetup prepareAccount(
        String name,
        String provider,
        String rootFolderId,
        String authProvider
    ) {
        ConnectorSettingsService.requireManage();
        throwIfAny(validationErrors(name, provider, rootFolderId, authProvider));

        String namedCredential = nextFreeSlot();
        String externalCredential = namedCredential + '_EC';
        Id principalId = CredentialService.configureSlot(
            namedCredential,
            externalCredential,
            'Cloud Connector ' + name.trim(),
            StorageProviderFactory.credentialTemplate(provider),
            authProvider
        );
        if (principalId != null) {
            StorageAccessPermission.grant(new Set<Id>{ principalId }, UserInfo.getUserId());
        }
        CredentialSetup setup = new CredentialSetup();
        setup.namedCredential = namedCredential;
        setup.externalCredential = externalCredential;
        return setup;
    }

    /**
     * Step 2 of "Add account": saves the account record for credentials from prepareAccount().
     * Only packaged slots that exist and aren't registered yet are accepted.
     */
    public static Id registerAccount(
        String name,
        String provider,
        String rootFolderId,
        String namedCredential,
        String authProvider
    ) {
        ConnectorSettingsService.requireManage();
        // Same checks as step 1: the API can be called directly, or twice from two tabs.
        throwIfAny(validationErrors(name, provider, rootFolderId, authProvider));
        Boolean registered =
            [
                SELECT COUNT()
                FROM Cloud_Storage_Account__c
                WHERE Named_Credential__c = :namedCredential
                WITH SYSTEM_MODE
            ] > 0;
        if (!isSlot(namedCredential) || registered || !CredentialService.exists(namedCredential)) {
            throw new AccountException(System.Label.CFC_Error_Account_Required);
        }
        Cloud_Storage_Account__c account = new Cloud_Storage_Account__c(
            Name = name.trim(),
            Provider__c = provider,
            Root_Folder_Id__c = String.isBlank(rootFolderId) ? null : rootFolderId.trim(),
            Named_Credential__c = namedCredential,
            External_Credential__c = namedCredential + '_EC',
            Principal_Name__c = CredentialService.PRINCIPAL_NAME,
            Auth_Provider__c = authProvider,
            Managed_By_App__c = true
        );
        Database.insert(account, AccessLevel.USER_MODE);
        StorageRouting.reset();
        return account.Id;
    }

    public static String connectUrl(Id accountId, String returnUrl) {
        ConnectorSettingsService.requireManage();
        Cloud_Storage_Account__c account = find(accountId);
        return CredentialService.connectUrl(account.External_Credential__c, account.Principal_Name__c, returnUrl);
    }

    /** Signs the account out (removes stored tokens). Files stay where they are; Connect signs in again. */
    public static void disconnect(Id accountId) {
        ConnectorSettingsService.requireManage();
        Cloud_Storage_Account__c account = find(accountId);
        CredentialService.disconnect(account.External_Credential__c, account.Principal_Name__c);
    }

    /**
     * Step 1 of "Remove": deletes the account record (blocked while objects use it). Returns the slot's
     * Named Credential to release in step 2, or null when the account doesn't use a packaged slot.
     */
    public static String removeAccount(Id accountId) {
        ConnectorSettingsService.requireManage();
        Cloud_Storage_Account__c account = find(accountId);
        if ([SELECT COUNT() FROM Cloud_Object_Setting__c WHERE Storage_Account__c = :accountId WITH SYSTEM_MODE] > 0) {
            throw new AccountException(System.Label.CFC_Error_Account_In_Use);
        }
        Database.delete(account, AccessLevel.USER_MODE);
        StorageRouting.reset();
        return account.Managed_By_App__c ? account.Named_Credential__c : null;
    }

    /**
     * Step 2 of "Remove" (own transaction, setup objects only): signs the slot out and resets it so the
     * next "Add account" can claim it. Only slots no account record uses any more. Also undoes a step 1
     * whose step 2 failed.
     */
    public static void releaseAccountCredentials(String namedCredential) {
        ConnectorSettingsService.requireManage();
        Boolean stillUsed =
            [
                SELECT COUNT()
                FROM Cloud_Storage_Account__c
                WHERE Named_Credential__c = :namedCredential
                WITH SYSTEM_MODE
            ] > 0;
        if (!isSlot(namedCredential) || stillUsed) {
            throw new AccountException(System.Label.CFC_Error_Account_Required);
        }
        CredentialService.releaseSlot(
            namedCredential,
            namedCredential + '_EC',
            SLOT_LABEL + namedCredential.substringAfterLast('_')
        );
    }

    /** Calls the provider with the account's credential; saves the signed-in email when allowed. */
    public static StorageAccount testAccount(Id accountId) {
        Cloud_Storage_Account__c account = find(accountId);
        StorageAccount result = StorageProviderFactory.create(account).getAccount();
        if (String.isNotBlank(result.email) && result.email != account.Email__c) {
            Database.update(
                new Cloud_Storage_Account__c(Id = account.Id, Email__c = result.email),
                false,
                AccessLevel.USER_MODE
            );
        }
        return result;
    }

    /** Name, provider, root folder, Auth Provider and the account limit. */
    private static List<String> validationErrors(
        String name,
        String provider,
        String rootFolderId,
        String authProvider
    ) {
        List<String> errors = new List<String>();
        if (String.isBlank(name) || name.trim().length() > 80) {
            errors.add(System.Label.CFC_Error_Account_Name);
        }
        if (!StorageProviderFactory.isSupported(provider)) {
            errors.add(System.Label.CFC_Error_Provider);
        }
        if (String.isNotBlank(rootFolderId) && rootFolderId.trim().containsWhitespace()) {
            errors.add(System.Label.CFC_Error_Root_Folder);
        }
        if (!isMatchingAuthProvider(provider, authProvider)) {
            errors.add(System.Label.CFC_Error_Auth_Provider);
        }
        if ([SELECT COUNT() FROM Cloud_Storage_Account__c WITH SYSTEM_MODE] >= MAX_ACCOUNTS) {
            errors.add(LabelFormatter.format(System.Label.CFC_Error_Max_Accounts, new List<Object>{ MAX_ACCOUNTS }));
        }
        return errors;
    }

    private static void throwIfAny(List<String> errors) {
        if (!errors.isEmpty()) {
            throw new AccountException(String.join(errors, ' '));
        }
    }

    @TestVisible
    private static Cloud_Storage_Account__c find(Id accountId) {
        List<Cloud_Storage_Account__c> accounts = [
            SELECT
                Id,
                Name,
                Provider__c,
                Root_Folder_Id__c,
                Email__c,
                Named_Credential__c,
                External_Credential__c,
                Principal_Name__c,
                Managed_By_App__c
            FROM Cloud_Storage_Account__c
            WHERE Id = :accountId
            WITH USER_MODE
        ];
        if (accounts.isEmpty()) {
            throw new AccountException(System.Label.CFC_Error_Account_Required);
        }
        return accounts[0];
    }

    /** API name of packaged slot n, with the package namespace when installed. */
    @TestVisible
    private static String slotName(Integer n) {
        return PackageNamespace.prefix() + SLOT_PREFIX + n;
    }

    private static Boolean isSlot(String namedCredential) {
        for (Integer n = 1; n <= MAX_ACCOUNTS; n++) {
            if (slotName(n) == namedCredential) {
                return true;
            }
        }
        return false;
    }

    /** First packaged slot no account record uses (a slot left claimed by a failed add is reused). */
    private static String nextFreeSlot() {
        Set<String> used = new Set<String>();
        for (Cloud_Storage_Account__c account : [
            SELECT Named_Credential__c
            FROM Cloud_Storage_Account__c
            WITH SYSTEM_MODE
        ]) {
            used.add(account.Named_Credential__c);
        }
        for (Integer n = 1; n <= MAX_ACCOUNTS; n++) {
            String candidate = slotName(n);
            if (!used.contains(candidate) && CredentialService.exists(candidate)) {
                return candidate;
            }
        }
        throw new AccountException(
            LabelFormatter.format(System.Label.CFC_Error_Max_Accounts, new List<Object>{ MAX_ACCOUNTS })
        );
    }

    @TestVisible
    private static Map<String, String> providerLabels() {
        Map<String, String> labels = new Map<String, String>();
        for (PicklistEntry entry : Cloud_Storage_Account__c.Provider__c.getDescribe().getPicklistValues()) {
            labels.put(entry.getValue(), entry.getLabel());
        }
        return labels;
    }

    public class AccountException extends Exception {
    }
}
