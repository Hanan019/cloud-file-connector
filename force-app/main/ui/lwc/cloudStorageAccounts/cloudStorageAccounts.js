import { LightningElement, api } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import LightningConfirm from "lightning/confirm";
import CloudAccountModal from "c/cloudAccountModal";
import { formatBytes, formatLabel, errorMessage } from "c/cloudConnectorUtils";

import getAccounts from "@salesforce/apex/CloudConnectorAdminController.getAccounts";
import prepareAccount from "@salesforce/apex/CloudConnectorAdminController.prepareAccount";
import registerAccount from "@salesforce/apex/CloudConnectorAdminController.registerAccount";
import getConnectUrl from "@salesforce/apex/CloudConnectorAdminController.getConnectUrl";
import disconnectAccount from "@salesforce/apex/CloudConnectorAdminController.disconnectAccount";
import removeAccount from "@salesforce/apex/CloudConnectorAdminController.removeAccount";
import releaseAccountCredentials from "@salesforce/apex/CloudConnectorAdminController.releaseAccountCredentials";
import testAccount from "@salesforce/apex/CloudConnectorAdminController.testAccount";

import SECTION_ACCOUNTS from "@salesforce/label/c.CFC_Section_Accounts";
import ACCOUNTS_HELP from "@salesforce/label/c.CFC_Accounts_Help";
import ACCESS_HELP from "@salesforce/label/c.CFC_Access_Help";
import ADD_ACCOUNT from "@salesforce/label/c.CFC_Add_Account";
import ACCOUNTS_LIMIT from "@salesforce/label/c.CFC_Accounts_Limit";
import NO_ACCOUNTS from "@salesforce/label/c.CFC_No_Accounts";
import CONNECT from "@salesforce/label/c.CFC_Connect";
import RECONNECT from "@salesforce/label/c.CFC_Reconnect";
import DISCONNECT from "@salesforce/label/c.CFC_Disconnect";
import REMOVE from "@salesforce/label/c.CFC_Remove";
import TEST_CONNECTION from "@salesforce/label/c.CFC_Test_Connection";
import CONNECTION_OK from "@salesforce/label/c.CFC_Connection_Ok";
import ACCOUNT_ADDED from "@salesforce/label/c.CFC_Account_Added";
import ACCOUNT_REMOVED from "@salesforce/label/c.CFC_Account_Removed";
import DISCONNECTED from "@salesforce/label/c.CFC_Disconnected";
import CONFIRM_DISCONNECT from "@salesforce/label/c.CFC_Confirm_Disconnect";
import CONFIRM_REMOVE from "@salesforce/label/c.CFC_Confirm_Remove";
import COL_ACCOUNT from "@salesforce/label/c.CFC_Col_Account";
import COL_PROVIDER from "@salesforce/label/c.CFC_Col_Provider";
import COL_EMAIL from "@salesforce/label/c.CFC_Col_Email";
import COL_STATUS from "@salesforce/label/c.CFC_Col_Status";
import COL_OBJECTS from "@salesforce/label/c.CFC_Col_Objects";
import STATUS_CONNECTED from "@salesforce/label/c.CFC_Status_Connected";
import STATUS_NOT_CONNECTED from "@salesforce/label/c.CFC_Status_Not_Connected";
import LOADING from "@salesforce/label/c.CFC_Loading";

/**
 * Storage accounts card: list with sign-in status, Add (up to maxAccounts), Connect/Reconnect,
 * Disconnect, Test connection and Remove. Fires "accountschange" after the list changes.
 */
export default class CloudStorageAccounts extends LightningElement {
    @api canEdit = false;
    @api maxAccounts = 3;
    /** [{ label, value }] providers for the Add dialog. */
    @api providers = [];

    labels = {
        title: SECTION_ACCOUNTS,
        help: ACCOUNTS_HELP,
        accessHelp: ACCESS_HELP,
        add: ADD_ACCOUNT,
        noAccounts: NO_ACCOUNTS,
        loading: LOADING
    };

    columns = [
        { label: COL_ACCOUNT, fieldName: "name" },
        { label: COL_PROVIDER, fieldName: "providerLabel" },
        { label: COL_EMAIL, fieldName: "email" },
        {
            label: COL_STATUS,
            fieldName: "statusLabel",
            cellAttributes: { iconName: { fieldName: "statusIcon" }, iconPosition: "left" }
        },
        { label: COL_OBJECTS, fieldName: "objectCount", type: "number", initialWidth: 100 },
        { type: "action", typeAttributes: { rowActions: (row, done) => done(this.rowActions(row)) } }
    ];

    accounts = [];
    error;
    isLoading = false;
    isBusy = false;
    testResult;

    connectedCallback() {
        this.load();
    }

