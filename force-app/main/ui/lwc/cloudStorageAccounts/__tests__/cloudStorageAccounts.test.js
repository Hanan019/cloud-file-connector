import { createElement } from "@lwc/engine-dom";
import CloudStorageAccounts from "c/cloudStorageAccounts";
import CloudAccountModal from "c/cloudAccountModal";
import LightningConfirm from "lightning/confirm";
import getAccounts from "@salesforce/apex/CloudConnectorAdminController.getAccounts";
import prepareAccount from "@salesforce/apex/CloudConnectorAdminController.prepareAccount";
import registerAccount from "@salesforce/apex/CloudConnectorAdminController.registerAccount";
import getConnectUrl from "@salesforce/apex/CloudConnectorAdminController.getConnectUrl";
import disconnectAccount from "@salesforce/apex/CloudConnectorAdminController.disconnectAccount";
import removeAccount from "@salesforce/apex/CloudConnectorAdminController.removeAccount";
import releaseAccountCredentials from "@salesforce/apex/CloudConnectorAdminController.releaseAccountCredentials";
import testAccount from "@salesforce/apex/CloudConnectorAdminController.testAccount";

jest.mock("@salesforce/apex/CloudConnectorAdminController.getAccounts", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.prepareAccount", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.registerAccount", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.getConnectUrl", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.disconnectAccount", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.removeAccount", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.releaseAccountCredentials", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.testAccount", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("c/cloudAccountModal", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });
jest.mock("lightning/confirm", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });

const CONNECTED = {
    id: "a3B000000000001AAA",
    name: "Google Drive",
    providerLabel: "Google Drive",
    email: "team@example.com",
    connected: true,
    canConnect: true,
    objectCount: 2
};
const NEW_ACCOUNT = { ...CONNECTED, id: "a3B000000000002AAA", name: "Sales", connected: false, objectCount: 0 };

const flush = () => new Promise((resolve) => process.nextTick(resolve));

async function render(accounts = [CONNECTED], props = {}) {
    getAccounts.mockResolvedValue(accounts);
    const element = createElement("c-cloud-storage-accounts", { is: CloudStorageAccounts });
    Object.assign(
        element,
        { canEdit: true, maxAccounts: 3, providers: [{ label: "Google Drive", value: "Google_Drive" }] },
        props
    );
    document.body.appendChild(element);
    await flush();
    return element;
}

function rowAction(element, name, row) {
    element.shadowRoot
        .querySelector("lightning-datatable")
        .dispatchEvent(new CustomEvent("rowaction", { detail: { action: { name }, row } }));
    return flush().then(flush);
}

