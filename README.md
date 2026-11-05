# Cloud File Connector

Moves files attached to Salesforce **Leads** and **Contacts** to cloud storage (Google Drive now,
SharePoint later), verifies each upload, removes the copy from Salesforce and keeps a link + preview on
the record. Built to become a 2GP managed package.

- Architecture: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- Roadmap: [docs/ROADMAP.md](docs/ROADMAP.md)
- Decisions: [docs/adr/](docs/adr/)
- Google Drive setup: [docs/SETUP_GOOGLE_DRIVE.md](docs/SETUP_GOOGLE_DRIVE.md)
- Packaging (2GP managed): [docs/PACKAGING.md](docs/PACKAGING.md)
- Coding rules: [CLAUDE.md](CLAUDE.md)

## Quick start

```bash
npm install
sf org login web --alias MySDO          # dev org
npm run smoke                           # expect SMOKE Google_Drive 200 (after docs/SETUP_GOOGLE_DRIVE.md)
npm run deploy                          # deploy force-app
npm run test:apex                       # Apex tests
```

## Admin app

App Launcher → **Cloud Connector**: Settings (edit switches, connect the storage account, test the
connection), Cloud Files and Cloud Folders. Admins need the `Cloud_File_Connector_Admin` permission set.
See ADR-0009 and ADR-0010.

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
