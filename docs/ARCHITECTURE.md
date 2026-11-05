# Architecture — Cloud File Connector

Status: v0.3 (2026-11-05). Google Drive MVP. SharePoint later. Target: 2GP managed package.

## 1. Goal

Reduce Salesforce file storage by moving files attached to **Lead** and **Contact** records to cloud
storage, while users can still find and preview them from the record page.

## 2. End-to-end flow

```
User attaches file to Lead/Contact
        │
        ▼
ContentDocumentLink (after insert) ──► ContentDocumentLinkTriggerHandler
        │   filter: Active__c on, parent is an enabled object, not a note, not already tracked
        ▼
Cloud_File__c (Status = Pending)  +  System.enqueueJob(FileTransferQueueable)   — right away (ADR-0008)
        │
        ▼
FileTransferQueueable (Database.AllowsCallouts) — one file per execution, chains itself
        │  1. resolve folder  <Object>/<Name> - <Id>   (cached in Cloud_Folder__c)
        │  2. upload via IStorageProvider
        │  3. verify: provider size == ContentSize AND provider MD5 == ContentVersion.Checksum
        │  4. share "anyone with the link, view only" (Share_With_Link__c, ADR-0008)
        │  5. save Cloud_File__c → Status = Moved, External_File_Id__c, Web_Url__c, Preview_Url__c
        │  6. delete ContentDocument (only if verified and setting allows, ADR-0006)
        ▼
User clicks Web_Url__c → Drive preview; cloudFileList LWC (slice 5) embeds Preview_Url__c
```

Failures set `Status = Failed`, store the error, and increase `Attempts__c`. The Salesforce file is kept.
A scheduled retry job (later slice) picks up `Failed` rows below the retry limit.

## 3. Layers

| Layer            | Folder                                | Main pieces                                                                                                                           |
| ---------------- | ------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| Domain / data    | `main/core/objects`, `customMetadata` | `Cloud_File__c`, `Cloud_Folder__c`, `Cloud_Connector_Setting__mdt`                                                                    |
| Trigger          | `main/core/triggers`                  | `ContentDocumentLinkTrigger` → `ContentDocumentLinkTriggerHandler`                                                                    |
| Service          | `main/core/classes`                   | `FileTransferService` (orchestrates steps 1–6), `FileTransferQueueable`, `CloudConnectorSettings`, `MimeTypes`                        |
| Provider port    | `main/core/classes`                   | `IStorageProvider`, `StorageProviderFactory`, DTOs (`StorageFolder`, `StorageFile`), `StorageProviderException`                       |
| Provider adapter | `main/providers/google-drive`         | `GoogleDriveProvider`, `GoogleDriveClient` (HTTP), two-step upload (ADR-0005)                                                         |
| UI               | `main/ui`                             | `cloudFileList` LWC (upload, list, in-Salesforce preview), `CloudFileController`, Custom Labels                                       |
| Admin app        | `main/ui`, `main/core/classes`        | App `Cloud_Connector`, `cloudConnectorSettings` LWC, `CloudConnectorAdminController`, `ConnectorSettingsService`, `CredentialService` |
| Org config       | `unpackaged/google-drive-auth`        | Auth Provider, External Credential, Named Credential, permission set (no secrets, ADR-0007)                                           |

### Provider port

```apex
public interface IStorageProvider {
  StorageFolder ensureFolder(String parentFolderId, String name); // find or create
  StorageFile upload(String folderId, String fileName, String mimeType, Blob body);
  StorageFile getFile(String externalFileId); // size + md5 for verify
  void deleteFile(String externalFileId); // rollback / cleanup
  void shareWithLink(String externalFileId); // view-only link for previews
  String getPreviewUrl(String externalFileId); // embeddable preview
  StorageAccount getAccount(); // signed-in account + quota ("Test connection")
}
```

`StorageProviderFactory` picks the adapter from `Cloud_Connector_Setting__mdt.Provider__c`.
Adding SharePoint = one new folder `providers/sharepoint` + one factory entry. Core does not change.

### Record page component (`cloudFileList`)

- Lists the record's `Cloud_File__c` rows through `CloudFileController.getFiles` (`WITH USER_MODE`).
- Upload button (`lightning-file-upload`) attaches files to the record, which fires the trigger.
- While any row is `Pending`, it reloads every 5 s (max 3 min), so the link appears without a page refresh.
- Clicking a moved file opens `Preview_Url__c` in a modal iframe, with "Open in cloud storage" (`Web_Url__c`).
  The iframe needs the CSP Trusted Site `Cloud_File_Connector_Google_Drive` (`frame-src`, LEX), which lives in
  the provider folder because it is provider-specific.
- All text comes from Custom Labels `CFC_*`. Users need `Cloud_File_Connector_User` (object, fields, class).
- Pending rows already carry file name and size (set when the row is created).

### Cloud Connector app (admin)

Lightning app `Cloud_Connector` (App Launcher) with tabs **Settings**, **Cloud Files**, **Cloud Folders**.
The Settings tab (`cloudConnectorSettings`) has two cards:

