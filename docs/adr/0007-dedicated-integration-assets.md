# ADR-0007: Dedicated integration assets

Date: 2026-11-05 · Status: Accepted · Supersedes the asset names in ADR-0004

## Context

The dev org (MySDO) already has other integrations with their own credentials (for example
`DocumentAI_Callout` and `GoogleWorkspaceAuthProvider` from a Data 360 document project). Sharing an OAuth
client, Auth Provider or Named Credential across apps couples them: revoking, re-scoping or rotating one
breaks the other, and audit logs mix both apps' traffic.

## Decision

This app uses only assets created for it, all prefixed `CFC_`:

| Asset                               | Name                                                                          | Where                               |
| ----------------------------------- | ----------------------------------------------------------------------------- | ----------------------------------- |
| Google Cloud project + OAuth client | new, used by nothing else                                                     | Google Cloud console                |
| Auth Provider                       | `CFC_Google_Drive_Auth`                                                       | `unpackaged/cfc-google-drive-auth/` |
| External Credential + principal     | `CFC_Google_Drive_EC` / `IntegrationUser`                                     | `unpackaged/cfc-google-drive-auth/` |
| Named Credential                    | `CFC_Google_Drive`                                                            | `unpackaged/cfc-google-drive-auth/` |
| Principal access permission set     | `CFC_Google_Drive_Access`                                                     | `unpackaged/cfc-google-drive-auth/` |
| Settings                            | `Cloud_Connector_Setting__mdt.Default.Named_Credential__c = CFC_Google_Drive` | `force-app`                         |

Code never names a credential; it reads `Named_Credential__c` (CLAUDE.md rule 1).

## Consequences

- Each org creates a new Google OAuth client and the `CFC_` assets (`docs/SETUP_GOOGLE_DRIVE.md`).
- The earlier `Google_Drive*` assets and `unpackaged/google-drive-auth/` stay only until `CFC_Google_Drive`
  passes the smoke test in MySDO, then they are removed from the repo and the org.
- Never point this app at another integration's credentials, and never reuse ours elsewhere.
