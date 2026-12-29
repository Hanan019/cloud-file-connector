# Architecture — Cloud File Connector

Status: v0.3 (2026-11-05). Google Drive MVP. SharePoint later. Target: 2GP managed package.

## 1. Goal

Reduce Salesforce file storage by moving files attached to **Lead** and **Contact** records to cloud
storage, while users can still find and preview them from the record page.

## 2. End-to-end flow

```
User attaches a file to a record of a configured object (Lead, Contact, Account, custom …)
        │
        ▼
ContentDocumentLink (after insert) ──► ContentDocumentLinkTriggerHandler
        │   filter: Active__c on, object has an active Cloud_Object_Setting__c, not a note, not tracked
        ▼
Cloud_File__c (Status = Pending)  +  System.enqueueJob(FileTransferQueueable)   — right away (ADR-0008)
        │
        ▼
FileTransferQueueable (Database.AllowsCallouts) — one file per execution, chains itself
        │  0. account = StorageRouting.accountFor(object)  (Cloud_Object_Setting__c → Cloud_Storage_Account__c)
        │  1. resolve folder  <account root>/<Object>/<Name> - <Id>   (cached per account in Cloud_Folder__c)
        │  2. upload via IStorageProvider
        │  3. verify: provider size == ContentSize AND provider MD5 == ContentVersion.Checksum
        │  4. share "anyone with the link, view only" (Share_With_Link__c, ADR-0008)
        │  5. save Cloud_File__c → Status = Moved, External_File_Id__c, Web_Url__c, Preview_Url__c
        │  6. delete ContentDocument (only if verified and setting allows, ADR-0006)
        ▼
User clicks Web_Url__c → Drive preview; cloudFileList LWC (slice 5) embeds Preview_Url__c
```

Failures set `Status = Failed`, store the error, and increase `Attempts__c`. The Salesforce file is kept.
An hourly retry job (`FileRetryService`, ADR-0016) picks up `Failed` rows below the retry limit and `Pending` rows the
immediate job didn't reach; users can also retry one file from the Cloud Files card.

Files that existed before an object was set up are moved by a backfill run (`BackfillService`, ADR-0017): scan and count,
then three move jobs side by side that use the same `FileTransferService`. One `Cloud_Backfill__c` per run.

## 3. Layers

| Layer            | Folder                                                   | Main pieces                                                                                                                                                                                                                                                                                                                       |
| ---------------- | -------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Domain / data    | `main/core/objects`, `customMetadata`                    | `Cloud_File__c`, `Cloud_Folder__c`, `Cloud_Storage_Account__c`, `Cloud_Object_Setting__c`, `Cloud_Connector_Setting__mdt`                                                                                                                                                                                                         |
| Trigger          | `main/core/triggers`                                     | `ContentDocumentLinkTrigger` → `ContentDocumentLinkTriggerHandler`                                                                                                                                                                                                                                                                |
| Service          | `main/core/classes`                                      | `FileTransferService` (orchestrates steps 0–6), `FileTransferQueueable`, `StorageRouting`, `CloudConnectorSettings`, `MimeTypes`                                                                                                                                                                                                  |
| Provider port    | `main/core/classes`                                      | `IStorageProvider`, `StorageProviderFactory`, DTOs (`StorageFolder`, `StorageFile`), `StorageProviderException`                                                                                                                                                                                                                   |
| Provider adapter | `main/providers/google-drive`                            | `GoogleDriveProvider`, `GoogleDriveClient` (HTTP), two-step upload (ADR-0005)                                                                                                                                                                                                                                                     |
| UI               | `main/ui`                                                | `cloudFileList` LWC (upload, list, in-Salesforce preview), `CloudFileController`, Custom Labels                                                                                                                                                                                                                                   |
| Admin app        | `main/ui`, `main/core/classes`                           | App `Cloud_Connector`; LWCs `cloudConnectorSettings`, `cloudStorageAccounts`, `cloudObjectSettings`, `cloudAccountModal`, `cloudObjectModal`, `cloudConnectorUtils`; `CloudConnectorAdminController`; `ConnectorSettingsService`, `StorageAccountService`, `ObjectSettingService`, `CredentialService`, `StorageAccessPermission` |
| Org config       | Setup (+ `unpackaged/google-drive-auth` for the dev org) | Auth Provider only; accounts claim packaged credential slots (ADR-0013)                                                                                                                                                                                                                                                           |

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

