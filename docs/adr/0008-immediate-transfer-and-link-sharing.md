# ADR-0008: Immediate transfer and link sharing for previews

Date: 2026-11-05 · Status: Accepted · Resolves ROADMAP open question 1

## Context

1. The first design waited ≥ 2 minutes after upload before moving a file. Users want the file in Drive
   as soon as it is uploaded, with the link stored on the record.
2. With the `drive.file` scope the integration Google account owns every uploaded file. A Salesforce
   user clicking the link sees "You need access" unless Drive shares the file.

## Decision

1. **Move right away.** `Delay_Minutes__c` defaults to `0`. The trigger enqueues the transfer job in the
   same transaction as the upload; it starts within seconds after commit. Apex can't make callouts inside
   the save itself, so an async job is the fastest safe option. Orgs can still set 1–10 minutes.
2. **Share with link.** When `Share_With_Link__c` is on (default), after verify the provider adds a
   view-only "anyone with the link" permission (`IStorageProvider.shareWithLink`). Then:
   - `Web_Url__c` = provider viewer link (opens the preview, with download).
   - `Preview_Url__c` = embeddable preview, used by the record page component (slice 5).
3. If sharing fails, the uploaded copy is removed and the row is `Failed`. The Salesforce file stays, so a
   moved file is never left without a working link.

## Consequences

- Anyone who gets a link can view that file without signing in. Links are long random ids and are not
  searchable, but they can be forwarded. Orgs that need tighter control turn `Share_With_Link__c` off
  (and accept that only the integration account can open files) until a domain/per-user option exists.
- Google Workspace admins can block "anyone" sharing; then every transfer fails with a clear error.
- Immediate deletion affects other automation that reads new files later (for example a document
  extraction job). Such orgs should set a delay or exclude the object in `Enabled_Objects__c`.
