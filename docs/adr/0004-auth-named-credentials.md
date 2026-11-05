# ADR-0004: Auth through Named Credential + External Credential (named principal)

Date: 2026-11-05 · Status: Accepted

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
- Users need principal access via the `Cloud_Connector_Admin` permission set for the job's running user.
