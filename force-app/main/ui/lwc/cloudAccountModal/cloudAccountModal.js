import { api } from "lwc";
import LightningModal from "lightning/modal";

import ADD_ACCOUNT from "@salesforce/label/c.CFC_Add_Account";
import ACCOUNT_NAME from "@salesforce/label/c.CFC_Account_Name";
import FIELD_PROVIDER from "@salesforce/label/c.CFC_Field_Provider";
import FIELD_ROOT_FOLDER from "@salesforce/label/c.CFC_Field_Root_Folder";
import HELP_ROOT_FOLDER from "@salesforce/label/c.CFC_Help_Root_Folder";
import ACCESS_HELP from "@salesforce/label/c.CFC_Access_Help";
import SAVE from "@salesforce/label/c.CFC_Save";
import CANCEL from "@salesforce/label/c.CFC_Cancel";

/**
 * "Add account" dialog. Returns { name, provider, rootFolderId } through close(), or undefined on cancel.
 */
export default class CloudAccountModal extends LightningModal {
    /** [{ label, value }] storage providers available in this version. */
    @api providers = [];

    labels = {
        title: ADD_ACCOUNT,
        accountName: ACCOUNT_NAME,
        provider: FIELD_PROVIDER,
        rootFolder: FIELD_ROOT_FOLDER,
        helpRootFolder: HELP_ROOT_FOLDER,
        accessHelp: ACCESS_HELP,
        save: SAVE,
        cancel: CANCEL
    };

    name = "";
    rootFolderId = "";
    selectedProvider;

    get provider() {
        return this.selectedProvider || this.providers?.[0]?.value;
    }

    handleName(event) {
        this.name = event.target.value;
    }

    handleProvider(event) {
        this.selectedProvider = event.detail.value;
    }

    handleRootFolder(event) {
        this.rootFolderId = event.target.value;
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
        this.close({
            name: this.name.trim(),
            provider: this.provider,
            rootFolderId: this.rootFolderId.trim()
        });
    }
}
