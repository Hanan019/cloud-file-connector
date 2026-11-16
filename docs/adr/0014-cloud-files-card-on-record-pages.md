# ADR-0014: Cloud Files card as the record-page UI for every object

Date: 2026-11-16 · Status: Accepted · Builds on ADR-0011 (any object with files)

## Context

Admins can turn on any object that supports files (ADR-0011). Its files then move, but nothing appears on
its record pages:

- The **Cloud Files related list** exists only for Lead and Contact, because `Cloud_File__c` has a lookup
  to each (`Lead__c`, `Contact__c`). Lookups can't be created at runtime, and custom objects can't have a
  lookup to any object.
- The **Cloud Files card** (`cloudFileList`: list, upload, link, preview) works on any record page, but an
  app can't place it: Lightning pages (FlexiPages) can't be changed from Apex (the Apex Metadata API only
  supports page layouts and custom metadata), and a managed package must not change subscriber pages.

## Decision

1. The **Cloud Files card is the UI for every object**. It finds files by `Parent_Record_Id__c`, so it
   works without a lookup. The Lead/Contact related list stays as an extra.
2. The app **guides** the admin to add the card:
   - After **Add object**, a sticky toast says the object's files now move and links to that object's
     Lightning Record Pages in Setup (`/lightning/setup/ObjectManager/<Object>/LightningPages/view`).
   - The Objects row menu has **Add to record page**, which opens the same Setup page.
   - The card help text and the setup guide give the steps (Edit Page → drag **Cloud Files** → Save).

## Consequences

- One manual step per object, done once by an admin in Lightning App Builder.
- The app can't tell whether a page already has the card (FlexiPages are only readable through the Tooling
  API), so the hint is shown on every add and the row action is always available.
- If Salesforce later allows packaged dynamic components on pages, revisit.
