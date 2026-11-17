# ADR-0016: Retry failed files (hourly job and Retry button)

Date: 2026-11-17 · Status: Accepted · Roadmap slice 6

## Context

A file that fails to move (provider error, expired sign-in, network) stays `Failed` in Salesforce. Files also
stay `Pending` when the immediate job can't chain further (5 levels in Developer orgs). `Max_Attempts__c`
existed but nothing retried.

## Decision

`FileRetryService` (core):

1. **Hourly job** (`Schedulable`, minute 15): picks up to 50 `Failed` or `Pending` files with
   `Attempts__c < Max_Attempts__c` that haven't changed for 15 minutes, and sends them through the normal
   transfer queue. Does nothing while **Move files automatically** is off. An admin turns it on or off with a
   switch on the Settings tab; the switch applies right away (it schedules or aborts the job, it is not part
   of the saved settings).
2. **Retry button** on `Failed` and `Skipped` files in the Cloud Files card: resets the attempts and moves the
   file again now. The user must be able to read the file (checked in user mode); the reset itself runs in
   system mode because users only have read access to `Cloud_File__c`.

## Consequences

- Scheduled Apex runs as the admin who turned it on, so that admin needs the **Cloud Connector Storage
  Access** permission set (principal access), like any uploader.
- Retrying a `Skipped` file usually skips again unless the cause changed (e.g. an account was connected or
  the size limit raised); that is expected and harmless.
- Not done: email or bell notification to admins for files that use up their attempts (later).