`StorageProviderFactory.create(account)` picks the adapter from `Cloud_Storage_Account__c.Provider__c`;
`credentialTemplate(provider)` gives the callout URL and OAuth scope for new accounts (ADR-0011).
Adding SharePoint = one new folder `providers/sharepoint` + one branch in each factory method. Core does not change.

### Record page component (`cloudFileList`)

- Lists the record's `Cloud_File__c` rows through `CloudFileController.getFiles` (`WITH USER_MODE`).
- Upload button (`lightning-file-upload`) attaches files to the record, which fires the trigger.
- While any row is `Pending`, it reloads every 5 s (max 3 min), so the link appears without a page refresh.
- Clicking a moved file opens `Preview_Url__c` in a modal iframe, with "Open in cloud storage" (`Web_Url__c`).
  The iframe needs the CSP Trusted Site `Cloud_File_Connector_Google_Drive` (`frame-src`, LEX), which lives in
  the provider folder because it is provider-specific.
- All text comes from Custom Labels `CFC_*`. Users need `Cloud_File_Connector_User` (object, fields, class).
- Pending rows already carry file name and size (set when the row is created).
- Status badge (icon + text) per row, Failed/Skipped reason as visible text, first 10 rows then "View all",
  toast after upload, "still moving" hint when polling stops. Background polls don't show the spinner.

### Cloud Connector app (admin)

Lightning app `Cloud_Connector` (App Launcher) with tabs **Settings**, **Cloud Files**, **Cloud Folders**.
The Settings tab (`cloudConnectorSettings`) is a container with three cards; each card owns its data:

```
Global settings (cloudConnectorSettings)   Storage accounts (cloudStorageAccounts)   Objects (cloudObjectSettings)
  CMDT "Default" via Metadata API            Cloud_Storage_Account__c (≤ 3)            Cloud_Object_Setting__c
  Save ─► ISettingsDeployer (async)          Add ─► prepareAccount  (ConnectApi:       Add/Edit ─► cloudObjectModal
  read back every 2 s until it matches              EC + NC + access grant)                 (search any object with files)
                                                    registerAccount (record)            ─► saveSetting (upsert by API name)
                                             Connect ─► OAuth URL → sign-in → back      Remove ─► removeSetting
                                             Disconnect ─► delete stored tokens
                                             Test ─► IStorageProvider.getAccount()
                                             Remove ─► record, then app credentials
```

- **Global settings (ADR-0009):** Active, delay, size cap, attempts, delete-after-verify and share-with-link stay in `Cloud_Connector_Setting__mdt` "Default", saved through the Apex Metadata API and
  confirmed by reading back.
- **Storage accounts (ADR-0010, ADR-0011, ADR-0013):** the package ships three credential slots
  (`CFC_Storage_<n>`, callouts enabled); "Add account" claims a free slot, points it at the provider and grants its principal to the org permission set **Cloud Connector Storage Access**.
  Credentials and the account record are written in two calls because Salesforce forbids mixing setup and
  record DML in one transaction. Disconnect removes tokens only; Remove is blocked while objects use the account.
- **Objects (ADR-0011):** any object that supports files can be routed to an account; inactive rows are kept but
  not used. `StorageRouting` serves the active routes to the trigger and the transfer job.
- Every change needs the custom permission `Cloud_Connector_Manage_Settings` (in `Cloud_File_Connector_Admin`);
  others see the tab read-only. `ISettingsDeployer` and `ICredentialGateway` let tests replace the Metadata API
  and ConnectApi, which don't run in Apex tests. Shared UI helpers live in `cloudConnectorUtils`.
- A **Get started** card (admins) shows the setup order until an account is connected and an object is added.
  The child cards report `accountsload` / `objectsload` after each load, so the container needs no extra calls.

## 4. Data model

**Cloud_File__c** — one row per moved file.
`Lead__c`, `Contact__c` (lookups), `Parent_Record_Id__c`, `File_Name__c`, `File_Extension__c`,
`Size_Bytes__c`, `MD5_Checksum__c`, `Provider__c`, `External_File_Id__c` (External ID, unique),
`External_Folder_Id__c`, `Web_Url__c` (viewer link), `Preview_Url__c` (embeddable), `Mime_Type__c`, `Status__c` (Pending, In_Progress, Moved, Failed, Skipped),
`Error_Message__c`, `Attempts__c`, `Source_Content_Document_Id__c`, `Source_Content_Version_Id__c`, `Moved_On__c`,
`Storage_Account__c`. Lead/Contact lookups are kept for related lists; other objects use `Parent_Record_Id__c`.
`Provider__c` on all objects uses the global value set `Cloud_Storage_Provider`.

