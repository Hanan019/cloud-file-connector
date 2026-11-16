import { api } from "lwc";
import LightningModal from "lightning/modal";
import getAvailableObjects from "@salesforce/apex/CloudConnectorAdminController.getAvailableObjects";

import ADD_OBJECT from "@salesforce/label/c.CFC_Add_Object";
import EDIT from "@salesforce/label/c.CFC_Edit";
import FIELD_OBJECT from "@salesforce/label/c.CFC_Field_Object";
import FIELD_ACCOUNT from "@salesforce/label/c.CFC_Field_Account";
import SEARCH_OBJECTS from "@salesforce/label/c.CFC_Search_Objects";
import NO_MATCHES from "@salesforce/label/c.CFC_No_Matching_Objects";
import MORE_RESULTS from "@salesforce/label/c.CFC_More_Results";
import OBJECT_REQUIRED from "@salesforce/label/c.CFC_Error_Object_Required";
import CLEAR_SELECTION from "@salesforce/label/c.CFC_Clear_Selection";
import ACTIVE from "@salesforce/label/c.CFC_Active";
import SAVE from "@salesforce/label/c.CFC_Save";
import CANCEL from "@salesforce/label/c.CFC_Cancel";
import LOADING from "@salesforce/label/c.CFC_Loading";
import REQUIRED from "@salesforce/label/c.CFC_Required";
import { errorMessage, formatLabel } from "c/cloudConnectorUtils";

/** Show at most this many matches so the list stays short in orgs with hundreds of objects. */
export const MAX_OPTIONS = 50;

/**
 * Add/edit dialog for one object setting. The object is picked with one searchable list: typing filters by
 * label or API name, a click (or arrow keys + Enter) selects. The dialog loads the object list itself (cacheable
 * Apex), so it is never opened with a list that is still loading. Returns { objectApiName, accountId, active }
 * through close(), or undefined on cancel.
 */
export default class CloudObjectModal extends LightningModal {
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
        noMatches: NO_MATCHES,
        objectRequired: OBJECT_REQUIRED,
        clear: CLEAR_SELECTION,
        active: ACTIVE,
        save: SAVE,
        cancel: CANCEL,
        loading: LOADING,
        required: REQUIRED
    };

    /** [{ label, value }] objects that support files, loaded when adding. */
    objects = [];
    isLoadingObjects = false;
    loadError;

    searchTerm = "";
    selectedObject;
    selectedAccount;
    activeValue;
    highlightIndex = -1;
    showObjectError = false;

    connectedCallback() {
        if (!this.isEdit) {
            this.loadObjects();
        }
    }

    async loadObjects() {
        this.isLoadingObjects = true;
        try {
            const data = await getAvailableObjects();
            // Plain copies: cached Apex results are read-only proxies.
            this.objects = (data || []).map(({ label, value }) => ({ label, value }));
        } catch (error) {
            this.loadError = errorMessage(error);
        } finally {
            this.isLoadingObjects = false;
        }
    }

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

    /** Objects that can still be added, matching the search term on label or API name. */
    get matches() {
        const term = this.searchTerm.trim().toLowerCase();
        const taken = new Set((this.configured || []).map((name) => name.toLowerCase()));
        return (this.objects || []).filter(
            (option) =>
                !taken.has(option.value.toLowerCase()) &&
                (!term || option.label.toLowerCase().includes(term) || option.value.toLowerCase().includes(term))
        );
    }

    get objectOptions() {
        return this.matches.slice(0, MAX_OPTIONS).map((option, index) => {
            const highlighted = index === this.highlightIndex;
            return {
                ...option,
                domId: `object-option-${index}`,
                highlighted: String(highlighted),
                className: `slds-listbox__item object-option${highlighted ? " is-highlighted" : ""}`
            };
        });
    }

    get noMatches() {
        return !this.isLoadingObjects && !this.loadError && this.matches.length === 0;
    }

    get hasMore() {
        return this.matches.length > MAX_OPTIONS;
    }

    get moreResultsText() {
        return formatLabel(MORE_RESULTS, [MAX_OPTIONS]);
    }

    get activeDescendant() {
        return this.highlightIndex >= 0 ? `object-option-${this.highlightIndex}` : undefined;
    }

    /** The picked object as { value, display }, or undefined. */
    get selectedOption() {
        if (!this.selectedObject) {
            return undefined;
        }
        const option = (this.objects || []).find((item) => item.value === this.selectedObject);
        const label = option?.label ?? this.selectedObject;
        return { value: this.selectedObject, display: `${label} (${this.selectedObject})` };
    }

    get objectFormClass() {
        return `slds-form-element${this.showObjectError ? " slds-has-error" : ""}`;
    }

    handleSearch(event) {
        this.searchTerm = event.target.value || "";
        this.highlightIndex = -1;
    }

    handleKeyDown(event) {
        const count = Math.min(this.matches.length, MAX_OPTIONS);
        if (event.key === "ArrowDown" && count) {
            event.preventDefault();
            this.highlightIndex = (this.highlightIndex + 1) % count;
        } else if (event.key === "ArrowUp" && count) {
            event.preventDefault();
            this.highlightIndex = (this.highlightIndex - 1 + count) % count;
        } else if (event.key === "Enter") {
            event.preventDefault();
            // Enter picks the highlighted row, or the only match.
            const index = this.highlightIndex >= 0 ? this.highlightIndex : count === 1 ? 0 : -1;
            if (index >= 0) {
                this.select(this.matches[index].value);
            }
        }
    }

    /** Keep focus in the search box while clicking a row. */
    preventBlur(event) {
        event.preventDefault();
    }

    handlePick(event) {
        this.select(event.currentTarget.dataset.value);
    }

    handleClear() {
        this.selectedObject = undefined;
        this.searchTerm = "";
        this.highlightIndex = -1;
    }

    select(value) {
        this.selectedObject = value;
        this.showObjectError = false;
        this.highlightIndex = -1;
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
        let valid = inputs.reduce((ok, input) => input.reportValidity() && ok, true);
        if (!this.objectValue) {
            this.showObjectError = true;
            valid = false;
        }
        if (!valid) {
            return;
        }
        this.close({
            id: this.setting?.id,
            objectApiName: this.objectValue,
            accountId: this.accountValue,
            active: this.active
        });
    }
}
