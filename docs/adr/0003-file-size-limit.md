# ADR-0003: Size cap for files moved by Apex

Date: 2026-11-05 · Status: Accepted, updated 2026-12-29 (20 MB)

## Context

To upload, Apex must load `ContentVersion.VersionData` into memory. Async Apex heap is 12 MB and
callout request bodies are limited to about 12 MB. Base64/multipart overhead adds more.

## Decision

Only move files up to `Cloud_Connector_Setting__mdt.Max_File_Size_MB__c` (default 10 MB).
Larger files get a `Cloud_File__c` row with `Status = Skipped` and stay in Salesforce.

## Update 2026-12-29: up to 20 MB

Winter '27 raised the async heap to 25 MB (sync to 10 MB). Measured in a Developer Edition org with real uploads to
Google Drive, each checked on size and MD5:

| Size                                      | Result                                                   |
| ----------------------------------------- | -------------------------------------------------------- |
| 9.9, 11.5, 12.5, 15, 18, 20 and 22 MB     | Uploaded and verified from a Queueable, about 3 s each   |
| 20 MB in a batch job (used by a backfill) | Uploaded and verified                                    |
| 30 MB                                     | Refused: `Exceeded max size limit of 25000000` (request) |

One callout request can hold 25,000,000 bytes, about 23.8 MB. The ceiling is **20 MB** to leave room to spare, and it is
the default for new installs. Existing installs keep the value they saved.

An org can still enforce the older limits. `FileSizeLimit` reads the heap limit of the running transaction: with the old
one the ceiling stays 10 MB, whatever the setting says. This path is unit tested only; no org with the old limits was
available.

## Consequences

- No heap-limit crashes.
- Large files still use Salesforce storage. If that becomes the main storage cost, consider an
  external worker (e.g. a small cloud function) that streams files — tracked as an open question.
- Raising the cap doesn't move files that were skipped before. A new backfill run picks them up (ADR-0017).
