import { LightningElement, api } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import LightningConfirm from "lightning/confirm";
import CloudObjectModal from "c/cloudObjectModal";
import { formatLabel, errorMessage } from "c/cloudConnectorUtils";

import getObjectSettings from "@salesforce/apex/CloudConnectorAdminController.getObjectSettings";
import getAccounts from "@salesforce/apex/CloudConnectorAdminController.getAccounts";
import saveObjectSetting from "@salesforce/apex/CloudConnectorAdminController.saveObjectSetting";
import removeObjectSetting from "@salesforce/apex/CloudConnectorAdminController.removeObjectSetting";

import SECTION_OBJECTS from "@salesforce/label/c.CFC_Section_Objects";
import OBJECTS_HELP from "@salesforce/label/c.CFC_Objects_Help";
import ADD_OBJECT from "@salesforce/label/c.CFC_Add_Object";
import NO_OBJECTS from "@salesforce/label/c.CFC_No_Objects";
import NEED_ACCOUNT from "@salesforce/label/c.CFC_Need_Account";
import OBJECT_SAVED from "@salesforce/label/c.CFC_Object_Saved";
import OBJECT_REMOVED from "@salesforce/label/c.CFC_Object_Removed";
import CONFIRM_REMOVE_OBJECT from "@salesforce/label/c.CFC_Confirm_Remove_Object";
import EDIT from "@salesforce/label/c.CFC_Edit";
import REMOVE from "@salesforce/label/c.CFC_Remove";
import COL_OBJECT from "@salesforce/label/c.CFC_Col_Object";
import COL_ACCOUNT from "@salesforce/label/c.CFC_Col_Account";
import COL_ACTIVE from "@salesforce/label/c.CFC_Col_Active";
import ACTIVE from "@salesforce/label/c.CFC_Active";
import INACTIVE from "@salesforce/label/c.CFC_Inactive";
import LOADING from "@salesforce/label/c.CFC_Loading";
import ACTION_RECORD_PAGE from "@salesforce/label/c.CFC_Action_Record_Page";
import RECORD_PAGE_HINT from "@salesforce/label/c.CFC_Record_Page_Hint";
import OPEN_RECORD_PAGES from "@salesforce/label/c.CFC_Open_Record_Pages";

/** Setup page that lists an object's Lightning Record Pages (same path in every org). */
export function recordPagesUrl(objectApiName) {
    return `/lightning/setup/ObjectManager/${encodeURIComponent(objectApiName)}/LightningPages/view`;
}

/**
 * Objects card: which objects move their files and to which storage account. Any object that supports
 * files can be added (ADR-0011). Apps can't edit record pages, so the card guides the admin to add the
 * Cloud Files card in Lightning App Builder (ADR-0014).
 */
export default class CloudObjectSettings extends NavigationMixin(LightningElement) {
    @api canEdit = false;

    labels = {
        title: SECTION_OBJECTS,
        help: OBJECTS_HELP,
        add: ADD_OBJECT,
        noObjects: NO_OBJECTS,
        needAccount: NEED_ACCOUNT,
        loading: LOADING
    };

    settings = [];
    accounts = [];
    error;
    isLoading = false;
    isBusy = false;

    get columns() {
        const columns = [
            { label: COL_OBJECT, fieldName: "objectDisplay" },
            { label: COL_ACCOUNT, fieldName: "accountName" },
            { label: COL_ACTIVE, fieldName: "activeLabel", initialWidth: 120 }
        ];
        if (this.canEdit) {
            columns.push({
                type: "action",
                typeAttributes: {
                    rowActions: [
                        { label: EDIT, name: "edit" },
                        { label: ACTION_RECORD_PAGE, name: "recordPage" },
                        { label: REMOVE, name: "remove" }
                    ]
                }
            });
        }
        return columns;
    }

    connectedCallback() {
        this.load();
    }

    /** Reloads settings and accounts (the parent calls this after accounts change). */
    @api
    async load() {
        this.isLoading = true;
        try {
            const [settings, accounts] = await Promise.all([getObjectSettings(), getAccounts()]);
            this.settings = (settings || []).map((setting) => ({
                ...setting,
                objectDisplay: `${setting.objectLabel} (${setting.objectApiName})`,
                activeLabel: setting.active ? ACTIVE : INACTIVE
            }));
            this.accounts = (accounts || []).map((account) => ({ label: account.name, value: account.id }));
            this.error = undefined;
            this.dispatchEvent(new CustomEvent("objectsload", { detail: { count: this.settings.length } }));
        } catch (e) {
            this.error = errorMessage(e);
        } finally {
            this.isLoading = false;
        }
    }

    get hasSettings() {
        return this.settings.length > 0;
    }

    get hasAccounts() {
        return this.accounts.length > 0;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && this.hasAccounts && !this.hasSettings;
    }

    get showNeedAccount() {
        return !this.isLoading && !this.error && !this.hasAccounts;
    }

    get addDisabled() {
        return !this.canEdit || this.isBusy || !this.hasAccounts;
    }

    async handleAdd() {
        if (!this.isBusy) {
            await this.openEditor();
        }
    }

    async handleRowAction(event) {
        if (this.isBusy) {
            return;
        }
        const { action, row } = event.detail;
        if (action.name === "edit") {
            await this.openEditor(row);
        } else if (action.name === "recordPage") {
            this.openRecordPages(row.objectApiName);
        } else if (action.name === "remove") {
            await this.remove(row);
        }
    }

    async openEditor(setting) {
        this.isBusy = true;
        let result;
        try {
            result = await CloudObjectModal.open({
                size: "small",
                accounts: this.accounts,
                configured: this.settings.map((existing) => existing.objectApiName),
                setting
            });
        } finally {
            this.isBusy = false;
        }
        if (!result) {
            return;
        }
        await this.run(async () => {
            await saveObjectSetting({ settingJson: JSON.stringify(result) });
            if (setting) {
                this.toast(OBJECT_SAVED, "success");
            } else {
                this.showRecordPageHint(result.objectApiName);
            }
        });
    }

    async remove(row) {
        const confirmed = await LightningConfirm.open({
            message: formatLabel(CONFIRM_REMOVE_OBJECT, [row.objectLabel]),
            label: REMOVE,
            theme: "warning"
        });
        if (confirmed) {
            await this.run(async () => {
                await removeObjectSetting({ settingId: row.id });
                this.toast(OBJECT_REMOVED, "success");
            });
        }
    }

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
        this.dispatchEvent(new CustomEvent("objectschange"));
    }

    /** Opens Setup on the object's Lightning Record Pages, where the admin adds the Cloud Files card. */
    openRecordPages(objectApiName) {
        this[NavigationMixin.Navigate]({
            type: "standard__webPage",
            attributes: { url: recordPagesUrl(objectApiName) }
        });
    }

    /** After adding an object: files move from now on, but its record page needs the Cloud Files card. */
    showRecordPageHint(objectApiName) {
        this.dispatchEvent(
            new ShowToastEvent({
                title: SECTION_OBJECTS,
                message: RECORD_PAGE_HINT,
                messageData: [objectApiName, { url: recordPagesUrl(objectApiName), label: OPEN_RECORD_PAGES }],
                variant: "success",
                mode: "sticky"
            })
        );
    }

    toast(message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: SECTION_OBJECTS, message, variant }));
    }
}
