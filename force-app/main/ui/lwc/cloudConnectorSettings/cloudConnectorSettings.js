import { LightningElement } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getSettings from "@salesforce/apex/CloudConnectorAdminController.getSettings";
import saveSettings from "@salesforce/apex/CloudConnectorAdminController.saveSettings";
import getConnection from "@salesforce/apex/CloudConnectorAdminController.getConnection";
import getConnectUrl from "@salesforce/apex/CloudConnectorAdminController.getConnectUrl";
import testConnection from "@salesforce/apex/CloudConnectorAdminController.testConnection";

import TITLE from "@salesforce/label/c.CFC_Settings_Title";
import SECTION_MOVING from "@salesforce/label/c.CFC_Section_Moving";
import SECTION_STORAGE from "@salesforce/label/c.CFC_Section_Storage";
import SECTION_ACCOUNTS from "@salesforce/label/c.CFC_Section_Accounts";
import FIELD_ACTIVE from "@salesforce/label/c.CFC_Field_Active";
import HELP_ACTIVE from "@salesforce/label/c.CFC_Help_Active";
import FIELD_OBJECTS from "@salesforce/label/c.CFC_Field_Objects";
import FIELD_DELAY from "@salesforce/label/c.CFC_Field_Delay";
import FIELD_MAX_SIZE from "@salesforce/label/c.CFC_Field_Max_Size";
import HELP_MAX_SIZE from "@salesforce/label/c.CFC_Help_Max_Size";
import FIELD_MAX_ATTEMPTS from "@salesforce/label/c.CFC_Field_Max_Attempts";
import FIELD_DELETE from "@salesforce/label/c.CFC_Field_Delete";
import FIELD_SHARE from "@salesforce/label/c.CFC_Field_Share";
import HELP_SHARE from "@salesforce/label/c.CFC_Help_Share";
import FIELD_PROVIDER from "@salesforce/label/c.CFC_Field_Provider";
import FIELD_NAMED_CREDENTIAL from "@salesforce/label/c.CFC_Field_Named_Credential";
import FIELD_ROOT_FOLDER from "@salesforce/label/c.CFC_Field_Root_Folder";
import HELP_ROOT_FOLDER from "@salesforce/label/c.CFC_Help_Root_Folder";
import SAVE from "@salesforce/label/c.CFC_Save";
import CANCEL from "@salesforce/label/c.CFC_Cancel";
import SAVING from "@salesforce/label/c.CFC_Saving";
import SAVED from "@salesforce/label/c.CFC_Saved";
import SAVE_SLOW from "@salesforce/label/c.CFC_Save_Slow";
import READ_ONLY from "@salesforce/label/c.CFC_Read_Only";
import CONNECT from "@salesforce/label/c.CFC_Connect";
import RECONNECT from "@salesforce/label/c.CFC_Reconnect";
import TEST_CONNECTION from "@salesforce/label/c.CFC_Test_Connection";
import CONNECTION_OK from "@salesforce/label/c.CFC_Connection_Ok";
import UNLIMITED from "@salesforce/label/c.CFC_Unlimited";
import COL_ACCOUNT from "@salesforce/label/c.CFC_Col_Account";
import COL_CREDENTIAL from "@salesforce/label/c.CFC_Col_Credential";
import COL_TYPE from "@salesforce/label/c.CFC_Col_Type";
import COL_STATUS from "@salesforce/label/c.CFC_Col_Status";
import STATUS_CONNECTED from "@salesforce/label/c.CFC_Status_Connected";
import STATUS_NOT_CONNECTED from "@salesforce/label/c.CFC_Status_Not_Connected";
import NO_ACCOUNTS from "@salesforce/label/c.CFC_No_Accounts";
import ACCOUNTS_HELP from "@salesforce/label/c.CFC_Accounts_Help";
import LOADING from "@salesforce/label/c.CFC_Loading";
import REFRESH from "@salesforce/label/c.CFC_Refresh";

/** After Save, read settings back every SAVE_POLL_MS until they match, at most SAVE_MAX_POLLS times. */
export const SAVE_POLL_MS = 2000;
export const SAVE_MAX_POLLS = 15;

/** Fields the user edits; also used to compare saved vs. read-back values. */
const EDITABLE = [
    "active",
    "enabledObjects",
    "delayMinutes",
    "maxFileSizeMb",
    "maxAttempts",
    "deleteAfterVerify",
    "shareWithLink",
    "rootFolderId",
    "namedCredential",
    "provider"
];

