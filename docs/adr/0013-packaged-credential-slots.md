# ADR-0013: Packaged credential slots instead of creating credentials at runtime

Date: 2026-11-16 · Status: Accepted · Changes ADR-0011 decision 2 (who creates the credentials)

## Context

ADR-0011 let "Add account" create each account's External + Named Credential with
`ConnectApi.NamedCredentials.createExternalCredential` / `createNamedCredential`. In the dev org the second
account failed every callout with "Callout blocked for named credential. Be sure the Enabled for Callouts
setting is enabled".

- Named Credentials have a **callout status** (Setup: "Enabled for Callouts"; Metadata API `calloutStatus`).
- `ConnectApi.NamedCredentialInput` in Apex has no field for it (compile error "Variable does not exist:
  calloutStatus", verified at the org's latest API version). The output object shows it.
- Credentials created from Apex therefore always start **Disabled**. Only an admin in Setup, the Metadata
  API or the REST Connect API can enable them. Calling our own org's API from Apex needs an API-enabled
  session, which Lightning requests don't have and security review rejects.

## Decision

1. **The package ships the credentials.** `force-app/main/core/` contains three slots, one per allowed
   account (`StorageAccountService.MAX_ACCOUNTS`):
   - `CFC_Storage_<n>`: Named Credential, `calloutStatus` **Enabled**, placeholder URL
     `https://cloud-connector.invalid` (`CredentialService.SLOT_URL`).
   - `CFC_Storage_<n>_EC`: External Credential, protocol **Custom**, one named principal `IntegrationUser`.

   OAuth External Credentials must reference an Auth Provider, and the Auth Provider (it holds the OAuth
   client secret) is per org and never packaged (ADR-0007). So the slots ship as Custom and are switched to
   OAuth at runtime.

2. **Add account claims a slot.** `prepareAccount` takes the first slot no account record uses and calls
   `CredentialService.configureSlot`: `updateExternalCredential` (OAuth, org Auth Provider, provider scope)
   and `updateNamedCredential` (provider callout URL, account label). Callouts stay enabled: an update
   doesn't change the callout status (verified live). The principal Id doesn't change on update, so access
   grants in **Cloud Connector Storage Access** survive.

3. **Remove releases the slot.** `releaseAccountCredentials` (step 2 of Remove, also used to undo a failed
   Add) calls `CredentialService.releaseSlot`: removes stored tokens, sets the External Credential back to
   Custom without parameters and the Named Credential back to the placeholder URL and "Cloud Connector
   storage slot <n>" label. Nothing is created or deleted at runtime any more.

4. **Namespace-aware names.** Slot API names are `PackageNamespace.prefix() + 'CFC_Storage_' + n`, so the
   installed package uses `ns__CFC_Storage_<n>`. Only those names are accepted by register/release.

5. Slots are provider-neutral (placeholder URL, Custom protocol); the provider's URL and scope still come
   from `StorageProviderFactory.credentialTemplate()` (rule 8).

6. **Auth Provider per account, chosen from a list.** The Auth Provider was a free-text API name in the
   global settings (`Cloud_Connector_Setting__mdt.Auth_Provider__c`, removed; not released). Typos only
   showed up at Connect, and one org-wide value can't serve two providers (Google and Microsoft). Now the
   Add account dialog lists the org's Auth Providers whose `ProviderType` fits the storage provider
   (`StorageCredentialTemplate.authProviderTypes`, Google Drive: `OpenIdConnect`, `Google`), preselects
   the one the newest account of that provider uses (or the only match), and the server accepts only a
   listed value. It is saved in `Cloud_Storage_Account__c.Auth_Provider__c`.

## Verified live (MySDO, 2026-11-16)

- Deploying an OAuth External Credential without an Auth Provider is rejected ("must have either an
  AuthProvider parameter or an ExternalAuthIdentityProvider parameter"); Custom deploys.
- Fresh slot → `prepareAccount` → OAuth, callouts Enabled, Google URL → register → remove → release →
  Custom, callouts Enabled, slot label. Release then re-claim works with an existing access grant.
- One-off: the dev org's slot 1 was overwritten by the deploy while it held a previously signed-in OAuth
  credential; the first Custom → OAuth update from Apex then failed with a generic ConnectApi error, while
  the same change through the REST Connect API succeeded, and Apex updates worked from then on. Only orgs
  that had app-created `CFC_Storage_<n>` credentials before this ADR (dev orgs) can hit this.

## Consequences

- Installing orgs get three ready slots; no credential is created or deleted at runtime and callouts work
  without any Setup step.
- Still to verify when the first package version is installed (can't be tested unpackaged): that
  `updateExternalCredential` / `updateNamedCredential` may change **managed** credentials in a subscriber
  org, and that the namespaced names resolve in ConnectApi and in `callout:`. If not, fall back to option C
  of the discussion (the app links the admin to Setup to enable callouts on app-created credentials).
- Raising the account limit means adding slot metadata in a new package version.
- Records created before this ADR keep `Managed_By_App__c = false` for hand-made credentials (e.g.
  `Google_Drive`); those are never claimed or released.
