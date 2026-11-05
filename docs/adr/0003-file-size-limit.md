# ADR-0003: Size cap for files moved by Apex

Date: 2026-11-05 · Status: Accepted

## Context

To upload, Apex must load `ContentVersion.VersionData` into memory. Async Apex heap is 12 MB and
callout request bodies are limited to about 12 MB. Base64/multipart overhead adds more.

## Decision

Only move files up to `Cloud_Connector_Setting__mdt.Max_File_Size_MB__c` (default 10 MB).
Larger files get a `Cloud_File__c` row with `Status = Skipped` and stay in Salesforce.

## Consequences

- No heap-limit crashes.
- Large files still use Salesforce storage. If that becomes the main storage cost, consider an
  external worker (e.g. a small cloud function) that streams files — tracked as an open question.