export function formatBytes(bytes) {
    if (bytes === null || bytes === undefined) {
        return UNLIMITED;
    }
    const units = ["B", "KB", "MB", "GB", "TB"];
    let value = bytes;
    let unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
        value /= 1024;
        unit += 1;
    }
    return `${unit === 0 ? value : value.toFixed(1)} ${units[unit]}`;
}

function format(template, values) {
    return template.replace(/\{(\d+)\}/g, (match, index) => values[Number(index)] ?? match);
}

function normalize(settings) {
    const result = {};
    EDITABLE.forEach((key) => {
        let value = settings[key];
        if (key === "enabledObjects") {
            value = [...(value || [])].sort();
        } else if (typeof value === "string") {
            value = value.trim() === "" ? null : value.trim();
        } else if (value === undefined) {
            value = null;
        }
        result[key] = value;
    });
    return result;
}

export default class CloudConnectorSettings extends LightningElement {
    labels = {
        title: TITLE,
        sectionMoving: SECTION_MOVING,
        sectionStorage: SECTION_STORAGE,
        sectionAccounts: SECTION_ACCOUNTS,
        fieldActive: FIELD_ACTIVE,
        helpActive: HELP_ACTIVE,
        fieldObjects: FIELD_OBJECTS,
        fieldDelay: FIELD_DELAY,
        fieldMaxSize: FIELD_MAX_SIZE,
        helpMaxSize: HELP_MAX_SIZE,
        fieldMaxAttempts: FIELD_MAX_ATTEMPTS,
        fieldDelete: FIELD_DELETE,
        fieldShare: FIELD_SHARE,
        helpShare: HELP_SHARE,
        fieldProvider: FIELD_PROVIDER,
        fieldNamedCredential: FIELD_NAMED_CREDENTIAL,
        fieldRootFolder: FIELD_ROOT_FOLDER,
        helpRootFolder: HELP_ROOT_FOLDER,
        save: SAVE,
        cancel: CANCEL,
        saving: SAVING,
        readOnly: READ_ONLY,
        testConnection: TEST_CONNECTION,
        noAccounts: NO_ACCOUNTS,
        accountsHelp: ACCOUNTS_HELP,
        loading: LOADING,
        refresh: REFRESH
    };

    columns = [
        { label: COL_ACCOUNT, fieldName: "name" },
        { label: COL_CREDENTIAL, fieldName: "externalCredential" },
        { label: COL_TYPE, fieldName: "type" },
        { label: COL_STATUS, fieldName: "statusLabel" },
        {
            type: "button",
            initialWidth: 140,
            typeAttributes: {
                label: { fieldName: "actionLabel" },
                name: "connect",
                variant: "brand",
                disabled: { fieldName: "actionDisabled" }
            }
        }
    ];

    saved;
    draft;
    canEdit = false;
    supportedObjects = [];
    providerOptions = [];

    connection;
    accountResult;
    accountError;

    loadError;
    isLoading = true;
    isSaving = false;
    isTesting = false;
    isConnecting = false;

    savePollTimer;
    savePolls = 0;
    pendingSave;

    connectedCallback() {
        this.loadAll();
    }

    disconnectedCallback() {
        this.stopSavePolling();
    }

    async loadAll() {
        this.isLoading = true;
        await Promise.all([this.loadSettings(), this.loadConnection()]);
        this.isLoading = false;
    }

    async loadSettings() {
        try {
            const data = await getSettings();
            this.applySettings(data);
            this.loadError = undefined;
        } catch (e) {
            this.loadError = this.errorMessage(e);
        }
    }

    applySettings(data) {
        this.saved = normalize(data);
        this.draft = { ...this.saved, enabledObjects: [...this.saved.enabledObjects] };
        this.canEdit = data.canEdit === true;
        this.supportedObjects = data.supportedObjects || [];
        this.providerOptions = data.providers || [];
    }

    async loadConnection() {
        try {
            this.connection = await getConnection();
        } catch (e) {
            this.connection = { principals: [], error: this.errorMessage(e) };
        }
    }

    // ---------- view state ----------

    get hasSettings() {
        return !!this.draft;
    }

    get isReadOnly() {
        return !this.canEdit;
    }

    get objectOptions() {
        return this.supportedObjects.map((name) => ({ label: name, value: name }));
    }

    get isDirty() {
        return !!this.draft && JSON.stringify(normalize(this.draft)) !== JSON.stringify(this.saved);
    }

