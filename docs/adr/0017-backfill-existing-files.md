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

The Settings tab has an **Existing files** card (`cloudBackfill`, admins only). The admin picks an active object, then:

1. **Estimate:** scans and counts, changes nothing. Shows files and MB that can move, and how many are left out
   and why.
2. **Move:** scans again, queues the eligible files and moves them. Optional **maximum number of files**, so an
   admin can try 50 before moving everything.

Move is offered only after an estimate of that object, and never moves more files than the estimate counted.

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
- **Three movers run side by side** (decided 2026-12-29). Salesforce runs at most five batch jobs at once, so two
  stay free for the org's other apps. All files of a record go to the same mover, because two movers would each
  create the record's folder.
- Between the two jobs, `BackfillStartQueueable` checks the storage account's sign-in and creates the object's folder.
  If that fails, the run ends as `Failed` before any file is touched.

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

- **Stop** sets a flag, which the movers check before each file. Three minutes later, when no file can still be in
  progress, `BackfillStopQueueable` aborts the jobs and deletes the remaining `Queued` rows; their files were never
  touched.
- **Automatic stop** after 10 failures in a row in one mover (e.g. expired sign-in), or when **Move files
  automatically** is turned off.
- If a job dies or is aborted in Setup, **Stop** does the same clean-up.
- **Counting never costs a file.** The movers share the run record. If one can't lock it, it keeps its counts for
  the next file instead of failing, which would roll back a file that already moved.
- `Active_Key__c` is unique, so two runs can't be active even when two admins start at the same moment.
- A `Skipped` row reused by a run that is then stopped is deleted with the other waiting rows. The file stays, and a
  later run finds it again.

## Consequences

- Each file uses one async Apex execution, and so does each 100 records scanned. The daily org limit is shared
  with other apps, so the estimate also shows the number of executions.
- Each moved file keeps a `Cloud_File__c` row, which uses about 2 KB of data storage.
- The job runs as the admin who starts it, who needs **Cloud Connector Storage Access**, as in ADR-0016.
- New in the package: one object, one picklist value, permission set entries. They can't be removed after the
  first released version.
- The Cloud Files card must show `Queued` as waiting, without its 5-second polling.

## Spikes

1. **File visibility: done (2026-12-29), Query All Files is not needed.** A `without sharing` batch using
   `WITH SYSTEM_MODE` found all 4 files another user had put on their own private Contact, read their contents and
   deleted the movable one. It also saw the older version, the public link and the link to a private group, so
   `FileMoveRules` held back the right files. Same result run as an admin without Query All Files and as a
   Standard User who can't see the Contact. Tested as an Apex test in a dev org, without the namespace.
   The scan must therefore use system mode for the record query too, or private records are missed.
2. **Volume: done (2026-12-29).** 500 text files of 40 KB on 10 Accounts, link sharing on, moved in a dev org by
   batches of scope 1. All 500 moved, verified and deleted from Salesforce; no failures, Google limit errors or
   duplicates.

   | Setup                     | Speed                                                                   |
   | ------------------------- | ----------------------------------------------------------------------- |
   | One batch alone           | About 13 files a minute (first 32 files)                                |
   | Five batches side by side | About 75 files a minute in total; no slower per file (about 3.5 s each) |

   So 10,000 small files take roughly 13 hours with one mover and 2 to 3 hours with five. Larger files take longer.
   Five is also Salesforce's limit for batch jobs running at once, shared with every other app in the org.
   **Not answered:** when the org's file storage figure drops. It never changed during the test (about 20 MB added
   and removed within 15 minutes), so the UI must not promise an immediate drop.

## Build order

1. `FileMoveRules` in the live transfer, with tests. Useful on its own, small pull request.
2. `Cloud_Backfill__c`, `Queued`, scan and estimate, move jobs, stop, automatic stop (`BackfillService`).
3. Settings tab UI and Cloud Files card change.

## Decided by the owner (2026-12-29)

1. The live flow also skips files with several versions or a public link (ADR-0006 rules 6 and 7).
2. The original upload date is kept in a new field, `Cloud_File__c.Source_Created_Date__c`, because it is lost once
   the file is deleted. It ships with build step 2.
