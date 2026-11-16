import { createElement } from "@lwc/engine-dom";
import CloudObjectSettings from "c/cloudObjectSettings";
import CloudObjectModal from "c/cloudObjectModal";
import LightningConfirm from "lightning/confirm";
import { navigate } from "lightning/navigation";
import { recordPagesUrl } from "c/cloudObjectSettings";
import getObjectSettings from "@salesforce/apex/CloudConnectorAdminController.getObjectSettings";
import getAccounts from "@salesforce/apex/CloudConnectorAdminController.getAccounts";
import saveObjectSetting from "@salesforce/apex/CloudConnectorAdminController.saveObjectSetting";
import removeObjectSetting from "@salesforce/apex/CloudConnectorAdminController.removeObjectSetting";

jest.mock("@salesforce/apex/CloudConnectorAdminController.getObjectSettings", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.getAccounts", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.saveObjectSetting", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.removeObjectSetting", () => ({ default: jest.fn() }), {
    virtual: true
});
// The sfdx-lwc-jest navigation stub records nothing; capture Navigate calls here.
jest.mock("lightning/navigation", () => {
    const Navigate = Symbol("Navigate");
    const navigateSpy = jest.fn();
    const NavigationMixin = (Base) =>
        class extends Base {
            [Navigate](pageReference) {
                navigateSpy(pageReference);
            }
        };
    NavigationMixin.Navigate = Navigate;
    return { __esModule: true, NavigationMixin, navigate: navigateSpy };
});
jest.mock("c/cloudObjectModal", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });
jest.mock("lightning/confirm", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });

const ACCOUNT = { id: "a3B000000000001AAA", name: "Google Drive" };
const LEAD = {
    id: "a3C000000000001AAA",
    objectApiName: "Lead",
    objectLabel: "Lead",
    accountId: ACCOUNT.id,
    accountName: "Google Drive",
    active: true
};

const flush = () => new Promise((resolve) => process.nextTick(resolve));

async function render({ settings = [LEAD], accounts = [ACCOUNT], canEdit = true } = {}) {
    getObjectSettings.mockResolvedValue(settings);
    getAccounts.mockResolvedValue(accounts);
    const element = createElement("c-cloud-object-settings", { is: CloudObjectSettings });
    element.canEdit = canEdit;
    document.body.appendChild(element);
    await flush();
    await flush();
    return element;
}

function rowAction(element, name, row) {
    element.shadowRoot
        .querySelector("lightning-datatable")
        .dispatchEvent(new CustomEvent("rowaction", { detail: { action: { name }, row } }));
    return flush().then(flush).then(flush);
}