    get saveDisabled() {
        return this.isReadOnly || this.isSaving || !this.isDirty;
    }

    get cancelDisabled() {
        return this.isSaving || !this.isDirty;
    }

    get accountRows() {
        const principals = this.connection?.principals || [];
        return principals.map((principal) => ({
            ...principal,
            statusLabel: principal.configured ? STATUS_CONNECTED : STATUS_NOT_CONNECTED,
            actionLabel: principal.configured ? RECONNECT : CONNECT,
            actionDisabled: !principal.canConnect || this.isReadOnly || this.isConnecting
        }));
    }

    get hasAccounts() {
        return this.accountRows.length > 0;
    }

    get connectionError() {
        return this.connection?.error;
    }

    get showNoAccounts() {
        return !!this.connection && !this.connection.error && !this.hasAccounts;
    }

    get testDisabled() {
        return this.isTesting;
    }

    // ---------- editing ----------

    handleToggle(event) {
        this.setDraft(event.target.name, event.target.checked);
    }

    handleNumber(event) {
        const raw = event.target.value;
        this.setDraft(event.target.name, raw === "" || raw === null ? null : Number(raw));
    }

    handleText(event) {
        this.setDraft(event.target.name, event.target.value);
    }

    handleObjects(event) {
        this.setDraft("enabledObjects", [...event.detail.value]);
    }

    setDraft(name, value) {
        this.draft = { ...this.draft, [name]: value };
    }

    handleCancel() {
        this.draft = { ...this.saved, enabledObjects: [...this.saved.enabledObjects] };
    }

    // ---------- save ----------

    async handleSave() {
        const inputs = [...this.template.querySelectorAll("[data-validate]")];
        const valid = inputs.reduce((ok, input) => input.reportValidity() && ok, true);
        if (!valid) {
            return;
        }
        this.isSaving = true;
        this.pendingSave = normalize(this.draft);
        try {
            await saveSettings({ settingsJson: JSON.stringify(this.draft) });
            this.toast(SAVING, "info");
            this.savePolls = 0;
            this.scheduleSaveCheck();
        } catch (e) {
            this.isSaving = false;
            this.toast(this.errorMessage(e), "error");
        }
    }

    /** Settings are deployed asynchronously; read them back until they show the new values. */
    scheduleSaveCheck() {
        this.stopSavePolling();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.savePollTimer = setTimeout(() => this.checkSaved(), SAVE_POLL_MS);
    }

    async checkSaved() {
        this.savePolls += 1;
        try {
            const data = await getSettings();
            if (JSON.stringify(normalize(data)) === JSON.stringify(this.pendingSave)) {
                this.applySettings(data);
                this.finishSave(SAVED, "success");
                this.loadConnection();
                return;
            }
        } catch (e) {
            // Keep trying until the limit; a single failed read is not a failed save.
        }
        if (this.savePolls >= SAVE_MAX_POLLS) {
            this.finishSave(SAVE_SLOW, "warning");
            return;
        }
        this.scheduleSaveCheck();
    }

    finishSave(message, variant) {
        this.isSaving = false;
        this.pendingSave = undefined;
        this.stopSavePolling();
        this.toast(message, variant);
    }

    stopSavePolling() {
        if (this.savePollTimer) {
            clearTimeout(this.savePollTimer);
            this.savePollTimer = undefined;
        }
    }

    // ---------- accounts ----------

    async handleRowAction(event) {
        const row = event.detail.row;
        this.isConnecting = true;
        try {
            const url = await getConnectUrl({ principalKey: row.key });
            window.open(url, "_self");
        } catch (e) {
            this.toast(this.errorMessage(e), "error");
        } finally {
            this.isConnecting = false;
        }
    }

    async handleTestConnection() {
        this.isTesting = true;
        this.accountResult = undefined;
        this.accountError = undefined;
        try {
            const account = await testConnection();
            this.accountResult = format(CONNECTION_OK, [
                account.email || account.displayName || "",
                formatBytes(account.usageBytes ?? 0),
                formatBytes(account.limitBytes)
            ]);
        } catch (e) {
            this.accountError = this.errorMessage(e);
        } finally {
            this.isTesting = false;
        }
    }

    handleRefresh() {
        this.loadAll();
    }

    // ---------- helpers ----------

    errorMessage(error) {
        return error?.body?.message || error?.message || String(error);
    }

    toast(message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: TITLE, message, variant }));
    }
}
