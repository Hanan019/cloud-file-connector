# Packaging (2GP managed)

What it takes to turn `force-app` into a managed 2GP package (ROADMAP slice 8, ADR-0002).
Nothing here has been run yet: there is no Dev Hub session, no namespace and no package. Steps marked
**owner** need the owner's Salesforce logins.

## 1. What the owner needs

| #   | Step                                  | Where                                                                                                                                                                                                                            |
| --- | ------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | **Dev Hub** (owner)                   | A production or Developer Edition org with Setup → Dev Hub → **Enable Dev Hub** and **Enable Unlocked and Second-Generation Managed Packaging**. Log in once with `sf org login web --alias DevHub --set-default-dev-hub`.       |
| 2   | **Namespace org** (owner)             | Sign up a new free Developer Edition org. Setup → Package Manager → Namespace Prefix → register a prefix (for example `cfconn`). It is permanent and public.                                                                     |
| 3   | **Link namespace to Dev Hub** (owner) | In the Dev Hub: App Launcher → Namespace Registries → **Link Namespace** → log in to the namespace org.                                                                                                                          |
| 4   | **Set namespace in the project**      | `sfdx-project.json` → `"namespace": "<prefix>"`. Commit on a `feature/packaging` branch.                                                                                                                                         |
| 5   | **Scratch org check**                 | `sf org create scratch --definition-file config/project-scratch-def.json --alias pkg --duration-days 7`, `sf project deploy start --source-dir force-app --target-org pkg`, run tests. Fixes anything that assumed no namespace. |

## 2. Create the package and a version

```bash
# once: registers the package in the Dev Hub and adds its 0Ho id to sfdx-project.json
sf package create --name CloudFileConnector --package-type Managed \
  --path force-app --target-dev-hub DevHub

# every release: builds a beta version (04t…) and runs the Apex tests (code coverage ≥ 75% required)
sf package version create --package CloudFileConnector --installation-key-bypass \
  --code-coverage --wait 30 --target-dev-hub DevHub

# when a beta is tested and ready for customers (versions can't be promoted back to beta)
sf package version promote --package "CloudFileConnector@0.1.0-1" --target-dev-hub DevHub
```

`versionNumber` in `sfdx-project.json` (`0.1.0.NEXT`) sets the version; bump it per release.
Beta versions install only in sandboxes and scratch orgs; promoted (released) versions install everywhere.

## 3. Install in an org

```bash
sf package install --package 04t... --target-org <alias> --wait 20 --security-type AdminsOnly
```

or open `https://login.salesforce.com/packaging/installPackage.apexp?p0=04t...` in the target org. Then
(subscriber setup, details in `docs/SETUP_GOOGLE_DRIVE.md`):

1. **Google Cloud**: OAuth client (Web application) with the org's callback URL, Drive API enabled, consent
   screen Published (or the Google accounts listed as test users).
2. **Auth Provider in Setup** (it holds the client secret, so it is never packaged). Type OpenID Connect,
   authorize URL with `access_type=offline&prompt=consent`, default scopes
   `openid https://www.googleapis.com/auth/drive.file`.
3. **Apex Settings**: until the package passes security review, Setup → Apex Settings → **Deploy Metadata
   from Non-Certified Package Versions via Apex** (needed to save the global switches from the app, ADR-0009).
4. **Permission sets**: `Cloud_File_Connector_Admin` to admins (includes custom permission
   `Cloud_Connector_Manage_Settings`), `Cloud_File_Connector_User` to users.
5. App Launcher → **Cloud Connector** → Settings: choose the Auth Provider, **Add account** (the app creates
   packaged credential slot `CFC_Storage_<n>`, ADR-0013), **Connect**, **Test connection**, **Add object**, turn
   Active on.
6. **Cloud Connector Storage Access** (org-owned permission set the app creates when the first account is
   added and assigns to that admin): assign it to every user who attaches files to configured objects
   (ADR-0011).

## 4. Package contents (`force-app`)

| Area            | Components                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| --------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Objects         | `Cloud_File__c`, `Cloud_Folder__c`, `Cloud_Storage_Account__c`, `Cloud_Object_Setting__c`, `Cloud_Connector_Setting__mdt` + record `Default`, global value set `Cloud_Storage_Provider`                                                                                                                                                                                                                                                                                                                                                                   |
| Apex (core)     | `FileTransferService` + `FileTransferQueueable`, `ContentDocumentLinkTriggerHandler`, `CloudConnectorSettings`, `ConnectorSettingsService`, `MetadataSettingsDeployer`/`ISettingsDeployer`, `StorageAccountService`, `ObjectSettingService`, `StorageRouting`, `StorageAccessPermission`, `CredentialService`, `ConnectApiCredentialGateway`/`ICredentialGateway`, `IStorageProvider`, `StorageProviderFactory`, `StorageCredentialTemplate`, `StorageAccount`, `StorageFile`, `StorageFolder`, `StorageProviderException`, `LabelFormatter`, `MimeTypes` |
| Apex (provider) | `GoogleDriveProvider`, `GoogleDriveClient`; CSP Trusted Site for the Drive preview                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| UI              | Lightning app `Cloud_Connector`, tabs (Settings, Cloud Files, Cloud Folders), LWC `cloudConnectorSettings`, `cloudStorageAccounts`, `cloudAccountModal`, `cloudObjectSettings`, `cloudObjectModal`, `cloudConnectorUtils`, `cloudFileList`; `CloudConnectorAdminController`, `CloudFileController`; Custom Labels `CFC_*`                                                                                                                                                                                                                                 |
| Security        | Permission sets `Cloud_File_Connector_Admin`, `Cloud_File_Connector_User`; custom permission `Cloud_Connector_Manage_Settings`                                                                                                                                                                                                                                                                                                                                                                                                                            |
| Tests           | `force-app/test` (tests, `TestDataFactory`, callout mocks, `FakeCredentialGateway`, `FakeSettingsDeployer`)                                                                                                                                                                                                                                                                                                                                                                                                                                               |

**Not packaged**: the Auth Provider (holds the client secret). Created at runtime by the app, per org:
the claimed slot is released (not deleted: the External/Named Credentials `CFC_Storage_1` to `_3` are package
components) and permission set **Cloud Connector Storage Access**
(ADR-0011). `unpackaged/` keeps reference copies of the dev org's hand-made credentials, without secrets
(ADR-0004, ADR-0007).

## 5. Before the first release

- No `global` classes today. Anything made `global` later is permanent (CLAUDE.md rule 2).
- Managed components can't be deleted or renamed freely after release: review names now.
- Security review (AppExchange) before listing; it also removes the Apex Settings step in §3.