    /** Reloads the list (called by the parent after other changes). */
    @api
    async load() {
        this.isLoading = true;
        try {
            const accounts = await getAccounts();
            this.accounts = (accounts || []).map((account) => ({
                ...account,
                statusLabel: account.connected ? STATUS_CONNECTED : STATUS_NOT_CONNECTED,
                statusIcon: account.connected ? "utility:success" : "utility:warning"
            }));
            this.error = undefined;
            const connected = this.accounts.filter((account) => account.connected).length;
            this.dispatchEvent(new CustomEvent("accountsload", { detail: { count: this.accounts.length, connected } }));
        } catch (e) {
            this.error = errorMessage(e);
        } finally {
            this.isLoading = false;
        }
    }

    get hasAccounts() {
        return this.accounts.length > 0;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && !this.hasAccounts;
    }

    get limitText() {
        return formatLabel(ACCOUNTS_LIMIT, [this.accounts.length, this.maxAccounts]);
    }

    get addDisabled() {
        return !this.canEdit || this.isBusy || this.accounts.length >= this.maxAccounts;
    }

    rowActions(row) {
        const actions = [{ label: TEST_CONNECTION, name: "test" }];
        if (this.canEdit && row.canConnect) {
            actions.unshift({ label: row.connected ? RECONNECT : CONNECT, name: "connect" });
        }
        if (this.canEdit && row.connected) {
            actions.push({ label: DISCONNECT, name: "disconnect" });
        }
        if (this.canEdit) {
            actions.push({ label: REMOVE, name: "remove", disabled: row.objectCount > 0 });
        }
        return actions;
    }

    // ---------- add ----------

    async handleAdd() {
        if (this.isBusy) {
            return;
        }
        this.isBusy = true;
        let input;
        try {
            input = await CloudAccountModal.open({ size: "small", providers: this.providers });
        } finally {
            this.isBusy = false;
        }
        if (!input) {
            return;
        }
        await this.run(async () => {
            // Two calls on purpose: credentials (setup objects) and the account record can't share a
            // transaction (mixed DML, ADR-0011).
            const setup = await prepareAccount(input);
            try {
                await registerAccount({ ...input, namedCredential: setup.namedCredential });
            } catch (e) {
                // Don't leave unregistered credentials behind; they would use up a CFC_Storage_<n> name.
                await releaseAccountCredentials({ namedCredential: setup.namedCredential }).catch(() => {});
                throw e;
            }
            this.toast(ACCOUNT_ADDED, "success");
        });
    }

    // ---------- row actions ----------

    async handleRowAction(event) {
        if (this.isBusy) {
            return;
        }
        const { action, row } = event.detail;
        switch (action.name) {
            case "connect":
                await this.connect(row);
                break;
            case "disconnect":
                await this.disconnect(row);
                break;
            case "test":
                await this.test(row);
                break;
            case "remove":
                await this.remove(row);
                break;
            default:
        }
    }

    async connect(row) {
        try {
            const url = await getConnectUrl({ accountId: row.id });
            window.open(url, "_self");
        } catch (e) {
            this.toast(errorMessage(e), "error");
        }
    }

    async disconnect(row) {
        const confirmed = await LightningConfirm.open({
            message: formatLabel(CONFIRM_DISCONNECT, [row.name]),
            label: DISCONNECT,
            theme: "warning"
        });
        if (confirmed) {
            await this.run(async () => {
                await disconnectAccount({ accountId: row.id });
                this.toast(DISCONNECTED, "success");
            });
        }
    }

    async remove(row) {
        const confirmed = await LightningConfirm.open({
            message: formatLabel(CONFIRM_REMOVE, [row.name]),
            label: REMOVE,
            theme: "warning"
        });
        if (confirmed) {
            await this.run(async () => {
                // Record first, then the app-created credentials, in separate transactions (ADR-0011).
                const credential = await removeAccount({ accountId: row.id });
                if (credential) {
                    await releaseAccountCredentials({ namedCredential: credential });
                }
                this.toast(ACCOUNT_REMOVED, "success");
            });
        }
    }

    async test(row) {
        this.testResult = undefined;
        try {
            const account = await testAccount({ accountId: row.id });
            this.testResult = formatLabel(CONNECTION_OK, [
                account.email || account.displayName || "",
                formatBytes(account.usageBytes ?? 0),
                formatBytes(account.limitBytes)
            ]);
            this.toast(this.testResult, "success");
            this.load();
        } catch (e) {
            this.toast(`${row.name}: ${errorMessage(e)}`, "error");
        }
    }

    // ---------- helpers ----------

    /** Runs a change, then reloads and tells the parent; shows errors as toasts. */
    async run(change) {
        this.isBusy = true;
        try {
            await change();
        } catch (e) {
            this.toast(errorMessage(e), "error");
        } finally {
            this.isBusy = false;
        }
        await this.load();
        this.dispatchEvent(new CustomEvent("accountschange"));
    }

    toast(message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: SECTION_ACCOUNTS, message, variant }));
    }
}
