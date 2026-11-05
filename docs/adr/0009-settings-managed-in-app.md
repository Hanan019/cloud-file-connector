# ADR-0009: Settings stay in custom metadata and are edited in the app

Date: 2026-11-05 · Status: Accepted

## Context

Admins changed `Cloud_Connector_Setting__mdt` "Default" in Setup → Custom Metadata Types. That works but is
hard to find, has no validation (for example a delay of 60 minutes or an unsupported object) and mixes
our switches with every other custom metadata type. The managed package needs a settings page of its own.

## Decision

1. **Keep custom metadata.** Settings stay in `Cloud_Connector_Setting__mdt` "Default". The transfer job,
   trigger and tests keep reading it through `CloudConnectorSettings`; nothing in the core changes.
2. **Settings tab.** The Lightning app `Cloud_Connector` has a Settings tab with the `cloudConnectorSettings`
   LWC. `CloudConnectorAdminController` → `ConnectorSettingsService` reads, validates (ranges, supported
   objects, provider with an adapter, Named Credential exists) and saves.
3. **Save through the Apex Metadata API.** `MetadataSettingsDeployer` builds a `Metadata.CustomMetadata`
   record and calls `Metadata.Operations.enqueueDeployment`. It sits behind `ISettingsDeployer` because Apex
   tests can't enqueue deployments; tests use `FakeSettingsDeployer`. Type and field names come from
   describe, so a package namespace is added automatically.
4. **Read-back polling.** The deployment is asynchronous. After Save the tab reads the settings again every
   2 s (at most 15 times) until they match what was sent, then shows "Saved". If they don't match in time it
   shows a warning that points to Setup → Deployment Status. The callback only logs failures.
5. **Permission gate.** Saving (and connecting accounts, ADR-0010) needs the packaged custom permission
   `Cloud_Connector_Manage_Settings`, granted by the `Cloud_File_Connector_Admin` permission set. Everyone
   else sees the tab read-only. The check is in Apex (`FeatureManagement.checkPermission`), not only in the UI.

## Why not custom settings

- Custom settings values are data: they don't move with change sets or packages and every org starts empty.
  Custom metadata records ship with the package as defaults and deploy between orgs.
- The core already reads custom metadata (cached per transaction, no SOQL limit).
- Custom settings can be written with plain DML, which is simpler, but two stores for the same switches
  would drift. One store, written through the Metadata API, is the trade-off we accept.

## Consequences

- **Subscriber orgs:** Apex in a managed package that is not yet security-reviewed can only deploy metadata
  when the org enables Setup → Apex Settings → **"Deploy Metadata from Non-Certified Package Versions via
  Apex"**. Until the package passes security review, the install guide must tell admins to turn it on.
  Without it, Save fails and the warning appears; Setup → Custom Metadata Types still works.
- A save takes a few seconds and shows in Setup → Deployment Status.
- Two admins saving at once: the last deployment wins. Acceptable for a settings page used rarely.
- `Cloud_Connector_Setting__mdt` fields must stay `SubscriberControlled` so subscriber orgs can save them.
