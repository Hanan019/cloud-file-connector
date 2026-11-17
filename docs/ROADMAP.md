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
| 7   | Bulk/backfill: move files that already exist                                                              | Batch job for existing Lead/Contact files                                                                            |
| 8   | Packaging: namespace, Dev Hub, first beta 2GP version                                                     | Installs into a clean org                                                                                            |
| 9   | SharePoint provider                                                                                       | Same flow works with `Provider__c = SharePoint`                                                                      |

## Open questions

1. ~~**Preview access.**~~ Decided 2026-11-05: view-only "anyone with the link", switchable (ADR-0008).
2. **Files > 10 MB.** Leave in Salesforce (current plan), or add an external worker later?
3. **Lead conversion.** When a Lead converts, should its Drive folder move/re-link to the new Contact?
4. **Namespace** for the managed package (needs a Dev Hub — current `MyDevOrg` Dev Hub session is expired).
   Owner steps: `docs/PACKAGING.md`.
