# Google Drive setup (per org)

One-time setup an admin does in each org. Takes about 20 minutes.

This app uses **only its own assets** (ADR-0007). Don't reuse a Google OAuth client, Auth Provider,
External Credential or Named Credential from another integration, and don't let other apps use these.
Reference copies (without secrets) are in `unpackaged/cfc-google-drive-auth/`.

| Asset                         | Name                                                |
| ----------------------------- | --------------------------------------------------- |
| Google Cloud project / client | new, for Cloud File Connector only                  |
| Auth Provider                 | `CFC_Google_Drive_Auth`                             |
| External Credential           | `CFC_Google_Drive_EC` (principal `IntegrationUser`) |
| Named Credential              | `CFC_Google_Drive`                                  |
| Permission set                | `CFC_Google_Drive_Access`                           |

## 1. Google Cloud (new project and client)

1. Google Cloud console → **New project**, e.g. `cloud-file-connector-<org>`. Don't use an existing project.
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
| Name / URL Suffix                      | `CFC_Google_Drive_Auth`                                                           |
| Consumer Key / Secret                  | client id / secret from step 1.5                                                  |
| Authorize Endpoint URL                 | `https://accounts.google.com/o/oauth2/v2/auth?access_type=offline&prompt=consent` |
| Token Endpoint URL                     | `https://oauth2.googleapis.com/token`                                             |
| User Info Endpoint URL                 | `https://openidconnect.googleapis.com/v1/userinfo`                                |
| Token Issuer                           | `https://accounts.google.com`                                                     |
| Default Scopes                         | `openid https://www.googleapis.com/auth/drive.file`                               |
| Use Proof Key for Code Exchange (PKCE) | checked                                                                           |

Save, then copy the **Callback URL** into the Google OAuth client's **Authorized redirect URIs**.

## 3. External Credential, Named Credential, permission set

These have no secrets, so deploy the reference copies (the Auth Provider from step 2 must exist first):

```bash
sf project deploy start --target-org <alias> \
  --source-dir unpackaged/cfc-google-drive-auth/externalCredentials \
  --source-dir unpackaged/cfc-google-drive-auth/namedCredentials \
  --source-dir unpackaged/cfc-google-drive-auth/permissionsets
```

Or create them in Setup → Named Credentials:

- **External Credential** `CFC_Google_Drive_EC`: OAuth 2.0, Browser Flow, Auth Provider `CFC_Google_Drive_Auth`,
  Scope `openid https://www.googleapis.com/auth/drive.file` (must include `openid`).
  Principal `IntegrationUser`, Named Principal, same Scope.
- **Named Credential** `CFC_Google_Drive`: URL `https://www.googleapis.com`, External Credential
  `CFC_Google_Drive_EC`, Generate Authorization Header checked.
- **Permission set** `CFC_Google_Drive_Access` with External Credential Principal Access to
  `CFC_Google_Drive_EC - IntegrationUser`.

## 4. Permissions and authenticate

1. Assign `CFC_Google_Drive_Access` and `Cloud_File_Connector_Admin` to the admin. Assign
   `CFC_Google_Drive_Access` to **every user who uploads files** to enabled objects: the transfer job runs
   as the uploading user.
2. External Credential `CFC_Google_Drive_EC` → Principals → `IntegrationUser` → **Authenticate** → sign in
   with the integration Google account that will own the files.
3. Status should show **Configured**.

## 5. Settings

Setup → Custom Metadata Types → Cloud Connector Setting → `Default`:

| Field                 | Recommended                                  |
| --------------------- | -------------------------------------------- |
| `Named_Credential__c` | `CFC_Google_Drive`                           |
| `Delay_Minutes__c`    | `0` (move right away, ADR-0008)              |
| `Share_With_Link__c`  | on, so users can open the preview (ADR-0008) |
| `Enabled_Objects__c`  | `Lead,Contact`                               |
| `Active__c`           | on when you're ready for files to move       |

## 6. Verify

1. `npm run smoke` → expect `SMOKE CFC_Google_Drive 200` with the integration Google user.
2. `npm run smoke:upload` → expect `UPLOAD OK verified=true` and a link that opens in a private window.

## Troubleshooting

| Symptom                                       | Cause / fix                                                                                                                                               |
| --------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Id_Token_Error: Missing id_token`            | `openid` missing from the External Credential or principal Scope                                                                                          |
| Issuer error after login                      | Token Issuer must be `https://accounts.google.com`                                                                                                        |
| `redirect_uri_mismatch`                       | Callback URL from step 2 not added to the Google client                                                                                                   |
| 401 on callouts                               | Principal not authenticated or refresh token missing — revoke the app at myaccount.google.com → Security → Third-party connections and authenticate again |
| 403 `accessNotConfigured`                     | Drive API not enabled in the new Google project                                                                                                           |
| "no principal access"                         | Running user lacks `CFC_Google_Drive_Access`                                                                                                              |
| Transfers fail with "sharing the link failed" | The Google Workspace admin blocks sharing outside the domain. Allow it for this account, or turn `Share_With_Link__c` off                                 |
