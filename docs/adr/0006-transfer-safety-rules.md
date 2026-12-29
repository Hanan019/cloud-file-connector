# ADR-0006: Transfer safety rules

Date: 2026-11-05 · Status: Accepted

## Context

Moving a file means deleting it from Salesforce. A wrong delete loses data, so `FileTransferService`
needs clear rules for when it is safe. Apex also forbids callouts after uncommitted DML in the same
transaction.

## Decision

1. **Callouts first, DML last.** Folder lookups, upload and verify all run before any DML. The run ends with:
   upsert folder cache → update `Cloud_File__c` → delete the `ContentDocument`.
2. **Record before delete.** If saving `Cloud_File__c` fails, the job stops and the Salesforce file stays.
   If the delete fails, the row stays `Moved` with a note in `Error_Message__c`.
3. **Verify or roll back.** If size or MD5 don't match, the uploaded copy is deleted from the provider and the
   row is `Failed`.
4. **Shared files stay.** If the file is also linked to another record or a library (anything besides the parent
   and users), it is `Skipped`. Deleting it would remove it from those places too.
5. **Chain or leave Pending.** The Queueable moves one file per run and chains itself. If chaining isn't
   possible (Developer/trial orgs cap chain depth at 5), the remaining rows stay `Pending` for the retry job
   (slice 6).
6. **Files with older versions stay** (added 2026-12-29). Only the latest version is uploaded, but deleting the
   `ContentDocument` removes all of them, so the file is `Skipped`.
7. **Files with a public link stay** (added 2026-12-29). An unexpired `ContentDistribution` link would stop
   working, so the file is `Skipped`.

Rules 4, 6 and 7 and the size cap (ADR-0003) live in `FileMoveRules`.

## Consequences

- No Salesforce file is deleted without a verified copy and a saved record.
- Shared files still use Salesforce storage. A later option could move them and re-link every record.
- Object folders are cached in `Cloud_Folder__c` with the object API name as `Record_Id__c`. Changing
  `Root_Folder_Id__c` later needs those cache rows cleared.
