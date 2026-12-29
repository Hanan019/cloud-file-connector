# Security review notes

Scanner: Salesforce Code Analyzer 5, `--rule-selector AppExchange --rule-selector Recommended`, on `force-app`.
Last run 2026-11-16: no severity 1–2 security findings left. The remaining ones are explained here.

## Design

- **Sharing and CRUD/FLS.** UI controllers and services are `with sharing`; user-facing queries use
  `WITH USER_MODE` and DML from the UI uses `AccessLevel.USER_MODE`. Every admin change also checks the custom
  permission `Cloud_Connector_Manage_Settings`.
- **System mode, on purpose and stated in code** (`WITH SYSTEM_MODE` / `AccessLevel.SYSTEM_MODE`):
  - `FileTransferService`, `ContentDocumentLinkTriggerHandler`: the transfer job must read and delete files
    any user attached, and users attaching files don't need access to `Cloud_File__c`.
  - `FileMoveRules`: versions, links and public links the running user can't see must still stop a delete.
  - `BackfillService` and its jobs: must find and move every user's files. Starting and stopping check the manage
    permission first; admins only have read access to `Cloud_Backfill__c`.
  - `StorageAccessPermission`: adds credential principals to the app's own org-owned permission set, only
    after the manage-permission check.
  - `FileRetryService`: the hourly job must see every user's files; the Retry button first checks in user mode
    that the user can read the file, then resets it (users only read `Cloud_File__c`).
  - `StorageAccountService.matchingAuthProviders`: reads Auth Provider names only (needs View Setup otherwise).
- **Secrets.** None in the package. The OAuth client secret lives in the org's Auth Provider; tokens are stored
  by Salesforce in the External Credential principal. Callouts use `callout:` Named Credentials.
- **Never delete unverified files.** A Salesforce file is deleted only after size and MD5 match the upload.
- **Dynamic SOQL.** Three queries, all values bound. Backfill scan: the object name comes from describe and is escaped. Record name for the folder: object and field names come from
  describe and are escaped. Public links (`FileMoveRules`): constant text, dynamic only because the feature can be
  off in an org.
- **Sharing outside Salesforce.** "Share with view-only link" is a setting (default on) and documented.

## Remaining scanner findings (false positives)

| Finding                                                                                                    | Why it is not an issue                                                                                   |
| ---------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| ProtectSensitiveData: `Named_Credential__c`, `External_Credential__c`, `Auth_Provider__c`, `Folder_Key__c` | These hold API **names** of setup items and a cache key, never tokens or secrets.                        |
| AvoidHardcodingId in `FakeCredentialGateway`                                                               | Test-only fake Id for an object tests can't create.                                                      |
| `process.nextTick` in Jest tests                                                                           | Jest tests run in Node and are not part of the package (`.forceignore`).                                 |
| Flow engine not instantiated                                                                               | The scanner needs Python for flows; the app has no flows.                                                |
| Complexity, parameter count, ApexDoc, RunAs in tests (low severity)                                        | Code quality hints, not security issues. Long parameter lists are AuraEnabled endpoints (one per field). |