```
Settings card                                   Storage accounts card
  getSettings ─► ConnectorSettingsService.read     getConnection ─► CredentialService.describe
  Save ─► validate ─► ISettingsDeployer              └─ ICredentialGateway → ConnectApi.NamedCredentials
          └─ MetadataSettingsDeployer                    (principals + Configured / NotConfigured)
             (Apex Metadata API, async job)          Connect ─► getOAuthCredentialAuthUrl(returnUrl = Settings tab)
  tab reads settings back every 2 s                          └─ window.open(url, '_self') → provider sign-in → back
  until they match (max 15) → "Saved"               Test connection ─► IStorageProvider.getAccount()
```

- **Settings flow (ADR-0009):** values stay in `Cloud_Connector_Setting__mdt` "Default". Save validates in Apex,
  then deploys the record through the Apex Metadata API. The tab confirms by reading the values back; if they
  don't appear in ~30 s it warns and points to Setup → Deployment Status.
- **Connect flow (ADR-0010):** the table lists the principals of the External Credentials behind the configured
  Named Credential. Connect/Reconnect opens the OAuth sign-in and returns to the Settings tab. Test connection
  shows the signed-in account and storage used.
- Saving and Connect need the custom permission `Cloud_Connector_Manage_Settings` (in
  `Cloud_File_Connector_Admin`); others see the tab read-only. `ISettingsDeployer` and `ICredentialGateway`
  exist so tests can replace the Metadata API and ConnectApi, which don't run in Apex tests.

## 4. Data model

**Cloud_File__c** — one row per moved file.
`Lead__c`, `Contact__c` (lookups), `Parent_Record_Id__c`, `File_Name__c`, `File_Extension__c`,
`Size_Bytes__c`, `MD5_Checksum__c`, `Provider__c`, `External_File_Id__c` (External ID, unique),
`External_Folder_Id__c`, `Web_Url__c` (viewer link), `Preview_Url__c` (embeddable), `Mime_Type__c`, `Status__c` (Pending, In_Progress, Moved, Failed, Skipped),
`Error_Message__c`, `Attempts__c`, `Source_Content_Document_Id__c`, `Source_Content_Version_Id__c`, `Moved_On__c`.
`Provider__c` on both objects uses the global value set `Cloud_Storage_Provider`.

**Cloud_Folder__c** — caches the provider folder per record so we don't search Drive every time
and renaming a record doesn't create a second folder. `Record_Id__c` (unique), `Provider__c`,
`External_Folder_Id__c`, `Path__c`.

**Cloud_Connector_Setting__mdt** (record `Default`) — `Active__c`, `Provider__c`,
`Named_Credential__c` (`Google_Drive`), `Root_Folder_Id__c`, `Delay_Minutes__c` (default 0), `Max_File_Size_MB__c`
(default 10), `Enabled_Objects__c` (`Lead,Contact`), `Delete_After_Verify__c`, `Share_With_Link__c` (default on),
`Max_Attempts__c`.

## 5. Key constraints

| Constraint                                  | Impact                                                | Decision                                                  |
| ------------------------------------------- | ----------------------------------------------------- | --------------------------------------------------------- |
| Async Apex heap 12 MB; callout body ≤ 12 MB | Files larger than ~10 MB can't be moved by Apex alone | Size cap in settings; bigger files → `Skipped` (ADR-0003) |
| 100 callouts / transaction, 120 s total     | Many files at once                                    | One file per Queueable run, chained                       |
| `drive.file` scope                          | App sees only files it created                        | Good least-privilege; root folder created by the app      |
| No callouts inside the upload transaction   | Can't move the file during the save                   | Async job right after commit (default delay 0, ADR-0008)  |
| Managed package can't ship secrets          | Auth setup per org                                    | `unpackaged/` + setup guide (ADR-0004)                    |

## 6. Security

- Transfer job runs in system context (it must read/delete any user's file); documented exception.
- UI controller and LWC query in user mode; users see only `Cloud_File__c` rows they can access.
- Packaged permission sets: `Cloud_File_Connector_Admin` (full data + settings access, custom permission
  `Cloud_Connector_Manage_Settings`) and `Cloud_File_Connector_User` (read `Cloud_File__c`).
- Settings changes and account sign-in from the app are checked in Apex against `Cloud_Connector_Manage_Settings`.
- Per-org permission set `Cloud_Connector_Admin` (in `unpackaged/`) grants principal access to
  `Google_Drive_EC-IntegrationUser`. Every user who uploads to an enabled object needs it, because the
  transfer job runs as the uploading user. It can't be packaged because the External Credential isn't.
- `Cloud_File__c` / `Cloud_Folder__c` org-wide default is Public Read Only. The LWC filters by parent record.
  Matching the parent record's sharing exactly is a later hardening item.
- Drive sharing for previews: view-only "anyone with the link" per file, switchable with `Share_With_Link__c`
  (ADR-0008). Links can be forwarded; orgs that need tighter control turn it off.
- Integration assets are dedicated to this app and never shared with other integrations (ADR-0007).

## 7. Decisions

See `docs/adr/`. Each important choice gets a short ADR. Transfer safety: ADR-0006. Dedicated assets: ADR-0007.
Immediate transfer and link sharing: ADR-0008. Settings in the app: ADR-0009. Connect accounts: ADR-0010.
Packaging steps: `docs/PACKAGING.md`.
