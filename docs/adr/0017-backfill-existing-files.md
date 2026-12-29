# ADR-0017: Backfill files that already exist

Date: 2026-12-29 · Status: Accepted · Roadmap slice 7

## Context

Only files attached after an object is configured are moved. Most of the storage an org wants back is in files
that were already there. A backfill is riskier than the live flow: it deletes many old files in one go, and old
files are more likely to have earlier versions, public links or several linked records.

`FileTransferService.transfer` already moves one file safely (ADR-0006), so the backfill reuses it. This ADR covers
finding the files, running at volume, and the extra safety rules.

## Decision

### 1. An admin estimates first, then starts

On the Settings tab, each active object gets a **Move existing files** action with two steps:

1. **Estimate:** scans and counts, changes nothing. Shows files and MB that can move, and how many are left out
   and why.
2. **Move:** scans again, queues the eligible files and moves them. Optional **maximum number of files**, so an
   admin can try 50 before moving everything.

The confirmation states what will happen under the current settings: whether Salesforce files are deleted
(`Delete_After_Verify__c`), and whether every moved file gets an "anyone with the link" URL
(`Share_With_Link__c`). Years of old files becoming link-accessible must be a conscious choice.

Both steps need `Cloud_Connector_Manage_Settings`. One run at a time per org. Moving requires `Active__c`.

### 2. Two batch jobs

| Job                 | Iterates over                           | Scope | Does                                                                 |
| ------------------- | --------------------------------------- | ----- | -------------------------------------------------------------------- |
| `BackfillScanBatch` | Records of the object                   | 100   | Finds linked files, applies the rules, counts; in Move, creates rows |
| `BackfillMoveBatch` | The run's `Queued` `Cloud_File__c` rows | 1     | Calls `FileTransferService.transfer`; one file per transaction       |

- The scan iterates over parent records because SOQL on `ContentDocumentLink` must filter by document or linked
  record.
- The mover is a batch, not a `FileTransferQueueable` chain: chains stop at depth 5 in Developer and trial orgs.

### 3. New status `Queued`

Backfill rows start as `Queued`, not `Pending`. The hourly retry job picks up `Pending` rows older than 15 minutes,
so it would move the same files at the same time as the backfill and leave duplicate copies in the cloud.
`transfer` accepts `Queued`. A file that fails becomes `Failed` and follows the normal retry rules.

### 4. Rules shared with the live flow

A new class, `FileMoveRules`, decides in bulk whether files can move. The scan uses it to count, and `transfer` checks
again just before moving, because files can change in between. Keeping it only in the backfill would not be
enough: the Retry button could still move a file the backfill had left out.

| Rule                                          | Today                                | New              |
| --------------------------------------------- | ------------------------------------ | ---------------- |
| Larger than the size cap                      | Skipped                              | Same             |
| Linked to another record or a library         | Skipped                              | Same             |
| Salesforce note                               | Ignored by the trigger               | Also in the scan |
| **More than one version**                     | Latest moved, **older ones deleted** | Skipped          |
| **Has a public link** (`ContentDistribution`) | Moved, and the public link breaks    | Skipped          |

The last two also change the live flow, on purpose.

The scan creates no rows for files it leaves out; it only counts them. A later run therefore finds them again once
the size cap is raised or shared files are supported. Files whose only row is `Skipped` are re-checked, reusing
that row. Files with any other status are left alone.

### 5. Progress, stop and failure

New object `Cloud_Backfill__c`, one row per run: object, mode, status, job Id, maximum files, files and bytes
eligible / moved / failed, count per skip reason, start and end time. The Settings tab reads it for progress.

- **Stop** sets a flag. The mover checks it before each file, so a transfer in progress always finishes. The
  remaining `Queued` rows are then deleted; their files were never touched.
- **Automatic stop** after 10 failures in a row (e.g. expired sign-in), instead of failing every file.
- If a job dies or is aborted in Setup, **Stop** does the same clean-up.

## Consequences

- Each file uses one async Apex execution, and so does each 100 records scanned. The daily org limit is shared
  with other apps, so the estimate also shows the number of executions.
- Each moved file keeps a `Cloud_File__c` row, which uses about 2 KB of data storage.
- The job runs as the admin who starts it, who needs **Cloud Connector Storage Access**, as in ADR-0016.
- New in the package: one object, one picklist value, permission set entries. They can't be removed after the
  first released version.
- The Cloud Files card must show `Queued` as waiting, without its 5-second polling.

## Spikes before building

1. **File visibility.** Can a batch in system mode see files on records owned by other users, or does the
   admin need the **Query All Files** permission? Test with files uploaded by a second user. If it's needed, the
   Estimate must check for it, or it would silently under-count.
2. **Volume.** Run about 500 small files in a dev org: time per file, Drive rate limits, and when Salesforce's
   file storage figure actually drops after the delete.

## Build order

1. `FileMoveRules` in the live transfer, with tests. Useful on its own, small pull request.
2. `Cloud_Backfill__c`, `Queued`, scan batch and Estimate.
3. Move batch, stop, automatic stop.
4. Settings tab UI and Cloud Files card change.

## Decided by the owner (2026-12-29)

1. The live flow also skips files with several versions or a public link (ADR-0006 rules 6 and 7).
2. The original upload date is kept in a new field, `Cloud_File__c.Source_Created_Date__c`, because it is lost once
   the file is deleted. It ships with build step 2.
