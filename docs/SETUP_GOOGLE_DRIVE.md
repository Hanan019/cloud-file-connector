# Google Drive setup (per org)

One-time setup an admin does in each org. Takes about 15 minutes. Reference copies (without secrets)
are in `unpackaged/google-drive-auth/`.

## 1. Google Cloud

1. Create a project, enable **Google Drive API**.
2. OAuth consent screen: External, scopes `openid` and `.../auth/drive.file`. Publish it
   (Testing mode expires refresh tokens after 7 days).
3. Create an OAuth client of type **Web application**. Redirect URI = the Auth Provider callback URL
   from step 2.4 below.

## 2. Salesforce: Auth Provider

Setup → Auth. Providers → New → **Open ID Connect**

| Field                                  | Value                                                                             |
| -------------------------------------- | --------------------------------------------------------------------------------- |
| Name                                   | `Google_Drive_Auth`                                                               |
| Consumer Key / Secret                  | Google OAuth client id / secret                                                   |
| Authorize Endpoint URL                 | `https://accounts.google.com/o/oauth2/v2/auth?access_type=offline&prompt=consent` |
| Token Endpoint URL                     | `https://oauth2.googleapis.com/token`                                             |
| User Info Endpoint URL                 | `https://openidconnect.googleapis.com/v1/userinfo`                                |
| Token Issuer                           | `https://accounts.google.com`                                                     |
| Default Scopes                         | `openid https://www.googleapis.com/auth/drive.file`                               |
| Use Proof Key for Code Exchange (PKCE) | checked                                                                           |

Save, then copy the **Callback URL** into the Google OAuth client's redirect URIs.

## 3. External Credential

Setup → Named Credentials → External Credentials → New

- Name `Google_Drive_EC`, Protocol OAuth 2.0, Flow Browser Flow, Auth Provider `Google_Drive_Auth`.
- **Scope:** `openid https://www.googleapis.com/auth/drive.file` (space-separated, must include `openid`).
- Principals → New: Name `IntegrationUser`, type Named Principal, same Scope.

## 4. Named Credential

Named Credentials → New: Name `Google_Drive`, URL `https://www.googleapis.com`,
External Credential `Google_Drive_EC`, Generate Authorization Header checked.

## 5. Permissions and authenticate

1. Assign permission set `Cloud_Connector_Admin` (has principal access to `Google_Drive_EC-IntegrationUser`)
   to the admin and the user that runs the transfer jobs.
2. External Credential → Principals → `IntegrationUser` → **Authenticate** → log in with the integration Google account.
3. Status should show **Configured**.

## 6. Verify

Run `scripts/apex/smoke-test-drive.apex` (or `npm run smoke`). Expect `SMOKE 200` with the Google user.

## Troubleshooting

| Symptom                            | Cause / fix                                                                                                                                               |
| ---------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Id_Token_Error: Missing id_token` | `openid` missing from the External Credential or principal Scope                                                                                          |
| Issuer error after login           | Token Issuer must be `https://accounts.google.com`                                                                                                        |
| 401 on callouts                    | Principal not authenticated or refresh token missing — revoke the app at myaccount.google.com → Security → Third-party connections and authenticate again |
| 403 `accessNotConfigured`          | Drive API not enabled in the Google project                                                                                                               |
| "no principal access"              | Running user lacks `Cloud_Connector_Admin`                                                                                                                |
