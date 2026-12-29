import { LightningElement } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { errorMessage, AUTH_PROVIDERS_URL } from "c/cloudConnectorUtils";
import getSettings from "@salesforce/apex/CloudConnectorAdminController.getSettings";
import saveSettings from "@salesforce/apex/CloudConnectorAdminController.saveSettings";
import setRetrySchedule from "@salesforce/apex/CloudConnectorAdminController.setRetrySchedule";

import TITLE from "@salesforce/label/c.CFC_Settings_Title";
import SECTION_MOVING from "@salesforce/label/c.CFC_Section_Moving";
import FIELD_ACTIVE from "@salesforce/label/c.CFC_Field_Active";
import HELP_ACTIVE from "@salesforce/label/c.CFC_Help_Active";
import FIELD_DELAY from "@salesforce/label/c.CFC_Field_Delay";
import FIELD_MAX_SIZE from "@salesforce/label/c.CFC_Field_Max_Size";
import HELP_MAX_SIZE from "@salesforce/label/c.CFC_Help_Max_Size";
import FIELD_MAX_ATTEMPTS from "@salesforce/label/c.CFC_Field_Max_Attempts";
import FIELD_DELETE from "@salesforce/label/c.CFC_Field_Delete";
import FIELD_SHARE from "@salesforce/label/c.CFC_Field_Share";
import HELP_SHARE from "@salesforce/label/c.CFC_Help_Share";
import SAVE from "@salesforce/label/c.CFC_Save";
import CANCEL from "@salesforce/label/c.CFC_Cancel";
import SAVING from "@salesforce/label/c.CFC_Saving";
import SAVED from "@salesforce/label/c.CFC_Saved";
import SAVE_SLOW from "@salesforce/label/c.CFC_Save_Slow";
import READ_ONLY from "@salesforce/label/c.CFC_Read_Only";
import LOADING from "@salesforce/label/c.CFC_Loading";
import REFRESH from "@salesforce/label/c.CFC_Refresh";
import INACTIVE_WARNING from "@salesforce/label/c.CFC_Inactive_Warning";
import SETUP_TITLE from "@salesforce/label/c.CFC_Setup_Title";
import SETUP_INTRO from "@salesforce/label/c.CFC_Setup_Intro";
import SETUP_OPEN_AUTH from "@salesforce/label/c.CFC_Setup_Open_Auth";
import STEP_AUTH from "@salesforce/label/c.CFC_Setup_Step_Auth";
import STEP_ACCOUNT from "@salesforce/label/c.CFC_Setup_Step_Account";
import STEP_CONNECT from "@salesforce/label/c.CFC_Setup_Step_Connect";
import STEP_OBJECT from "@salesforce/label/c.CFC_Setup_Step_Object";
import STEP_PAGE from "@salesforce/label/c.CFC_Setup_Step_Page";
import STEP_DONE from "@salesforce/label/c.CFC_Step_Done";
import STEP_TODO from "@salesforce/label/c.CFC_Step_Todo";
import FIELD_AUTO_RETRY from "@salesforce/label/c.CFC_Field_Auto_Retry";
import HELP_AUTO_RETRY from "@salesforce/label/c.CFC_Help_Auto_Retry";
import AUTO_RETRY_ON from "@salesforce/label/c.CFC_Auto_Retry_On";
import AUTO_RETRY_OFF from "@salesforce/label/c.CFC_Auto_Retry_Off";

/** After Save, read settings back every SAVE_POLL_MS until they match, at most SAVE_MAX_POLLS times. */
export const SAVE_POLL_MS = 2000;
export const SAVE_MAX_POLLS = 15;

/** Global switches the user edits; also used to compare saved vs. read-back values. */
const EDITABLE = ["active", "delayMinutes", "maxFileSizeMb", "maxAttempts", "deleteAfterVerify", "shareWithLink"];

function normalize(settings) {
    const result = {};
    EDITABLE.forEach((key) => {
        let value = settings[key];
        if (typeof value === "string") {
            value = value.trim() === "" ? null : value.trim();
        } else if (value === undefined) {
            value = null;
        }
        result[key] = value;
    });
    return result;
}

/**
 * Settings tab of the Cloud Connector app: global switches (saved to custom metadata, ADR-0009), plus the
 * storage accounts and objects cards (records, ADR-0011) and, for admins, the existing files card (ADR-0017).
 */
export default class CloudConnectorSettings extends LightningElement {
    labels = {
        title: TITLE,
        sectionMoving: SECTION_MOVING,
        fieldActive: FIELD_ACTIVE,
        helpActive: HELP_ACTIVE,
        fieldDelay: FIELD_DELAY,
        fieldMaxSize: FIELD_MAX_SIZE,
        helpMaxSize: HELP_MAX_SIZE,
        fieldMaxAttempts: FIELD_MAX_ATTEMPTS,
        fieldDelete: FIELD_DELETE,
        fieldShare: FIELD_SHARE,
        fieldAutoRetry: FIELD_AUTO_RETRY,
        helpAutoRetry: HELP_AUTO_RETRY,
        helpShare: HELP_SHARE,
        save: SAVE,
        cancel: CANCEL,
        readOnly: READ_ONLY,
        loading: LOADING,
        refresh: REFRESH,
        inactiveWarning: INACTIVE_WARNING,
        setupTitle: SETUP_TITLE,
        setupIntro: SETUP_INTRO,
        openAuth: SETUP_OPEN_AUTH
    };
    authProvidersUrl = AUTH_PROVIDERS_URL;

