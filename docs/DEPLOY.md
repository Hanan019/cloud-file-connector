# Deploy the app to your org

Two ways, depending on what you need:

| You want to…                            | Use                                                 |
| --------------------------------------- | --------------------------------------------------- |
| Try or use the app                      | **A. Install the package** (no code, no tools)      |
| Work on the code, or run it from source | **B. Deploy from source** to your own Developer org |

Either way, each org then does its own Google setup once (section C). Keys and secrets are never in this
repository; every org creates its own in Setup.

## A. Install the package

The current version is a **beta**: it installs only in Developer Edition orgs and sandboxes, not production.
Ask the repository owner for the latest install link (it starts with
`https://login.salesforce.com/packaging/installPackage.apexp?p0=04t…`).

1. Open the link, log in to the target org, choose **Install for Admins Only** → **Install**.
2. Assign yourself the **Cloud File Connector Admin** permission set (Setup → Users → your user →
   Permission Set Assignments). Users who attach files get **Cloud File Connector User**.
3. Continue with section C.

## B. Deploy from source (developers)

Use a **Developer Edition org of your own** (sign up free at developer.salesforce.com/signup). Never use the
packaging org, a production org or someone else's org for development.

Prerequisites: Git, Node.js 20+, [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli)
(`sf`), VS Code with the Salesforce Extension Pack (recommended).

```bash
git clone https://github.com/Hanan019/cloud-file-connector.git
cd cloud-file-connector
npm ci                                                   # tools + pre-commit hooks

sf org login web --alias my-dev --set-default            # your Developer Edition org
npm run deploy                                           # deploys force-app to your default org
sf org assign permset --name Cloud_File_Connector_Admin  # admin access for you
npm run test:apex                                        # all Apex tests should pass
npm run test:unit                                        # LWC (Jest) tests, no org needed
```

The npm scripts use your **default org** (`--set-default` above, or `sf config set target-org <alias>`),
so they never touch anyone else's org.

**Your settings are kept.** `npm run deploy` leaves the global settings (e.g. **Move files automatically**) and the
credential slots of connected accounts as they are in your org. It installs them only when they don't exist yet.

- Use `npm run deploy`, not `sf project deploy start --source-dir force-app` or a deploy of the whole folder from
  VS Code: those reset both to factory values.
- If you changed those files on purpose (`customMetadata`, `namedCredentials`, `externalCredentials`), run
  `npm run deploy -- --reset-settings`. Then check the Settings tab and reconnect your accounts.

## C. Google Drive setup (once per org)

Follow [SETUP_GOOGLE_DRIVE.md](SETUP_GOOGLE_DRIVE.md):

1. Your own Google Cloud project + OAuth client (don't share one between orgs or developers).
2. Salesforce **Auth Provider** with that client.
3. App Launcher → **Cloud Connector** → **Settings**: add a storage account, Connect, pick the objects.
4. Add the **Cloud Files** card to the record pages of those objects.
5. Attach a file to a record and watch it move.

## Troubleshooting

See the table at the end of [SETUP_GOOGLE_DRIVE.md](SETUP_GOOGLE_DRIVE.md#troubleshooting). Deploy errors
about a missing field or "No such column" in tests usually mean the **Cloud File Connector Admin** permission
set isn't assigned to you yet.
