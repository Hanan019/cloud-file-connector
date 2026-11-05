# ADR-0004: Auth through Named Credential + External Credential (named principal)

Date: 2026-11-05 · Status: Accepted · See ADR-0007 (dedicated assets)

## Context

The job runs as an integration identity, not as each user. Tokens must refresh without user action.

## Decision

- Auth Provider `Google_Drive_Auth` (OpenID Connect), External Credential `Google_Drive_EC`
  with Named Principal `IntegrationUser`, Named Credential `Google_Drive` (`https://www.googleapis.com`).
- Scope `openid https://www.googleapis.com/auth/drive.file` on the External Credential **and** its principal
  (the EC scope replaces the Auth Provider default scopes — missing `openid` caused "Missing id_token").
- Token Issuer `https://accounts.google.com`.
- Apex calls `callout:` + the Named Credential name from settings — never a hard-coded name.
- These components contain per-org secrets, so they are set up per org (`docs/SETUP_GOOGLE_DRIVE.md`),
  not shipped in the package.

## Consequences

- Each subscriber org needs a one-time setup (≈ 15 min), which we document step by step.
- The job's running user needs principal access via a permission set `Cloud_Connector_Admin` — every user who uploads files, because the job runs as the uploader (ADR-0008).
