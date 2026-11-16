# ADR-0011: Storage accounts and per-object routing as records, managed in the app

Date: 2026-11-05 · Status: Accepted (decision 2 superseded by ADR-0013) · Changes ADR-0004 (who creates credentials) and ADR-0009 (what lives in CMDT)

## Context

Up to now one Named Credential, one root folder and a comma list of enabled objects lived in
`Cloud_Connector_Setting__mdt`. For a package that is not enough:

- Admins had to create Named and External Credentials in Setup by hand for every account.
- One org may need several storage accounts (up to 3), with each object going to a chosen account.
- Any object that supports files should be configurable, not only Lead and Contact.
- Admins need to disconnect an account without deleting its setup.

## Decision

1. **Records, not metadata, for per-org config.**
   - `Cloud_Storage_Account__c`: name, provider, Named/External Credential, principal, optional root
     folder, signed-in email, `Managed_By_App__c`. Up to `StorageAccountService.MAX_ACCOUNTS` (3).
   - `Cloud_Object_Setting__c`: `Object_API_Name__c` (unique), `Storage_Account__c` (Restrict delete),
     `Active__c`.

   Accounts and routing are per-org runtime data that admins add, change and delete. Records give normal
   CRUD, a delete constraint, reports and no async deploy. Global switches (Active, delay, size, attempts,
   delete, share) stay in CMDT (ADR-0009); the Auth Provider moved to each account (ADR-0013). `Named_Credential__c`, `Enabled_Objects__c`,
   `Root_Folder_Id__c` and `Provider__c` were removed from the CMDT (not yet released, so no upgrade path
   is needed; `scripts/apex/migrate-to-accounts.apex` converts dev orgs).

2. **The app creates the credentials** (superseded by ADR-0013: the package ships credential slots and
   the app claims one, because credentials created from Apex can't be enabled for callouts). "Add account" builds an OAuth External Credential (browser flow,
   the org's Auth Provider from `Auth_Provider__c`, the provider's scope) with one named principal, and a
   Named Credential, through `ConnectApi.NamedCredentials`. Provider specifics (callout URL, scope) come
   from `StorageProviderFactory.credentialTemplate()`, so core stays provider-agnostic. Only the Auth
   Provider (it holds the OAuth client secret) is still created once in Setup.

3. **Two transactions per change.** External/Named Credentials and permission set access are setup
   objects; `Cloud_Storage_Account__c` is not. Salesforce rejects both in one transaction (mixed DML,
   verified live). So:
   - Add: `prepareAccount` (validate, create credentials, grant access) → `registerAccount` (record).
   - Remove: `removeAccount` (record, blocked while objects use it) → `deleteAccountCredentials`.

   Step 2 only accepts packaged slots (`CFC_Storage_<n>`, ADR-0013) that exist and aren't registered, so the
   API can't be used to register or delete foreign credentials.

4. **Disconnect** removes the stored tokens of the principal (`deleteCredential`); the account and its
   routing stay, and Connect signs in again.

5. **Access for uploaders.** The transfer job runs as the uploading user, who needs principal access.
   Packaged permission sets can't be edited in subscriber orgs, so the app keeps an org-owned permission
   set **Cloud Connector Storage Access**, adds each new principal to it and assigns it to the admin who
   added the account. Admins assign it to users who attach files.

6. **Any object with files.** Candidates are `ContentDocumentLink.LinkedEntityId` reference targets that
   are queryable, creatable, updatable, deletable and either custom or in Recent Items, minus system
   objects (User, Group, libraries…) and the app's own objects. The dialog searches them.

7. **Folder cache per account.** `Cloud_Folder__c.Folder_Key__c` = `<account Id>:<object or record Id>`
   (unique). Moving an object to another account creates its folders there.

All changes need the custom permission `Cloud_Connector_Manage_Settings` (in `Cloud_File_Connector_Admin`).

## Consequences

- Installing orgs create one Auth Provider; everything else happens in the app.
- Users who attach files need **Cloud Connector Storage Access** (or principal access some other way).
  A later option: run transfers as one integration user (e.g. a platform event subscriber with a
  configured running user) so uploaders need no credential access.
- A failure between step 1 and step 2 leaves a claimed but unregistered slot; the UI releases it, and the next Add
  skips names that exist, and an admin can delete them in Setup.
- The object list can be long in orgs with many clouds installed (759 in the dev org); it is cached and
  searchable.
- Scope is set once, on the External Credential, and Connect passes a relative return path (ADR-0012).
