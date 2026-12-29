# ADR-0005: Two-step Google Drive upload (no multipart)

Date: 2026-11-05 · Status: Accepted

## Context

Drive's single-call `uploadType=multipart` needs one body with JSON metadata and file bytes. Apex can't
join binary Blobs, so the usual Apex trick base64-encodes the file into a text body. That adds ~33%:
a 10 MB file becomes ~13.3 MB, plus the original Blob in heap, which breaks the 12 MB async heap and
callout body limits (ADR-0003).

The resumable upload returns an absolute session URL, which can't go through the Named Credential.

## Decision

`GoogleDriveProvider.upload` makes two callouts through the Named Credential:

1. `POST /drive/v3/files` with JSON metadata (name, mimeType, parents) creates an empty file.
2. `PATCH /upload/drive/v3/files/{id}?uploadType=media` sends the raw bytes with `setBodyAsBlob`.

If step 2 fails, the provider deletes the empty file (best effort) and rethrows the upload error.

## Consequences

- The file sits in heap once, at its real size, so the size cap of ADR-0003 holds.
- Two callouts per file instead of one. That's fine with one file per Queueable run.
- A failed cleanup can leave an empty file in Drive. It never causes data loss: the Salesforce file
  is only deleted after size + MD5 verify (CLAUDE.md rule 9).
