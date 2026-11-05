/**
 * Storage accounts for the Cloud Connector app (ADR-0011): list with sign-in status, add (creates the
 * credentials, no Setup work), connect, disconnect, test and remove. Up to MAX_ACCOUNTS per org.
 * Changes need the Cloud_Connector_Manage_Settings custom permission.
 */
public with sharing class StorageAccountService {
    public static final Integer MAX_ACCOUNTS = 3;
    @TestVisible
    private static final String CREDENTIAL_PREFIX = 'CFC_Storage_';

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

    /** Credentials prepared by step 1 of "Add account". */
    public class CredentialSetup {
        @AuraEnabled
        public String namedCredential;
        @AuraEnabled
        public String externalCredential;
    }

    /**
     * Step 1 of "Add account": validates, creates the External + Named Credential and grants principal
     * access. Setup objects only: Salesforce doesn't allow them in the same transaction as the account
     * record (mixed DML), so the UI calls registerAccount() next, in its own transaction (ADR-0011).
     */
    public static CredentialSetup prepareAccount(String name, String provider, String rootFolderId) {
        ConnectorSettingsService.requireManage();
        List<String> errors = validationErrors(name, provider, rootFolderId);
        String authProvider = CloudConnectorSettings.get().Auth_Provider__c;
        if (String.isBlank(authProvider)) {
            errors.add(System.Label.CFC_Error_Auth_Provider);
        }
        throwIfAny(errors);

        String namedCredential = nextCredentialName();
        String externalCredential = namedCredential + '_EC';
        Id principalId = CredentialService.createCredentials(
            namedCredential,
            externalCredential,
            'Cloud Connector ' + name.trim(),
            StorageProviderFactory.credentialTemplate(provider),
            authProvider.trim()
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
     * Only app-named credentials that exist and aren't registered yet are accepted.
     */
    public static Id registerAccount(String name, String provider, String rootFolderId, String namedCredential) {
        ConnectorSettingsService.requireManage();
        // Same checks as step 1: the API can be called directly, or twice from two tabs.
        throwIfAny(validationErrors(name, provider, rootFolderId));
        Boolean appNamed = namedCredential != null && namedCredential.startsWith(CREDENTIAL_PREFIX);
        Boolean registered =
            [
                SELECT COUNT()
                FROM Cloud_Storage_Account__c
                WHERE Named_Credential__c = :namedCredential
                WITH SYSTEM_MODE
            ] > 0;
        if (!appNamed || registered || !CredentialService.exists(namedCredential)) {
            throw new AccountException(System.Label.CFC_Error_Account_Required);
        }
        Cloud_Storage_Account__c account = new Cloud_Storage_Account__c(
            Name = name.trim(),
            Provider__c = provider,
            Root_Folder_Id__c = String.isBlank(rootFolderId) ? null : rootFolderId.trim(),
            Named_Credential__c = namedCredential,
            External_Credential__c = namedCredential + '_EC',
            Principal_Name__c = CredentialService.PRINCIPAL_NAME,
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
     * Step 1 of "Remove": deletes the account record (blocked while objects use it). Returns the Named
     * Credential to clean up in step 2, or null when the app didn't create the credentials.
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
     * Step 2 of "Remove" (own transaction, setup objects only): deletes the credentials of an
     * app-created account that no account record uses any more.
     */
    public static void deleteAccountCredentials(String namedCredential) {
        ConnectorSettingsService.requireManage();
        Boolean appNamed = namedCredential != null && namedCredential.startsWith(CREDENTIAL_PREFIX);
        Boolean stillUsed =
            [
                SELECT COUNT()
                FROM Cloud_Storage_Account__c
                WHERE Named_Credential__c = :namedCredential
                WITH SYSTEM_MODE
            ] > 0;
        if (!appNamed || stillUsed) {
            throw new AccountException(System.Label.CFC_Error_Account_Required);
        }
        CredentialService.deleteCredentials(namedCredential, namedCredential + '_EC');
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

    /** Name, provider, root folder and the account limit. */
    private static List<String> validationErrors(String name, String provider, String rootFolderId) {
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

    /** First free "CFC_Storage_<n>" that neither an account record nor an existing credential uses. */
    private static String nextCredentialName() {
        Set<String> used = new Set<String>();
        for (Cloud_Storage_Account__c account : [
            SELECT Named_Credential__c
            FROM Cloud_Storage_Account__c
            WITH SYSTEM_MODE
        ]) {
            used.add(account.Named_Credential__c);
        }
        for (Integer i = 1; i <= MAX_ACCOUNTS * 3; i++) {
            String candidate = CREDENTIAL_PREFIX + i;
            if (!used.contains(candidate) && !CredentialService.exists(candidate)) {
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
