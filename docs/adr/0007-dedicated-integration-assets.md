# ADR-0007: Dedicated integration assets

Date: 2026-11-05 · Status: Accepted

## Context

The dev org (MySDO) also has an older, unrelated integration (a Data 360 document project from
2026-09) with its own credentials: `DocumentAI_Callout`, `GoogleWorkspaceAuthProvider`. Sharing an OAuth
client, Auth Provider or Named Credential across apps couples them: revoking, re-scoping or rotating one
breaks the other, and audit logs mix both apps' traffic.

## Decision

This app uses only the assets created for it (2026-11-02, slice 0) and nothing from other integrations:

| Asset                           | Name                                         | Where                           |
| ------------------------------- | -------------------------------------------- | ------------------------------- |
| Google OAuth client             | created for this app only                    | Google Cloud console            |
| Auth Provider                   | `Google_Drive_Auth`                          | `unpackaged/google-drive-auth/` |
| External Credential + principal | `Google_Drive_EC` / `IntegrationUser`        | `unpackaged/google-drive-auth/` |
| Named Credential                | `Google_Drive`                               | `unpackaged/google-drive-auth/` |
| Principal access permission set | `Cloud_Connector_Admin`                      | `unpackaged/google-drive-auth/` |
| Settings                        | `Default.Named_Credential__c = Google_Drive` | `force-app`                     |

Code never names a credential; it reads `Named_Credential__c` (CLAUDE.md rule 1).

## Consequences

- Never point this app at another integration's credentials (e.g. `DocumentAI_Callout`,
  `GoogleWorkspaceAuthProvider`, `GoogleWebDataConnector`), and never let other apps use ours.
- Subscriber orgs create their own OAuth client and these assets (`docs/SETUP_GOOGLE_DRIVE.md`).
