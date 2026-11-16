# Packaging as a first-generation (1GP) managed package

This repository is a copy of `cloud-file-connector` for building the app as a **1GP managed package**
(ADR-0015). The original repository keeps the 2GP plan (ADR-0002, `docs/PACKAGING.md`).

In 1GP, one Developer Edition org, the **packaging org**, owns the namespace and the package. Versions are
uploaded from that org. Git stays the source: every change is deployed from here to the packaging org.

## 1. One-time setup (owner)

| #   | Step            | How                                                                                                                                                                                 |
| --- | --------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | Packaging org   | Sign up a new, empty **Developer Edition** org at developer.salesforce.com/signup. Use it only for this package; it can never be replaced.                                          |
| 2   | Namespace       | In that org: Setup → **Package Manager** → Namespace Prefix → **Edit** → register a prefix (e.g. `cfconn`). Permanent and public; every API name gets it (`cfconn__Cloud_File__c`). |
| 3   | Managed package | Setup → Package Manager → **New** → name `CloudFileConnector`. In Edit Developer Settings, choose it as the managed package (can't be undone).                                      |
| 4   | CLI login       | `sf org login web --alias CFC_Packaging`                                                                                                                                            |

## 2. Deploy and add the components

```bash
# Assigns every component in force-app to the package (manifest/package.xml has <fullName>CloudFileConnector</fullName>)
sf project deploy start --manifest manifest/package.xml --target-org CFC_Packaging --test-level RunLocalTests --wait 60
```

Regenerate the manifest when components are added or removed:

```bash
sf project generate manifest --source-dir force-app --output-dir manifest --name package
# then add <fullName>CloudFileConnector</fullName> under <Package> again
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

## Open questions to verify in the packaging org

1. **Credential slots** (`CFC_Storage_<n>`, ADR-0013): can 1GP contain External/Named Credentials, and can
   the package's Apex update them in a subscriber org? If not, Add account creates the credentials at runtime
   again and the app links the admin to Setup to tick **Enabled for Callouts** (ADR-0013, fallback).
2. **Settings save** (Metadata API from Apex, ADR-0009): subscribers must enable "Deploy Metadata from
   Non-Certified Package Versions via Apex" until the package passes security review.
3. **Namespace**: deploy into the namespaced org and run all tests there; `PackageNamespace` prefixes the
   runtime names (tab URL, credential slots).
