import { api } from "lwc";
import LightningModal from "lightning/modal";
import getAuthProviders from "@salesforce/apex/CloudConnectorAdminController.getAuthProviders";

import ADD_ACCOUNT from "@salesforce/label/c.CFC_Add_Account";
import ACCOUNT_NAME from "@salesforce/label/c.CFC_Account_Name";
import FIELD_PROVIDER from "@salesforce/label/c.CFC_Field_Provider";
import FIELD_ROOT_FOLDER from "@salesforce/label/c.CFC_Field_Root_Folder";
import HELP_ROOT_FOLDER from "@salesforce/label/c.CFC_Help_Root_Folder";
import ACCESS_HELP from "@salesforce/label/c.CFC_Access_Help";
import SAVE from "@salesforce/label/c.CFC_Save";
import CANCEL from "@salesforce/label/c.CFC_Cancel";
import FIELD_AUTH_PROVIDER from "@salesforce/label/c.CFC_Field_Auth_Provider";
import HELP_AUTH_PROVIDER from "@salesforce/label/c.CFC_Help_Auth_Provider";
import NO_AUTH_PROVIDER from "@salesforce/label/c.CFC_Error_Auth_Provider";
import LOADING from "@salesforce/label/c.CFC_Loading";
import OPEN_AUTH from "@salesforce/label/c.CFC_Setup_Open_Auth";
import { errorMessage, AUTH_PROVIDERS_URL } from "c/cloudConnectorUtils";

/**
 * "Add account" dialog. The Auth Provider list holds the org's Auth Providers whose type fits the chosen
 * storage provider (loaded per provider). Returns { name, provider, rootFolderId, authProvider } through
 * close(), or undefined on cancel.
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
        cancel: CANCEL,
        authProvider: FIELD_AUTH_PROVIDER,
        helpAuthProvider: HELP_AUTH_PROVIDER,
        noAuthProvider: NO_AUTH_PROVIDER,
        loading: LOADING,
        openAuth: OPEN_AUTH
    };
    authProvidersUrl = AUTH_PROVIDERS_URL;

    name = "";
    rootFolderId = "";
    selectedProvider;
    authProviders = [];
    authProvider;
    isLoadingAuthProviders = false;
    loadError;

    connectedCallback() {
        this.loadAuthProviders();
    }

    get provider() {
        return this.selectedProvider || this.providers?.[0]?.value;
    }

    get hasNoAuthProviders() {
        return !this.isLoadingAuthProviders && !this.loadError && this.authProviders.length === 0;
    }

    async loadAuthProviders() {
        if (!this.provider) {
            return;
        }
        this.isLoadingAuthProviders = true;
        this.loadError = undefined;
        try {
            const choice = await getAuthProviders({ provider: this.provider });
            this.authProviders = (choice?.options || []).map(({ label, value }) => ({ label, value }));
            this.authProvider = choice?.defaultValue;
        } catch (error) {
            this.authProviders = [];
            this.authProvider = undefined;
            this.loadError = errorMessage(error);
        } finally {
            this.isLoadingAuthProviders = false;
        }
    }

    handleName(event) {
        this.name = event.target.value;
    }

    handleProvider(event) {
        this.selectedProvider = event.detail.value;
        this.loadAuthProviders();
    }

    handleAuthProvider(event) {
        this.authProvider = event.detail.value;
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
            rootFolderId: this.rootFolderId.trim(),
            authProvider: this.authProvider
        });
    }
}