describe("c-cloud-object-settings", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it("lists configured objects with their account", async () => {
        const element = await render();

        const table = element.shadowRoot.querySelector("lightning-datatable");
        expect(table.data[0].objectDisplay).toBe("Lead (Lead)");
        expect(table.data[0].accountName).toBe("Google Drive");
        expect(table.data[0].activeLabel).toBe("c.CFC_Active");
        expect(table.columns.at(-1).type).toBe("action");
    });

    it("hides actions and add without the permission", async () => {
        const element = await render({ canEdit: false });

        expect(element.shadowRoot.querySelector("lightning-datatable").columns.at(-1).type).not.toBe("action");
        expect(element.shadowRoot.querySelector(".add-button").disabled).toBe(true);
    });

    it("asks for an account first", async () => {
        const element = await render({ settings: [], accounts: [] });

        expect(element.shadowRoot.querySelector(".need-account")).not.toBeNull();
        expect(element.shadowRoot.querySelector(".add-button").disabled).toBe(true);
    });

    it("adds an object through the dialog", async () => {
        const element = await render({ settings: [] });
        expect(element.shadowRoot.querySelector(".no-objects")).not.toBeNull();
        const changed = jest.fn();
        element.addEventListener("objectschange", changed);
        CloudObjectModal.open.mockResolvedValue({ objectApiName: "Account", accountId: ACCOUNT.id, active: true });

        element.shadowRoot.querySelector(".add-button").click();
        await flush();
        await flush();
        await flush();

        const dialog = CloudObjectModal.open.mock.calls[0][0];
        expect(dialog.objects).toBeUndefined();
        expect(dialog.accounts).toEqual([{ label: "Google Drive", value: ACCOUNT.id }]);
        expect(JSON.parse(saveObjectSetting.mock.calls[0][0].settingJson)).toEqual({
            objectApiName: "Account",
            accountId: ACCOUNT.id,
            active: true
        });
        expect(changed).toHaveBeenCalled();
    });

    it("tells the admin to add the Cloud Files card after adding an object", async () => {
        const element = await render({ settings: [] });
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        CloudObjectModal.open.mockResolvedValue({ objectApiName: "Invoice__c", accountId: ACCOUNT.id, active: true });

        element.shadowRoot.querySelector(".add-button").click();
        await flush();
        await flush();
        await flush();

        const toast = toasts.mock.calls[0][0].detail;
        expect(toast.mode).toBe("sticky");
        expect(toast.message).toBe("c.CFC_Record_Page_Hint");
        expect(toast.messageData[0]).toBe("Invoice__c");
        expect(toast.messageData[1].url).toBe("/lightning/setup/ObjectManager/Invoice__c/LightningPages/view");
    });

    it("opens the object's record pages in Setup", async () => {
        const element = await render();

        await rowAction(element, "recordPage", LEAD);

        expect(navigate).toHaveBeenCalledWith({
            type: "standard__webPage",
            attributes: { url: recordPagesUrl("Lead") }
        });
        expect(
            element.shadowRoot.querySelector("lightning-datatable").columns.at(-1).typeAttributes.rowActions
        ).toHaveLength(3);
    });

    it("confirms an edit with a plain toast", async () => {
        const element = await render();
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        CloudObjectModal.open.mockResolvedValue({
            id: LEAD.id,
            objectApiName: "Lead",
            accountId: ACCOUNT.id,
            active: false
        });

        await rowAction(element, "edit", LEAD);

        expect(toasts.mock.calls[0][0].detail).toMatchObject({ message: "c.CFC_Object_Saved", variant: "success" });
    });

    it("edits with the current setting and ignores a cancelled dialog", async () => {
        const element = await render();
        CloudObjectModal.open.mockResolvedValue(undefined);

        await rowAction(element, "edit", LEAD);

        expect(CloudObjectModal.open.mock.calls[0][0].setting).toEqual(LEAD);
        expect(CloudObjectModal.open.mock.calls[0][0].configured).toEqual(["Lead"]);
        expect(saveObjectSetting).not.toHaveBeenCalled();
    });

    it("removes after confirmation and shows save errors", async () => {
        const element = await render();
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        LightningConfirm.open.mockResolvedValue(true);
        removeObjectSetting.mockRejectedValueOnce({ body: { message: "No permission" } });

        await rowAction(element, "remove", LEAD);
        expect(removeObjectSetting).toHaveBeenCalledWith({ settingId: LEAD.id });
        expect(toasts.mock.calls[0][0].detail).toMatchObject({ message: "No permission", variant: "error" });

        LightningConfirm.open.mockResolvedValue(false);
        await rowAction(element, "remove", LEAD);
        expect(removeObjectSetting).toHaveBeenCalledTimes(1);
    });

    it("shows load errors", async () => {
        getObjectSettings.mockRejectedValue({ body: { message: "No access" } });
        getAccounts.mockResolvedValue([]);
        const element = createElement("c-cloud-object-settings", { is: CloudObjectSettings });
        document.body.appendChild(element);
        await flush();

        expect(element.shadowRoot.querySelector(".load-error").textContent).toBe("No access");
    });

    it("reports the object count to the parent after loading", async () => {
        getObjectSettings.mockResolvedValue([LEAD]);
        getAccounts.mockResolvedValue([ACCOUNT]);
        const element = createElement("c-cloud-object-settings", { is: CloudObjectSettings });
        const handler = jest.fn();
        element.addEventListener("objectsload", handler);
        document.body.appendChild(element);
        await flush();
        await flush();

        expect(handler.mock.calls[0][0].detail).toEqual({ count: 1 });
    });
});
