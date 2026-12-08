# Cloud File Connector

Moves files attached to Salesforce records (any object that supports files) to cloud storage (Google Drive now,
SharePoint later), verifies each upload, removes the copy from Salesforce and keeps a link + preview on
the record. Ships as a first-generation (1GP) managed package.

- Architecture: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- Roadmap: [docs/ROADMAP.md](docs/ROADMAP.md)
- Decisions: [docs/adr/](docs/adr/)
- Google Drive setup: [docs/SETUP_GOOGLE_DRIVE.md](docs/SETUP_GOOGLE_DRIVE.md)
- **Deploy to your org: [docs/DEPLOY.md](docs/DEPLOY.md)**
- **Contributing (branches, PRs, CI): [CONTRIBUTING.md](CONTRIBUTING.md)**
- Packaging (1GP managed): [docs/PACKAGING_1GP.md](docs/PACKAGING_1GP.md)
- Coding rules: [CLAUDE.md](CLAUDE.md)

## Quick start

```bash
npm install
sf org login web --alias my-dev --set-default   # your own Developer Edition org
npm run smoke                           # expect SMOKE Google_Drive 200 (after docs/SETUP_GOOGLE_DRIVE.md)
npm run deploy                          # deploy force-app
npm run test:apex                       # Apex tests
```

## Features

- Files attached to configured objects are uploaded to cloud storage, verified (size + MD5), then removed
  from Salesforce; a `Cloud_File__c` record keeps the link and preview.
- Up to 3 storage accounts, added and connected from the app (no Named Credential setup by hand).
- Per-object routing: pick any object that supports files and the account it goes to.
- Connect, Disconnect, Test connection and Remove per account.
- Global switches (active, delay, size limit, attempts, delete after upload, share link) saved from the app.
- Retry: hourly job for failed files, and a Retry button on the Cloud Files card.
- Built for a managed package: provider-agnostic core, user-mode access, labels for all UI text.

## Admin app

App Launcher → **Cloud Connector**: Settings (switches, storage accounts, objects) and Cloud Files. Admins need the `Cloud_File_Connector_Admin` permission set; users who attach files need
**Cloud File Connector User** and **Cloud Connector Storage Access**. Setup: [docs/SETUP_GOOGLE_DRIVE.md](docs/SETUP_GOOGLE_DRIVE.md).
See ADR-0009, ADR-0010 and ADR-0011.

## Layout

```
force-app/main/core        domain, service, queueable, trigger handler
force-app/main/providers   storage adapters (google-drive, later sharepoint)
force-app/main/ui          LWC + controllers
force-app/test             Apex tests, factory, mocks
unpackaged/                per-org auth config (not packaged, no secrets)
scripts/                   dev scripts
docs/                      architecture, roadmap, ADRs, setup
```
