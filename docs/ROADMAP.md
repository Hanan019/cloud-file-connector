# Roadmap

Each slice is small, deployable to MySDO and tested before the next one starts.

| #   | Slice                                                                                            | Done when                                                               |
| --- | ------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------- |
| 0   | Project setup, Google auth working                                                               | Smoke test returns 200 ✅ (2026-11-05)                                  |
| 1   | Data model: `Cloud_File__c`, `Cloud_Folder__c`, `Cloud_Connector_Setting__mdt`, permission sets  | Deployed to MySDO ✅ (2026-11-05)                                       |
| 2   | Provider port + `GoogleDriveProvider` (ensureFolder, upload, getFile, delete) with callout mocks | Tests ≥ 90%; manual upload of a test file to Drive works                |
| 3   | `FileTransferService` + `FileTransferQueueable` (upload → verify → delete → record)              | A test file on a Lead ends up in Drive and is gone from Salesforce      |
| 4   | `ContentDocumentLink` trigger + delayed enqueue                                                  | Attaching a file to a Lead/Contact moves it automatically after ≥ 2 min |
| 5   | `cloudFileList` LWC with link + preview on Lead/Contact pages                                    | Users see and preview moved files                                       |
| 6   | Retry job, error handling, admin notification                                                    | Failed transfers retry up to `Max_Attempts__c`                          |
| 7   | Bulk/backfill: move files that already exist                                                     | Batch job for existing Lead/Contact files                               |
| 8   | Packaging: namespace, Dev Hub, first beta 2GP version                                            | Installs into a clean org                                               |
| 9   | SharePoint provider                                                                              | Same flow works with `Provider__c = SharePoint`                         |

## Open questions

1. **Preview access.** With `drive.file` the integration Gmail owns the files. For Salesforce users to
   preview them, Drive must share them (anyone with link, a Google domain, or per user). Which one?
2. **Files > 10 MB.** Leave in Salesforce (current plan), or add an external worker later?
3. **Lead conversion.** When a Lead converts, should its Drive folder move/re-link to the new Contact?
4. **Namespace** for the managed package (needs a Dev Hub — current `MyDevOrg` Dev Hub session is expired).
