# ADR-0012: Scope set once, relative return path for Connect

Date: 2026-11-05 · Status: Accepted (not yet verified live) · Refines ADR-0010 and ADR-0011

## Context

Connecting a second Google account (`CFC_Storage_1`, created by the app) ended on Google's generic page
"400. That's an error. The server cannot process the request because it is malformed." after sign-in.
The first account (made by hand in Setup) works. Findings:

- The app passed a **full URL** as `returnUrl` to `getOAuthCredentialAuthUrl`. Salesforce prefixes the
  value with `/`, so the start URL became `retURL=/https%3A%2F%2F…`: an invalid, long, double-encoded path
  carried through the whole OAuth round trip.
- `createCredentials` set `Scope` on the External Credential **and** the principal. Salesforce joins
  them, so every scope was sent twice (`openid …drive.file openid …drive.file`). Google accepts duplicate
  scopes, and the working hand-made credential has the same duplication, so this is not the likely cause,
  but it is still wrong and makes the request longer.
- Unauthenticated, Google answers every link variant with a normal 302 to sign-in, so the URL Salesforce
  builds is accepted at first. The 400 appears only after sign-in. Public reports of this exact page point
  to the browser side too: many signed-in Google accounts (large cookies), URL-rewriting privacy
  extensions, blocked cookies.

The night agent could not run the flow live (no browser session in the org).

## Decision

1. `returnUrl` is a **relative path without the leading `/`**: `lightning/n/[<ns>__]Cloud_Connector_Settings`
   (commit 5fb3cf1). Salesforce adds the `/`.
2. **Scope only on the External Credential** (Authentication Parameter `Scope`, from
   `StorageCredentialTemplate.scope`). The principal gets no parameters. One place to change, shared by
   all principals, no duplicated scopes.
3. The setup guide gets a troubleshooting row and owner re-test steps for this error.

## Consequences

- Credentials created before this change keep the principal Scope (harmless duplication). Admins may
  clear the principal Scope in Setup; nothing else is needed.
- If the 400 still occurs after the return-path fix in a clean Incognito window with only the target
  Google account, the next suspects are the Google consent screen (Testing mode / test users) and the
  Auth Provider settings; capture the full URL of the 400 page (browser history) for diagnosis.
