# UI review — 2026-11-16

Branch `feature/ui-improvements` (base `feature/multi-account`). Jest, ESLint and Prettier pass.
**Not verified in an org** (no org login during the review): deploy to MySDO and check the items below.

## Done

### Cloud Files card (`cloudFileList`)

| Change                                                                                                   | Why                                                                      |
| -------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| Status as a badge with icon (Pending ↻, Failed ⚠, Skipped ℹ) instead of a grey text suffix               | Status visible at a glance; text + icon, so color is not the only signal |
| Failed/Skipped reason shown as text under the file (2-line clamp, full text in tooltip)                  | Was only a `title` tooltip: invisible on touch devices and to many users |
| Date falls back to `CreatedDate` for files not moved yet                                                 | Pending/Failed rows had no date                                          |
| First 10 files, then **View all (n)** / **Show less**; title shows `200+` at the server limit            | Long lists pushed the record page down; count was silently capped        |
| Toast after upload ("n file(s) uploaded…")                                                               | No feedback after upload                                                 |
| Background polls don't show the spinner                                                                  | Spinner flashed over the list every 5 s while files moved                |
| "Some files are still moving. Click Refresh…" after polling stops                                        | Polling stopped silently after 3 minutes                                 |
| Preview dialog: header close (X) button, focus moves to Close on open and back to the file link on close | Keyboard and screen-reader users lost their place                        |
| Files without an embeddable preview open in cloud storage in a new tab                                   | Clicking showed an empty iframe                                          |

### Settings tab

| Change                                                                                                                                                                    | Why                                                                                                       |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| **Get started** card (admins only) with the 5 steps in order, done/to-do icons, link to Setup > Auth Providers; hides once an account is connected and an object is added | First-run order (Auth Provider → Add account → Connect → Add object → record page) was not shown anywhere |
| Warning in the global settings card while **Move files automatically** is off (saved value)                                                                               | Most common "nothing happens" cause, easy to miss                                                         |
| Account status column has an icon (success / warning)                                                                                                                     | Status by text only, hard to scan                                                                         |
| Clear empty states: "No storage accounts yet. Click Add account…", "No objects yet. Click Add object…"                                                                    | Old text "No accounts found for this named credential." was a leftover and confusing                      |
| Add account dialog: "no Auth Provider" message has `role="alert"` and a link to Setup > Auth Providers                                                                    | Admin had to find the Setup page alone                                                                    |

Child cards now fire `accountsload` `{count, connected}` and `objectsload` `{count}` after each load so the
container can drive the steps without extra server calls. All new text is in Custom Labels (`CFC_*`).

## Check in the org

1. Deploy `force-app` to MySDO (`npm run deploy`).
2. Settings tab with no accounts: Get started card, step icons, Auth Providers link opens Setup in a new tab.
3. Turn **Move files automatically** off/on and save: warning shows/hides after the read-back.
4. Accounts table: status icons render in the Status column.
5. Record page: upload 2 files → toast; Pending badges; no spinner flashing; link appears when moved.
6. A Failed/Skipped row shows its reason; more than 10 files shows View all.
7. Preview: Tab/Enter on a file opens it, focus is on Close; Escape/X/Close return focus to the link.
8. `lightning-badge` with icon and `slds-line-clamp_small` look right at narrow width (utility bar / mobile).
9. Existing files card: estimate an object → counts and reasons; Move asks for confirmation and states what happens to
   the files; progress moves; reload the page during a run → progress is still there; Stop → "Stopping", then
   "stopped after …" within a few minutes.

## Ideas not done

| Idea                                                        | Reason not done                                                                               |
| ----------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| Replace the hand-built preview modal with `LightningModal`  | Full focus trap for free, but a rewrite of working code; the focus fixes cover the main gap   |
| Sort/filter in the Cloud Files card (name, size, status)    | Newest first fits a record page; worth it only with real user feedback                        |
| "Retry" action for Failed files                             | Needs Apex (re-enqueue, permission check) and the retry job from the roadmap; out of UI scope |
| Warn in Objects when its account is not connected           | Needs `connected` on object rows from Apex (`ObjectSettingService`); small follow-up          |
| Mark the record-page step done                              | FlexiPages only readable via Tooling API (ADR-0014)                                           |
| Card property for page size (App Builder)                   | Adds config surface for little gain; 10 is a sensible default                                 |
| Drop the green "Connected as…" text under the accounts card | Duplicates the toast, but harmless and stays visible; left as is                              |
