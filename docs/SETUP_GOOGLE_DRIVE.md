# Google Drive setup (per org)

One-time setup an admin does in each org. Takes about 15 minutes. Only the Auth Provider is created in Setup;
accounts and objects are managed in the Cloud Connector app.

This app uses **only its own assets** (ADR-0007). Don't reuse a Google OAuth client, Auth Provider,
External Credential or Named Credential from another integration, and don't let other apps use these.

| Asset                         | Name                                                                                      |
| ----------------------------- | ----------------------------------------------------------------------------------------- |
| Google Cloud project / client | dedicated to Cloud File Connector                                                         |
| Auth Provider                 | `Google_Drive_Auth`                                                                       |
| Storage accounts (up to 3)    | added in the app; each uses a packaged slot `CFC_Storage_<n>`                             |
| Permission sets               | `Cloud_File_Connector_Admin`, `Cloud_File_Connector_User`, Cloud Connector Storage Access |

## 1. Google Cloud (dedicated project and client)

1. Google Cloud console → **New project**, e.g. `cloud-file-connector-<org>`. Don't use a project or client another integration uses.
2. APIs & Services → Library → enable **Google Drive API**.
3. OAuth consent screen: External, app name `Cloud File Connector`, scopes `openid` and
   `.../auth/drive.file`. **Publish** it (Testing mode expires refresh tokens after 7 days).
4. Credentials → Create credentials → OAuth client ID → **Web application**, name `Cloud File Connector`.
   Leave redirect URIs empty for now; you add the callback URL in step 2.
5. Copy the client id and secret. Keep the secret out of source control and chat.

## 2. Salesforce: Auth Provider

Setup → Auth. Providers → New → **Open ID Connect**

| Field                                  | Value                                                                             |
| -------------------------------------- | --------------------------------------------------------------------------------- |
| Name / URL Suffix                      | `Google_Drive_Auth`                                                               |
| Consumer Key / Secret                  | client id / secret from step 1.5                                                  |
| Authorize Endpoint URL                 | `https://accounts.google.com/o/oauth2/v2/auth?access_type=offline&prompt=consent` |
| Token Endpoint URL                     | `https://oauth2.googleapis.com/token`                                             |
| User Info Endpoint URL                 | `https://openidconnect.googleapis.com/v1/userinfo`                                |
| Token Issuer                           | `https://accounts.google.com`                                                     |
| Default Scopes                         | `openid https://www.googleapis.com/auth/drive.file`                               |
| Use Proof Key for Code Exchange (PKCE) | checked                                                                           |

Save, then copy the **Callback URL** into the Google OAuth client's **Authorized redirect URIs**.

## 3. Settings

App Launcher → **Cloud Connector** → **Settings** (needs `Cloud_File_Connector_Admin`; others see it read-only).
Save takes a few seconds; the tab shows "Saved" when the new values are live (ADR-0009). The Auth Provider is
not a setting: you choose it per account in step 4.

In an org that installed the managed package (before security review), first turn on Setup → Apex Settings →
**Deploy Metadata from Non-Certified Package Versions via Apex**, or Save shows a warning.

| Setting                   | Recommended                                  |
| ------------------------- | -------------------------------------------- |
| Move files automatically  | on when you're ready for files to move       |
| Delay before moving       | `0` (move right away, ADR-0008)              |
| Share with view-only link | on, so users can open the preview (ADR-0008) |

## 4. Storage accounts (up to 3, ADR-0011)

1. **Storage accounts** card → **Add account** → name (e.g. "Sales Drive"), provider Google Drive, **Auth
   Provider** (lists only the org's OpenID Connect and Google Auth Providers; pick the one from step 2,
   `Google_Drive_Auth`, never one another integration uses), optional root folder id → **Save**. The app claims a free packaged credential slot (`CFC_Storage_<n>`, ADR-0013) and gives
   its sign-in to the permission set **Cloud Connector Storage Access**, assigned to you.
2. Row menu → **Connect** → sign in with the Google account that will own the files → you come back to the
   Settings tab. Status shows **Connected**.
3. Row menu → **Test connection** shows the Google account and storage used.
4. **Disconnect** signs the account out (files stay in Drive; Connect signs in again). **Remove** deletes the
   account and releases its credential slot for the next account; it is blocked while objects use the account.

Assign **Cloud Connector Storage Access** to **every user who attaches files** to configured objects: the
transfer job runs as the uploading user and needs access to the account's sign-in.

## 5. Objects

**Objects** card → **Add object** → search and pick any object that supports files (Lead, Contact, Account, custom
objects …) → choose the storage account → Active → **Save**. Files attached to that object now move to that
account under `<root>/<Object>/<Record name> - <Id>`. Edit to switch account or pause one object; Remove to stop.