    /** Reported by the child cards after each load; drive the "Get started" steps. */
    accountSummary;
    objectCount;

    saved;
    draft;
    canEdit = false;
    retryScheduled = false;
    isRetryBusy = false;
    maxAccounts = 3;
    providers = [];

    loadError;
    isLoading = true;
    isSaving = false;

    savePollTimer;
    savePolls = 0;
    detached = false;
    pendingSave;

    connectedCallback() {
        this.detached = false;
        this.loadSettings();
    }

    disconnectedCallback() {
        // A read in flight could otherwise schedule another poll after the component is gone.
        this.detached = true;
        this.stopSavePolling();
        this.isSaving = false;
        this.pendingSave = undefined;
    }

    async loadSettings() {
        this.isLoading = true;
        try {
            this.applySettings(await getSettings());
            this.loadError = undefined;
        } catch (e) {
            this.loadError = errorMessage(e);
        } finally {
            this.isLoading = false;
        }
    }

    applySettings(data) {
        this.saved = normalize(data);
        this.draft = { ...this.saved };
        this.canEdit = data.canEdit === true;
        this.retryScheduled = data.retryScheduled === true;
        this.maxAccounts = data.maxAccounts || this.maxAccounts;
        this.providers = data.providers || [];
    }

    // ---------- view state ----------

    get hasSettings() {
        return !!this.draft;
    }

    get isReadOnly() {
        return !this.canEdit;
    }

    get isDirty() {
        return !!this.draft && JSON.stringify(normalize(this.draft)) !== JSON.stringify(this.saved);
    }

    /** Saved (not draft) value: nothing moves until the admin turns it on and saves. */
    get showInactiveWarning() {
        return !!this.saved && this.saved.active !== true;
    }

    /** First-run guide until an account is connected and an object is set up (ADR-0014 order). */
    get showSetup() {
        const { accountSummary, objectCount } = this;
        if (!this.canEdit || !accountSummary || objectCount === undefined) {
            return false;
        }
        return accountSummary.connected === 0 || objectCount === 0;
    }

    get setupSteps() {
        const hasAccount = this.accountSummary?.count > 0;
        const steps = [
            { key: "auth", label: STEP_AUTH, done: hasAccount, isAuth: true },
            { key: "account", label: STEP_ACCOUNT, done: hasAccount },
            { key: "connect", label: STEP_CONNECT, done: this.accountSummary?.connected > 0 },
            { key: "object", label: STEP_OBJECT, done: this.objectCount > 0 },
            // The app can't read record pages, so this step never shows as done (ADR-0014).
            { key: "page", label: STEP_PAGE, done: false }
        ];
        return steps.map((step) => ({
            ...step,
            iconName: step.done ? "utility:success" : "utility:clock",
            iconVariant: step.done ? "success" : "",
            stateText: step.done ? STEP_DONE : STEP_TODO
        }));
    }

    handleAccountsLoad(event) {
        this.accountSummary = event.detail;
    }

    handleObjectsLoad(event) {
        this.objectCount = event.detail?.count;
    }

    get saveDisabled() {
        return this.isReadOnly || this.isSaving || !this.isDirty;
    }

    get cancelDisabled() {
        return this.isSaving || !this.isDirty;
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

    setDraft(name, value) {
        this.draft = { ...this.draft, [name]: value };
    }

    handleCancel() {
        this.draft = { ...this.saved };
    }

    handleRefresh() {
        this.loadSettings();
        this.template.querySelector("c-cloud-storage-accounts")?.load();
        this.template.querySelector("c-cloud-object-settings")?.load();
        this.template.querySelector("c-cloud-backfill")?.load();
    }

    /** Account names/counts appear in the objects card and vice versa. */
    handleAccountsChange() {
        this.template.querySelector("c-cloud-object-settings")?.load();
    }

    handleObjectsChange() {
        this.template.querySelector("c-cloud-storage-accounts")?.load();
        this.template.querySelector("c-cloud-backfill")?.load();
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
            this.toast(errorMessage(e), "error");
        }
    }

    /** Settings are deployed asynchronously; read them back until they show the new values. */
    scheduleSaveCheck() {
        this.stopSavePolling();
        if (this.detached) {
            return;
        }
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.savePollTimer = setTimeout(() => this.checkSaved(), SAVE_POLL_MS);
    }

    async checkSaved() {
        this.savePolls += 1;
        try {
            const data = await getSettings();
            if (this.detached) {
                return;
            }
            if (JSON.stringify(normalize(data)) === JSON.stringify(this.pendingSave)) {
                this.applySettings(data);
                this.finishSave(SAVED, "success");
                return;
            }
        } catch {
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

    get retryDisabled() {
        return this.isReadOnly || this.isRetryBusy;
    }

    /** The hourly retry is a scheduled job, not a setting: it switches on or off right away. */
    async handleRetryToggle(event) {
        const toggle = event.target; // event.target is gone after the await
        const enabled = toggle.checked;
        this.isRetryBusy = true;
        try {
            await setRetrySchedule({ enabled });
            this.retryScheduled = enabled;
            this.toast(enabled ? AUTO_RETRY_ON : AUTO_RETRY_OFF, "success");
        } catch (e) {
            toggle.checked = !enabled;
            this.toast(errorMessage(e), "error");
        } finally {
            this.isRetryBusy = false;
        }
    }

    toast(message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: TITLE, message, variant }));
    }
}
