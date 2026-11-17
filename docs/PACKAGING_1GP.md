# Packaging as a first-generation (1GP) managed package

This repository is a copy of `cloud-file-connector` for building the app as a **1GP managed package**
(ADR-0015). The original repository keeps the 2GP plan (ADR-0002, `docs/PACKAGING.md`).

In 1GP, one Developer Edition org, the **packaging org**, owns the namespace and the package. Versions are
uploaded from that org. Git stays the source: every change is deployed from here to the packaging org.

## 1. One-time setup (owner)

| #   | Step            | How                                                                                                                                                                                        |
| --- | --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 1   | Packaging org   | Sign up a new, empty **Developer Edition** org at developer.salesforce.com/signup. Use it only for this package; it can never be replaced.                                                 |
| 2   | Namespace       | In that org: Setup → **Package Manager** → Namespace Prefix → **Edit** → register a prefix (e.g. `cfconn`). Permanent and public; every API name gets it (`cfconn__Cloud_File__c`).        |
| 3   | Managed package | Setup → Package Manager → **New** → name `CloudFileConnector`. In Edit Developer Settings, choose it as the managed package (can't be undone).                                             |
| 4   | CLI login       | `sf org login web --alias CFC_Packaging`                                                                                                                                                   |
| 5   | Test user       | Assign yourself **Cloud File Connector Admin** (`sf org assign permset --name Cloud_File_Connector_Admin --target-org CFC_Packaging`). Tests query in user mode and need its field access. |

Our packaging org: namespace **`StrgCon`**, package `CloudFileConnector` (`033g7000000q7VFAAY`).

## 2. Deploy and add the components

```bash
npm run deploy:packaging
```

This converts the source to metadata format with `--package-name CloudFileConnector` and deploys that folder,
which adds every component to the package. Don't use `sf project deploy start --manifest` for this: it builds
its own manifest without `<fullName>`, so the components deploy but are **not** added to the package.

Regenerate the manifest when components are added or removed:

```bash
sf project generate manifest --source-dir force-app --output-dir manifest --name package
```

Check Setup → Package Manager → CloudFileConnector → Components. Salesforce refuses component types that
1GP can't contain; see "Open questions" below.

## 3. Upload a version

Setup → Package Manager → CloudFileConnector → **Upload** (or `sf package1 version create --package-id 033… --name "0.1" --wait 30 --target-org CFC_Packaging`).

- **Managed - Beta**: installs only in sandboxes and Developer Edition orgs; for testing.
- **Managed - Released**: installs anywhere. After the first released version, many components can no longer
  be deleted or renamed (fields, `global` signatures, permission names), so release only tested betas.
- Apex coverage must be at least 75% across the org (we have ≥ 95% per class).

Install with the link from the upload page, or `sf package install --package 04t… --target-org <alias>`.

## 4. Before security review

- `sf code-analyzer run --workspace force-app --rule-selector AppExchange --rule-selector Recommended`.
  Remaining findings and why they are not issues: `docs/SECURITY_REVIEW.md`.
- Install the released version in a fresh org and run the setup guide end to end.

## What ships in the package, and what each org sets up

Everything the app needs is in the package: objects and fields, the settings record, the trigger, Apex, the
Lightning components, the Cloud Connector app and tabs, both permission sets, the Google Drive CSP trusted site
and the three credential slots (`CFC_Storage_1..3` Named + External Credentials). Checked on 2026-11-17 by
retrieving the package from the packaging org.

Not packageable, by design: the **Auth Provider** (it holds the Google client secret) and the Google OAuth
client itself. Each org creates them once (`docs/SETUP_GOOGLE_DRIVE.md`); after that, admins connect accounts
from the Settings tab.

## Open questions to verify in an install org

1. **Credential slots** (ADR-0013): 1GP accepts them (verified). Still to check after install: the package's
   Apex updating the managed slots in a subscriber org. If that fails, Add account creates the credentials at
   runtime again and the app links the admin to Setup to tick **Enabled for Callouts** (ADR-0013, fallback).
2. **Settings save** (Metadata API from Apex, ADR-0009): subscribers must enable "Deploy Metadata from
   Non-Certified Package Versions via Apex" until the package passes security review.
3. **Namespace**: done. All 120 tests pass in the `StrgCon` org (98% coverage). Credentials resolve with
   or without the prefix; the app uses the prefixed name (`StrgCon__CFC_Storage_1`).