**Show the files on the object's records (ADR-0014).** Salesforce doesn't let an app change record pages, so
add the **Cloud Files** card once per object:

1. After saving, click **Open its Lightning Record Pages** in the message, or use the row menu → **Add to record
   page**. Or open any record of the object → gear icon → **Edit Page**.
2. In Lightning App Builder, drag **Cloud Files** (Custom components) onto the page.
3. **Save**, and **Activate** if asked (org default, app or profile).

The card lists moved files with link and preview and lets users upload. Lead and Contact also have a Cloud Files
related list. Users need `Cloud_File_Connector_User` to see the card.

## Retries (ADR-0016)

Settings tab → turn on **Retry failed files every hour**. Failed files are retried up to **Max attempts per file**;
files that waited too long to move are picked up too. The job runs as you, so you need **Cloud Connector Storage
Access**. Users can also click **Retry** on a failed or skipped file in the Cloud Files card.

## 6. Verify

1. Storage accounts → **Test connection** → "Connected as <Google account>".
2. Attach a file to a record of a configured object → within seconds it shows as moved in the Cloud Files card.
3. `npm run smoke` → expect `SMOKE <named credential> 200` for the first account.

## Dev org created before ADR-0011

Run `scripts/apex/migrate-to-accounts.apex` once: it registers the existing `Google_Drive` credential as an
account, routes Lead and Contact to it and fills the new folder keys. The old credential stays covered by the
`Cloud_Connector_Admin` permission set in `unpackaged/google-drive-auth/`.

## Troubleshooting

| Symptom                                                                               | Cause / fix                                                                                                                                                                                                           |
| ------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Id_Token_Error: Missing id_token`                                                    | `openid` missing from the External Credential or principal Scope                                                                                                                                                      |
| Issuer error after login                                                              | Token Issuer must be `https://accounts.google.com`                                                                                                                                                                    |
| `redirect_uri_mismatch`                                                               | Callback URL from step 2 not added to the Google client                                                                                                                                                               |
| 401 on callouts                                                                       | Principal not authenticated or refresh token missing — revoke the app at myaccount.google.com → Security → Third-party connections and authenticate again                                                             |
| 403 `accessNotConfigured`                                                             | Drive API not enabled in the new Google project                                                                                                                                                                       |
| "no principal access"                                                                 | Uploading user lacks **Cloud Connector Storage Access**                                                                                                                                                               |
| Settings tab: "Still saving…" warning                                                 | Check Setup → Deployment Status. In package installs, enable the Apex Settings option in step 5                                                                                                                       |
| Settings tab is read-only / Connect disabled                                          | User lacks `Cloud_File_Connector_Admin` (custom permission `Cloud_Connector_Manage_Settings`)                                                                                                                         |
| "Callout blocked for named credential … Enabled for Callouts"                         | The account's Named Credential has callouts off. Packaged slots are enabled; credentials created by builds before ADR-0013 are not. Setup → Named Credentials → the credential → Edit → tick **Enabled for Callouts** |
| Google "Error 403: access_denied … has not completed the Google verification process" | The OAuth consent screen is in **Testing** and the Google account isn't a test user. Add it under Google Auth Platform → Audience → Test users, or **Publish app** (step 1.3)                                         |
| Transfers fail with "sharing the link failed"                                         | The Google Workspace admin blocks sharing outside the domain. Allow it for this account, or turn `Share_With_Link__c` off                                                                                             |
| Google "400. That's an error … malformed" after Connect                               | See below: "Connect ends on Google 400"                                                                                                                                                                               |

### Connect ends on Google "400. That's an error … malformed"

Seen when connecting a second account from the app (ADR-0012). Older app builds sent a broken return URL
and every scope twice; both are fixed. Try in this order:

1. Hard refresh the Settings tab (Ctrl+Shift+R / Cmd+Shift+R) so the new code loads, then click **Connect** again.
2. Still failing: open an **Incognito/Private window**, sign in to Salesforce, and sign in to Google with
   **only** the account you want to connect. Many signed-in Google accounts, or URL-cleaning privacy
   extensions, can make Google reject the request.
3. Google Cloud console → OAuth consent screen: status **In production (Published)**, or the account is
   listed under **Test users**.
4. Setup → Named Credentials → External Credentials → `CFC_Storage_<n>_EC`: Authentication Protocol
   OAuth 2.0, Authentication Flow Type Browser Flow, Auth Provider `Google_Drive_Auth`, Scope
   `openid https://www.googleapis.com/auth/drive.file`; principal `IntegrationUser` exists. The principal
   Scope may be empty.
5. Still failing: copy the full address of the 400 page (browser history) and keep it for diagnosis.
