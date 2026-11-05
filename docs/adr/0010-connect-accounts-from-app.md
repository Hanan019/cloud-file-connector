# ADR-0010: Connect storage accounts from the app

Date: 2026-11-05 · Status: Accepted · Builds on ADR-0004 and ADR-0007

## Context

After the one-time setup, an admin had to find the External Credential in Setup → Named Credentials and
click **Authenticate** on the principal, and had no way to check which Google account the app uses. Both are
the steps admins get wrong most often (expired token, wrong Google account).

## Decision

1. **Read credentials with `ConnectApi.NamedCredentials`.** `CredentialService.describe` calls
   `getNamedCredential(<Named_Credential__c>)`, then `getExternalCredential` for each linked External
   Credential, and lists every principal with its type and status (`Configured` / `NotConfigured`).
   The Settings tab shows them in a "Storage accounts" table. Errors (missing credential, no access) come back
   as text in the result, never as an exception, so the rest of the page still works.
2. **Connect / Reconnect.** For OAuth External Credentials the row button calls
   `getOAuthCredentialAuthUrl` with the principal and a `returnUrl` to the Settings tab
   (`/lightning/n/[<namespace>__]Cloud_Connector_Settings`, built at runtime). The browser opens the URL in the
   same tab, the admin signs in with the provider and lands back on Settings, where the status shows
   Configured. Non-OAuth principals have no button.
3. **Test connection.** `IStorageProvider.getAccount()` returns a provider-neutral `StorageAccount`
   (email, name, used and total bytes). Google Drive calls `drive/v3/about`. The tab shows
   "Connected as … Storage used: … of …" or the provider error.
4. **Gateway interface for tests.** ConnectApi isn't available in data-isolated tests and its output classes
   can only be built inside tests. `ICredentialGateway` wraps the three calls; `ConnectApiCredentialGateway`
   passes through, `FakeCredentialGateway` (test only) returns built objects.
5. **Permission gate.** Getting a sign-in URL needs `Cloud_Connector_Manage_Settings` (ADR-0009). Reading the
   status and Test connection don't change anything and are open to anyone with the tab.
6. **Core stays provider-agnostic.** `CredentialService` only knows Salesforce credentials. Google-specific
   code is limited to `GoogleDriveProvider.getAccount`.

## Consequences

- The **Auth Provider** (client id and secret) is still created once per org in Setup, and the External
  Credential, Named Credential and principal access permission set are still per-org (`unpackaged/`,
  ADR-0004). The app replaces only the "Authenticate" click and adds a test.
- Signing in needs principal access to the External Credential (permission set `Cloud_Connector_Admin`)
  in addition to `Cloud_File_Connector_Admin`.
