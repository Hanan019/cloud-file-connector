# CLAUDE.md — Cloud File Connector

Read this first, then `docs/ARCHITECTURE.md` and `docs/ROADMAP.md`.

## What this is

A Salesforce app that moves files attached to Leads and Contacts to cloud storage (Google Drive now,
SharePoint later), verifies them (size + MD5), deletes them from Salesforce and keeps a `Cloud_File__c`
record with a link and preview. Goal: cut Salesforce file storage. It ships as a **1GP managed package** (ADR-0015, `docs/PACKAGING_1GP.md`). Several developers work on this repository: see `CONTRIBUTING.md`.

## Orgs

| Org                                               | Use                                                                               |
| ------------------------------------------------- | --------------------------------------------------------------------------------- |
| Your **default org** (`sf config get target-org`) | Each developer's own Developer Edition org. Deploy and anonymous Apex allowed.    |
| `CFC_Packaging` (owner only)                      | Packaging org (namespace `StrgCon`). Deploy only with `npm run deploy:packaging`. |
| Any other org                                     | **Never deploy or change** (client orgs, production, someone else's dev org).     |

Before deploying, check the target with `sf config get target-org`. If it isn't the developer's own dev org, stop and ask.

## Git

- Default branch `main` (protected). Work on `feature/<name>`, `fix/<name>` or `docs/<name>` branches from the latest `main`; merge via pull request with green CI and one review (`CONTRIBUTING.md`).
- Conventional commits: `feat:`, `fix:`, `test:`, `docs:`, `chore:`, `refactor:`.
- Ask the developer before pushing. Never push to or force-push `main`; never merge a pull request yourself.

## Package-ready rules (non-negotiable)

1. **No hard-coded IDs, URLs, org names or namespaces.** Global switches come from `Cloud_Connector_Setting__mdt`;
   storage accounts and per-object routing from `Cloud_Storage_Account__c` / `Cloud_Object_Setting__c` (ADR-0011).
   Callouts use `callout:<Named Credential>` with the name from config.
2. **Avoid `global`.** Use `public`. `global` is permanent once a managed version is released.
   Only `global` when a subscriber must call it, and record why in an ADR.
3. **Security:** classes `with sharing` unless they must run in system mode (the transfer job); in that case
   use `inherited sharing`/`without sharing` with a comment saying why. User-facing queries use
   `WITH USER_MODE`. DML from UI controllers uses `AccessLevel.USER_MODE`.
4. **One trigger per object**, no logic in triggers — delegate to a handler class.
5. **Bulkify everything.** No SOQL/DML/callouts in loops. Respect callout limits (100 per transaction).
6. **Tests:** ≥ 90% coverage per class, real asserts, `HttpCalloutMock` for every callout,
   no `SeeAllData=true`, data from `TestDataFactory`.
7. **UI text** in Custom Labels. LWC uses SLDS and Lightning Data Service where possible.
8. **Provider-agnostic core.** Core classes talk only to `IStorageProvider`. Nothing Google-specific
   outside `force-app/main/providers/google-drive/`.
9. **Never delete a Salesforce file unless the upload is verified** (size and MD5 match).
10. **Secrets never in source.** Auth Provider / External Credential / Named Credential live in `unpackaged/`
    as reference copies without secrets; each org sets them up in Setup (`docs/SETUP_GOOGLE_DRIVE.md`).
    The pre-commit hook (`scripts/check-secrets.js`) blocks commits that contain tokens, auth URLs or keys.
11. **Dedicated assets only.** Never reuse an OAuth client, Auth Provider, External/Named Credential or
    permission set from another integration (e.g.
    `DocumentAI_Callout`, `GoogleWorkspaceAuthProvider`). Use only this app's own assets: the packaged credential slots it claims per storage account (`CFC_Storage_<n>`, ADR-0013) and, in the dev org, `Google_Drive*` (ADR-0007).

## Folder map

```
force-app/                 → the managed package
  main/core/               → domain: objects, settings, service, queueable, trigger handler
  main/providers/<name>/   → one folder per storage provider (adapter)
  main/ui/                 → LWC + Apex controllers
  test/                    → test classes, factory, callout mocks
unpackaged/                → per-org config, NOT in the package (auth setup)
scripts/apex, scripts/soql → dev scripts (smoke test, checks)
docs/                      → architecture, roadmap, ADRs, setup guides
```

## Common commands

```
npm run deploy      # deploy force-app to your default org; keeps its settings and connected accounts
npm run test:apex   # run Apex tests in your default org
npm run smoke       # Google Drive smoke test (expect SMOKE Google_Drive 200)
npm run test:unit   # LWC Jest tests
```
