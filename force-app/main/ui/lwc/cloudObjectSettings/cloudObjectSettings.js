import { LightningElement, api, wire } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import LightningConfirm from "lightning/confirm";
import CloudObjectModal from "c/cloudObjectModal";
import { formatLabel, errorMessage } from "c/cloudConnectorUtils";

import getObjectSettings from "@salesforce/apex/CloudConnectorAdminController.getObjectSettings";
import getAvailableObjects from "@salesforce/apex/CloudConnectorAdminController.getAvailableObjects";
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

/**
 * Objects card: which objects move their files and to which storage account. Any object that supports
 * files can be added (ADR-0011).
 */
export default class CloudObjectSettings extends LightningElement {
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
    objects = [];
    error;
    isLoading = false;
    isBusy = false;

    @wire(getAvailableObjects)
    wiredObjects({ data, error }) {
        if (data) {
            this.objects = data;
        } else if (error) {
            this.error = errorMessage(error);
        }
    }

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
        await this.openEditor();
    }

    async handleRowAction(event) {
        const { action, row } = event.detail;
        if (action.name === "edit") {
            await this.openEditor(row);
        } else if (action.name === "remove") {
            await this.remove(row);
        }
    }

    async openEditor(setting) {
        const result = await CloudObjectModal.open({
            size: "small",
            objects: this.objects,
            accounts: this.accounts,
            configured: this.settings.map((existing) => existing.objectApiName),
            setting
        });
        if (!result) {
            return;
        }
        await this.run(async () => {
            await saveObjectSetting({ settingJson: JSON.stringify(result) });
            this.toast(OBJECT_SAVED, "success");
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

    toast(message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: SECTION_OBJECTS, message, variant }));
    }
}
