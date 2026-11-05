import { api } from "lwc";
import LightningModal from "lightning/modal";

import ADD_OBJECT from "@salesforce/label/c.CFC_Add_Object";
import EDIT from "@salesforce/label/c.CFC_Edit";
import FIELD_OBJECT from "@salesforce/label/c.CFC_Field_Object";
import FIELD_ACCOUNT from "@salesforce/label/c.CFC_Field_Account";
import SEARCH_OBJECTS from "@salesforce/label/c.CFC_Search_Objects";
import ACTIVE from "@salesforce/label/c.CFC_Active";
import SAVE from "@salesforce/label/c.CFC_Save";
import CANCEL from "@salesforce/label/c.CFC_Cancel";

/** Show at most this many matches so the list stays usable in orgs with hundreds of objects. */
export const MAX_OPTIONS = 200;

/**
 * Add/edit dialog for one object setting. Returns { objectApiName, accountId, active } through close(),
 * or undefined on cancel.
 */
export default class CloudObjectModal extends LightningModal {
    /** [{ label, value }] objects that support files. */
    @api objects = [];
    /** [{ label, value }] storage accounts. */
    @api accounts = [];
    /** API names already configured (hidden when adding). */
    @api configured = [];
    /** Existing setting when editing: { objectApiName, objectLabel, accountId, active }. */
    @api setting;

    labels = {
        object: FIELD_OBJECT,
        account: FIELD_ACCOUNT,
        search: SEARCH_OBJECTS,
        active: ACTIVE,
        save: SAVE,
        cancel: CANCEL
    };

    searchTerm = "";
    selectedObject;
    selectedAccount;
    activeValue;

    get isEdit() {
        return !!this.setting;
    }

    get title() {
        return this.isEdit ? `${EDIT}: ${this.setting.objectLabel}` : ADD_OBJECT;
    }

    get objectValue() {
        return this.selectedObject ?? this.setting?.objectApiName;
    }

    get accountValue() {
        return this.selectedAccount ?? this.setting?.accountId ?? this.accounts?.[0]?.value;
    }

    get active() {
        return this.activeValue ?? this.setting?.active ?? true;
    }

    /** Objects matching the search, without ones already configured, labelled "Label (ApiName)". */
    get objectOptions() {
        const term = this.searchTerm.trim().toLowerCase();
        const taken = new Set((this.configured || []).map((name) => name.toLowerCase()));
        return (this.objects || [])
            .filter((option) => !taken.has(option.value.toLowerCase()))
            .filter(
                (option) =>
                    !term || option.label.toLowerCase().includes(term) || option.value.toLowerCase().includes(term)
            )
            .slice(0, MAX_OPTIONS)
            .map((option) => ({ label: `${option.label} (${option.value})`, value: option.value }));
    }

    handleSearch(event) {
        this.searchTerm = event.target.value || "";
    }

    handleObject(event) {
        this.selectedObject = event.detail.value;
    }

    handleAccount(event) {
        this.selectedAccount = event.detail.value;
    }

    handleActive(event) {
        this.activeValue = event.target.checked;
    }

    handleCancel() {
        this.close();
    }

    handleSave() {
        const inputs = [...this.template.querySelectorAll("[data-validate]")];
        const valid = inputs.reduce((ok, input) => input.reportValidity() && ok, true);
        if (!valid) {
            return;
        }
        this.close({ objectApiName: this.objectValue, accountId: this.accountValue, active: this.active });
    }
}