describe("c-cloud-storage-accounts", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it("lists accounts with status and the account limit", async () => {
        const element = await render([CONNECTED, NEW_ACCOUNT]);

        const table = element.shadowRoot.querySelector("lightning-datatable");
        expect(table.data.map((row) => row.statusLabel)).toEqual([
            "c.CFC_Status_Connected",
            "c.CFC_Status_Not_Connected"
        ]);
        expect(table.data.map((row) => row.statusIcon)).toEqual(["utility:success", "utility:warning"]);
        // Jest returns label keys; placeholders are covered by cloudConnectorUtils tests.
        expect(element.shadowRoot.querySelector(".limit-text").textContent).toBe("c.CFC_Accounts_Limit");
    });

    it("offers row actions by state and permission", async () => {
        const element = await render();
        const actions = (row) => {
            let result;
            element.shadowRoot
                .querySelector("lightning-datatable")
                .columns.at(-1)
                .typeAttributes.rowActions(row, (list) => {
                    result = list.map((action) => action.name);
                });
            return result;
        };

        expect(actions(CONNECTED)).toEqual(["connect", "test", "disconnect", "remove"]);
        expect(actions(NEW_ACCOUNT)).toEqual(["connect", "test", "remove"]);
        element.canEdit = false;
        expect(actions(CONNECTED)).toEqual(["test"]);
    });

    it("adds an account in two calls and tells the parent", async () => {
        const element = await render([]);
        const changed = jest.fn();
        element.addEventListener("accountschange", changed);
        CloudAccountModal.open.mockResolvedValue({ name: "Sales", provider: "Google_Drive", rootFolderId: "" });
        prepareAccount.mockResolvedValue({ namedCredential: "CFC_Storage_1" });
        registerAccount.mockResolvedValue("a3B000000000002AAA");

        element.shadowRoot.querySelector(".add-button").click();
        await flush();
        await flush();
        await flush();

        expect(prepareAccount).toHaveBeenCalledWith({ name: "Sales", provider: "Google_Drive", rootFolderId: "" });
        expect(registerAccount).toHaveBeenCalledWith({
            name: "Sales",
            provider: "Google_Drive",
            rootFolderId: "",
            namedCredential: "CFC_Storage_1"
        });
        expect(changed).toHaveBeenCalled();
    });

    it("deletes the new credentials when registering the account fails", async () => {
        const element = await render([]);
        const toast = jest.fn();
        element.addEventListener("lightning__showtoast", toast);
        CloudAccountModal.open.mockResolvedValue({ name: "Sales", provider: "Google_Drive", rootFolderId: "" });
        prepareAccount.mockResolvedValue({ namedCredential: "CFC_Storage_1" });
        registerAccount.mockRejectedValue({ body: { message: "Insert failed" } });
        releaseAccountCredentials.mockResolvedValue();

        element.shadowRoot.querySelector(".add-button").click();
        await flush();
        await flush();
        await flush();
        await flush();
        await flush();

        expect(releaseAccountCredentials).toHaveBeenCalledWith({ namedCredential: "CFC_Storage_1" });
        expect(toast.mock.calls.at(-1)[0].detail.variant).toBe("error");
    });

    it("ignores row actions while a change is running", async () => {
        const element = await render();
        let finish;
        LightningConfirm.open.mockResolvedValue(true);
        disconnectAccount.mockReturnValue(new Promise((resolve) => (finish = resolve)));

        await rowAction(element, "disconnect", CONNECTED);
        await rowAction(element, "disconnect", CONNECTED);
        finish();
        await flush();

        expect(disconnectAccount).toHaveBeenCalledTimes(1);
    });

    it("does nothing when the add dialog is cancelled and disables add at the limit", async () => {
        const element = await render([CONNECTED, NEW_ACCOUNT, { ...NEW_ACCOUNT, id: "3" }]);
        expect(element.shadowRoot.querySelector(".add-button").disabled).toBe(true);

        CloudAccountModal.open.mockResolvedValue(undefined);
        element.maxAccounts = 5;
        await flush();
        element.shadowRoot.querySelector(".add-button").click();
        await flush();
        expect(prepareAccount).not.toHaveBeenCalled();
    });

    it("connects by sending the user to the sign-in page", async () => {
        const element = await render();
        const open = jest.spyOn(window, "open").mockImplementation(() => null);
        getConnectUrl.mockResolvedValue("https://signin.example");

        await rowAction(element, "connect", CONNECTED);

        expect(getConnectUrl).toHaveBeenCalledWith({ accountId: CONNECTED.id });
        expect(open).toHaveBeenCalledWith("https://signin.example", "_self");
        open.mockRestore();
    });

    it("disconnects only after confirmation", async () => {
        const element = await render();
        LightningConfirm.open.mockResolvedValueOnce(false).mockResolvedValueOnce(true);

        await rowAction(element, "disconnect", CONNECTED);
        expect(disconnectAccount).not.toHaveBeenCalled();

        await rowAction(element, "disconnect", CONNECTED);
        expect(disconnectAccount).toHaveBeenCalledWith({ accountId: CONNECTED.id });
    });

    it("removes the record, then the app credentials", async () => {
        const element = await render([NEW_ACCOUNT]);
        LightningConfirm.open.mockResolvedValue(true);
        removeAccount.mockResolvedValue("CFC_Storage_1");

        await rowAction(element, "remove", NEW_ACCOUNT);
        await flush();

        expect(removeAccount).toHaveBeenCalledWith({ accountId: NEW_ACCOUNT.id });
        expect(releaseAccountCredentials).toHaveBeenCalledWith({ namedCredential: "CFC_Storage_1" });
    });

    it("tests the connection and shows errors as toasts", async () => {
        const element = await render();
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        testAccount
            .mockResolvedValueOnce({ email: "team@example.com", usageBytes: 1024, limitBytes: null })
            .mockRejectedValueOnce({ body: { message: "Google Drive error 401" } });

        await rowAction(element, "test", CONNECTED);
        expect(element.shadowRoot.querySelector(".test-result")).not.toBeNull();

        await rowAction(element, "test", CONNECTED);
        expect(toasts.mock.calls.at(-1)[0].detail).toMatchObject({ variant: "error" });
        expect(toasts.mock.calls.at(-1)[0].detail.message).toContain("Google Drive error 401");
    });

    it("shows load errors and the empty state", async () => {
        getAccounts.mockRejectedValueOnce({ body: { message: "No access" } });
        const element = createElement("c-cloud-storage-accounts", { is: CloudStorageAccounts });
        document.body.appendChild(element);
        await flush();
        expect(element.shadowRoot.querySelector(".load-error").textContent).toBe("No access");

        const empty = await render([]);
        expect(empty.shadowRoot.querySelector(".no-accounts")).not.toBeNull();
    });

    it("reports account counts to the parent after loading", async () => {
        getAccounts.mockResolvedValue([CONNECTED, NEW_ACCOUNT]);
        const element = createElement("c-cloud-storage-accounts", { is: CloudStorageAccounts });
        const handler = jest.fn();
        element.addEventListener("accountsload", handler);
        document.body.appendChild(element);
        await flush();

        expect(handler.mock.calls[0][0].detail).toEqual({ count: 2, connected: 1 });
    });
});