**Cloud_Folder__c** — caches provider folders per account so we don't search the provider every time and renaming
a record doesn't create a second folder. `Folder_Key__c` (unique: `<account Id>:<object or record Id>`),
`Record_Id__c`, `Storage_Account__c`, `Provider__c`, `External_Folder_Id__c`, `Path__c`.

**Cloud_Storage_Account__c** (≤ 3) — `Name`, `Provider__c`, `Named_Credential__c` (unique), `External_Credential__c`,
`Principal_Name__c`, `Root_Folder_Id__c`, `Email__c` (from Test connection), `Managed_By_App__c`.

**Cloud_Object_Setting__c** — `Object_API_Name__c` (unique), `Storage_Account__c` (Restrict delete), `Active__c`.

**Cloud_Connector_Setting__mdt** (record `Default`) — global switches: `Active__c`, `Delay_Minutes__c` (default 0),
`Max_File_Size_MB__c` (default 20, lowered to 10 in orgs with the older Apex limits), `Max_Attempts__c`, `Delete_After_Verify__c`, `Share_With_Link__c` (default on). The Auth Provider is stored per account
(`Cloud_Storage_Account__c.Auth_Provider__c`, ADR-0013).

## 5. Key constraints

| Constraint                                                                     | Impact                                                               | Decision                                                  |
| ------------------------------------------------------------------------------ | -------------------------------------------------------------------- | --------------------------------------------------------- |
| Async Apex heap 25 MB (12 MB in some orgs); callout request ≤ 25,000,000 bytes | Files larger than 20 MB (or 10 MB) can't be moved in one transaction | Size cap in settings; bigger files → `Skipped` (ADR-0003) |
| 100 callouts / transaction, 120 s total                                        | Many files at once                                                   | One file per Queueable run, chained                       |
| `drive.file` scope                                                             | App sees only files it created                                       | Good least-privilege; root folder created by the app      |
| No callouts inside the upload transaction                                      | Can't move the file during the save                                  | Async job right after commit (default delay 0, ADR-0008)  |
| Managed package can't ship secrets                                             | Auth Provider per org                                                | Auth Provider in Setup; rest from the app (ADR-0011)      |
| Setup and record DML can't share a transaction                                 | Add/remove account touches both                                      | Two server calls per change (ADR-0011)                    |

## 6. Security

- Transfer job runs in system context (it must read/delete any user's file); documented exception.
- UI controller and LWC query in user mode; users see only `Cloud_File__c` rows they can access.
- Packaged permission sets: `Cloud_File_Connector_Admin` (full data + settings access, custom permission
  `Cloud_Connector_Manage_Settings`) and `Cloud_File_Connector_User` (read `Cloud_File__c`).
- Every change in the app (settings, accounts, objects) is checked in Apex against `Cloud_Connector_Manage_Settings`;
  record DML from the app runs in user mode.
- Principal access: the transfer job runs as the uploading user, so uploaders need access to the account's
  credential. The app adds each new account's principal to the org permission set **Cloud Connector Storage
  Access** (created on first use, assigned to the admin who adds an account); admins assign it to uploaders.
  In the dev org the older `Google_Drive` account is covered by `Cloud_Connector_Admin` (`unpackaged/`).
- `Cloud_File__c` / `Cloud_Folder__c` org-wide default is Public Read Only. The LWC filters by parent record.
  Matching the parent record's sharing exactly is a later hardening item.
- Drive sharing for previews: view-only "anyone with the link" per file, switchable with `Share_With_Link__c`
  (ADR-0008). Links can be forwarded; orgs that need tighter control turn it off.
- Integration assets are dedicated to this app and never shared with other integrations (ADR-0007).

## 7. Decisions

See `docs/adr/`. Each important choice gets a short ADR. Transfer safety: ADR-0006. Dedicated assets: ADR-0007.
Immediate transfer and link sharing: ADR-0008. Settings in the app: ADR-0009. Connect accounts: ADR-0010.
Storage accounts and per-object routing: ADR-0011.
Packaging steps: `docs/PACKAGING.md`.
