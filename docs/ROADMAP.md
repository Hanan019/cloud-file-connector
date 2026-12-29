# Roadmap

Each slice is small, deployable to MySDO and tested before the next one starts.

| #   | Slice                                                                                                     | Done when                                                                                                            |
| --- | --------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| 0   | Project setup, Google auth working                                                                        | Smoke test returns 200 ✅ (2026-11-05)                                                                               |
| 1   | Data model: `Cloud_File__c`, `Cloud_Folder__c`, `Cloud_Connector_Setting__mdt`, permission sets           | Deployed to MySDO ✅ (2026-11-05)                                                                                    |
| 2   | Provider port + `GoogleDriveProvider` (ensureFolder, upload, getFile, delete) with callout mocks          | Tests 100%; manual upload to Drive verified ✅ (2026-11-05)                                                          |
| 3   | `FileTransferService` + `FileTransferQueueable` (upload → verify → delete → record)                       | Lead file moved to Drive and deleted from Salesforce ✅ (2026-11-05)                                                 |
| 4   | `ContentDocumentLink` trigger + immediate enqueue + link sharing for previews (ADR-0008)                  | Contact file moved in ~10 s, link opens without sign-in ✅ (2026-11-05)                                              |
| 5   | `cloudFileList` LWC with upload, link + preview on Lead/Contact pages                                     | Built + tests ✅; on MySDO "Lead - Default" page, awaiting owner UI test                                             |
| 5a  | Cloud Connector admin app: Settings tab (save via Metadata API), connect + test accounts                  | Live in MySDO ✅; Jest green; Apex tests reviewed, CI run pending (PR #6)                                            |
| 5b  | Multiple storage accounts (≤ 3) created in the app, any object, per-object account, disconnect (ADR-0011) | Live in MySDO ✅ (add/register/remove, routing, transfer); Apex + Jest green; UI test pending                        |
| 6   | Retry job, error handling, admin notification                                                             | Failed transfers retry up to `Max_Attempts__c`. Done: hourly job + Retry button (ADR-0016); admin notification later |
| 7   | Bulk/backfill: move files that already exist                                                              | Existing files of any configured object can be estimated, then moved. Design proposed (ADR-0017)                     |
| 8   | Packaging: 1GP managed package, namespace `StrgCon` (ADR-0015)                                            | Installs into a clean org. Done: beta 1.0 uploaded (2026-11-17); clean-org install not recorded yet                  |
| 9   | SharePoint provider                                                                                       | Same flow works with `Provider__c = SharePoint`                                                                      |

## Next version (proposed order)

| Step | Work                                                           | Why here                                                                           |
| ---- | -------------------------------------------------------------- | ---------------------------------------------------------------------------------- |
| 1    | P4, safe half: skip files with older versions or a public link | Stops losing older versions today; must be in place before any backfill            |
| 2    | Slice 7: backfill (ADR-0017)                                   | Biggest storage saving                                                             |
| 3    | P1: raise the size cap to 20 MB (done)                         | Small once the callout limit is confirmed; a new backfill run picks up these files |
| 4    | P3: files linked to several records                            | Same: a new backfill run picks them up                                             |
| 5    | P2: files up to 100 MB                                         | Largest unknown; if its spike fails it needs an external worker and moves out      |

The other half of P4 (moving every version) stays parked.

## Use cases for the next version

Raised by LinkedIn readers (2026-12-10). P1 and P2 each start with a short spike; P3 needs a decision on libraries.

| #   | Use case                        | Today                                                                                   | Idea for a next build                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| --- | ------------------------------- | --------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| P1  | Files up to 20 MB in one run    | **Done 2026-12-29** (ADR-0003): 20 MB ceiling, 10 MB in orgs with the older Apex limits | One callout request can hold 25,000,000 bytes, so anything larger needs P2.                                                                                                                                                                                                                                                                                                                                                                                                                   |
| P2  | Files up to 100 MB              | Skipped, stay in Salesforce                                                             | No single transaction can hold 100 MB, so move it in chunks: a Drive resumable upload with one chunk (a multiple of 256 KB) per chained Queueable run, then verify size + MD5 of the finished file as today. **Spike:** (a) Apex can't read part of `VersionData`; test a ranged read through the org's own REST API. (b) Check whether the resumable session URL can go through the Named Credential as a relative path (ADR-0005 assumed not). If (a) fails, this needs an external worker. |
| P3  | Files linked to several records | Skipped (ADR-0006 rule 4)                                                               | Move once, then create a `Cloud_File__c` for every linked record that points to the same cloud copy, and only then delete. Libraries need a decision: skip or move.                                                                                                                                                                                                                                                                                                                           |
| P4  | Files with older versions       | Latest version moved; deleting the document removes the older versions too              | A setting: skip files with more than one version (cheap, safe default), or upload every version with a version suffix and verify each one.                                                                                                                                                                                                                                                                                                                                                    |

## Open questions

1. ~~**Preview access.**~~ Decided 2026-11-05: view-only "anyone with the link", switchable (ADR-0008).
2. **Files > 20 MB.** Leave in Salesforce (current plan), or add an external worker later? See P2 above.
3. **Lead conversion.** When a Lead converts, should its Drive folder move/re-link to the new Contact?
4. ~~**Namespace** for the managed package.~~ Decided 2026-11-17: `StrgCon`, 1GP (ADR-0015, `docs/PACKAGING_1GP.md`).
