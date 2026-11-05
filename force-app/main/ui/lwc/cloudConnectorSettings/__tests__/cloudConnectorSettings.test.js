import { createElement } from "@lwc/engine-dom";
import CloudConnectorSettings, { formatBytes, SAVE_POLL_MS, SAVE_MAX_POLLS } from "c/cloudConnectorSettings";
import getSettings from "@salesforce/apex/CloudConnectorAdminController.getSettings";
import saveSettings from "@salesforce/apex/CloudConnectorAdminController.saveSettings";
import getConnection from "@salesforce/apex/CloudConnectorAdminController.getConnection";
import getConnectUrl from "@salesforce/apex/CloudConnectorAdminController.getConnectUrl";
import testConnection from "@salesforce/apex/CloudConnectorAdminController.testConnection";

jest.mock("@salesforce/apex/CloudConnectorAdminController.getSettings", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.saveSettings", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.getConnection", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.getConnectUrl", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.testConnection", () => ({ default: jest.fn() }), {
    virtual: true
});

const SETTINGS = {
    active: false,
    enabledObjects: ["Lead", "Contact"],
    delayMinutes: 0,
    maxFileSizeMb: 10,
    maxAttempts: 3,
    deleteAfterVerify: true,
    shareWithLink: true,
    rootFolderId: null,
    namedCredential: "Google_Drive",
    provider: "Google_Drive",
    canEdit: true,
    supportedObjects: ["Lead", "Contact"],
    providers: [{ label: "Google Drive", value: "Google_Drive" }]
};

const CONNECTION = {
    namedCredential: "Google_Drive",
    endpoint: "https://www.googleapis.com",
    principals: [
        {
            key: "Google_Drive_EC/Integration",
            externalCredential: "Google_Drive_EC",
            name: "Integration",
            type: "NamedPrincipal",
            status: "Configured",
            configured: true,
            canConnect: true
        },
        {
            key: "Google_Drive_EC/Backup",
            externalCredential: "Google_Drive_EC",
            name: "Backup",
            type: "NamedPrincipal",
            status: "NotConfigured",
            configured: false,
            canConnect: true
        }
    ]
};

const flush = async () => {
    for (let i = 0; i < 5; i++) {
        // eslint-disable-next-line no-await-in-loop
        await new Promise((resolve) => process.nextTick(resolve));
    }
};

function render() {
    const element = createElement("c-cloud-connector-settings", { is: CloudConnectorSettings });
    const toasts = [];
    element.addEventListener("lightning__showtoast", (event) => toasts.push(event.detail));
    document.body.appendChild(element);
    return { element, toasts };
}

const $ = (element, selector) => element.shadowRoot.querySelector(selector);
const $$ = (element, selector) => [...element.shadowRoot.querySelectorAll(selector)];
const field = (element, name) => $$(element, "lightning-input").find((input) => input.name === name);

function change(input, props) {
    Object.assign(input, props);
    input.dispatchEvent(new CustomEvent("change"));
}

/** The lightning-input stub's reportValidity() returns undefined; make every field valid (or not). */
function setValidity(element, valid) {
    $$(element, "[data-validate]").forEach((input) => {
        input.reportValidity = jest.fn(() => valid);
    });
}

async function renderLoaded(settings = SETTINGS, connection = CONNECTION) {
    getSettings.mockResolvedValue(settings);
    getConnection.mockResolvedValue(connection);
    const rendered = render();
    await flush();
    return rendered;
}

/** Turns "Active" on so the form is dirty. */
async function makeDirty(element) {
    change(field(element, "active"), { checked: true });
    await flush();
}

describe("c-cloud-connector-settings", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
        jest.useRealTimers();
    });

    it("loads settings and accounts and renders them", async () => {
        const { element } = await renderLoaded();

        expect(getSettings).toHaveBeenCalledTimes(1);
        expect(getConnection).toHaveBeenCalledTimes(1);
        expect($(element, "lightning-spinner")).toBeNull();
        expect($(element, ".read-only")).toBeNull();

        expect(field(element, "active").checked).toBe(false);
        expect(field(element, "maxFileSizeMb").value).toBe(10);
        const objects = $(element, "lightning-checkbox-group");
        expect(objects.options).toEqual([
            { label: "Lead", value: "Lead" },
            { label: "Contact", value: "Contact" }
        ]);
        expect([...objects.value].sort()).toEqual(["Contact", "Lead"]);

        const table = $(element, "lightning-datatable");
        expect(table.data).toHaveLength(2);
        expect(table.data[0]).toMatchObject({
            statusLabel: "c.CFC_Status_Connected",
            actionLabel: "c.CFC_Reconnect",
            actionDisabled: false
        });
        expect(table.data[1]).toMatchObject({
            statusLabel: "c.CFC_Status_Not_Connected",
            actionLabel: "c.CFC_Connect"
        });

        expect($(element, ".save-button").disabled).toBe(true);
        expect($(element, ".cancel-button").disabled).toBe(true);
    });

    it("shows load errors and an empty account list", async () => {
        getSettings.mockRejectedValue({ body: { message: "Settings record is missing." } });
        getConnection.mockResolvedValue({ principals: [] });
        const { element } = render();
        await flush();

        expect($(element, ".load-error").textContent).toBe("Settings record is missing.");
        expect($(element, ".no-accounts").textContent).toBe("c.CFC_No_Accounts");
        expect($(element, "lightning-datatable")).toBeNull();
    });

    it("shows a credential error from the connection", async () => {
        getSettings.mockResolvedValue(SETTINGS);
        getConnection.mockRejectedValue(new Error("No access to named credential"));
        const { element } = render();
        await flush();

        expect($(element, ".connection-error").textContent).toBe("No access to named credential");
        expect($(element, ".no-accounts")).toBeNull();
    });

    it("is read-only without the Manage Settings permission", async () => {
        const { element } = await renderLoaded({ ...SETTINGS, canEdit: false });

        expect($(element, ".read-only").textContent).toBe("c.CFC_Read_Only");
        expect(field(element, "active").disabled).toBe(true);
        expect($(element, "lightning-checkbox-group").disabled).toBe(true);
        expect($(element, ".save-button").disabled).toBe(true);
        expect($(element, "lightning-datatable").data.every((row) => row.actionDisabled)).toBe(true);
    });

    it("tracks unsaved changes and cancel restores the saved values", async () => {
        const { element } = await renderLoaded();

        await makeDirty(element);
        expect(field(element, "active").checked).toBe(true);
        expect($(element, ".save-button").disabled).toBe(false);
        expect($(element, ".cancel-button").disabled).toBe(false);

        $(element, ".cancel-button").click();
        await flush();
        expect(field(element, "active").checked).toBe(false);
        expect($(element, ".save-button").disabled).toBe(true);
    });

    it("edits numbers, text and objects; clearing back to the saved values is not dirty", async () => {
        const { element } = await renderLoaded();

        change(field(element, "delayMinutes"), { value: "5" });
        change(field(element, "rootFolderId"), { value: "  FOLDER1 " });
        const objects = $(element, "lightning-checkbox-group");
        objects.dispatchEvent(new CustomEvent("change", { detail: { value: ["Lead"] } }));
        await flush();
        expect(field(element, "delayMinutes").value).toBe(5);
        expect($(element, ".save-button").disabled).toBe(false);

        change(field(element, "delayMinutes"), { value: "0" });
        change(field(element, "rootFolderId"), { value: "  " });
        objects.dispatchEvent(new CustomEvent("change", { detail: { value: ["Contact", "Lead"] } }));
        await flush();
        expect($(element, ".save-button").disabled).toBe(true);

        change(field(element, "maxAttempts"), { value: "" });
        await flush();
        expect($(element, ".save-button").disabled).toBe(false);
    });

    it("saves, then reads the settings back until they match", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        const { element, toasts } = await renderLoaded();
        await makeDirty(element);
        setValidity(element, true);
        saveSettings.mockResolvedValue("0Af000000000001AAA");
        getSettings.mockClear();
        getConnection.mockClear();

        $(element, ".save-button").click();
        await flush();

        const sent = JSON.parse(saveSettings.mock.calls[0][0].settingsJson);
        expect(sent.active).toBe(true);
        expect(sent.namedCredential).toBe("Google_Drive");
        expect(toasts.map((t) => t.variant)).toEqual(["info"]);
        expect($(element, ".save-button").disabled).toBe(true);

        // First read-back: deployment not finished yet.
        getSettings.mockResolvedValueOnce(SETTINGS);
        jest.advanceTimersByTime(SAVE_POLL_MS);
        await flush();
        expect(toasts).toHaveLength(1);

        // Second read-back: one failed read is retried, not reported.
        getSettings.mockRejectedValueOnce(new Error("timeout"));
        jest.advanceTimersByTime(SAVE_POLL_MS);
        await flush();
        expect(toasts).toHaveLength(1);

        // Third read-back: new values are live.
        getSettings.mockResolvedValueOnce({ ...SETTINGS, active: true });
        jest.advanceTimersByTime(SAVE_POLL_MS);
        await flush();

        expect(getSettings).toHaveBeenCalledTimes(3);
        expect(toasts[1]).toMatchObject({ message: "c.CFC_Saved", variant: "success" });
        expect(getConnection).toHaveBeenCalledTimes(1);
        expect(field(element, "active").checked).toBe(true);
        expect($(element, ".save-button").disabled).toBe(true);
        expect($(element, ".cancel-button").disabled).toBe(true);
    });

    it("warns when the saved values don't show up in time", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        const { element, toasts } = await renderLoaded();
        await makeDirty(element);
        setValidity(element, true);
        saveSettings.mockResolvedValue("0Af000000000001AAA");
        getSettings.mockClear();

        $(element, ".save-button").click();
        await flush();
        for (let i = 0; i < SAVE_MAX_POLLS; i++) {
            jest.advanceTimersByTime(SAVE_POLL_MS);
            // eslint-disable-next-line no-await-in-loop
            await flush();
        }

        expect(getSettings).toHaveBeenCalledTimes(SAVE_MAX_POLLS);
        expect(toasts[toasts.length - 1]).toMatchObject({ message: "c.CFC_Save_Slow", variant: "warning" });
        jest.advanceTimersByTime(SAVE_POLL_MS * 3);
        await flush();
        expect(getSettings).toHaveBeenCalledTimes(SAVE_MAX_POLLS);
        expect($(element, ".save-button").disabled).toBe(false);
    });

    it("shows an error toast when the save is rejected", async () => {
        const { element, toasts } = await renderLoaded();
        await makeDirty(element);
        setValidity(element, true);
        saveSettings.mockRejectedValue({ body: { message: "Delay must be 0 to 10 minutes." } });

        $(element, ".save-button").click();
        await flush();

        expect(toasts).toEqual([
            expect.objectContaining({ message: "Delay must be 0 to 10 minutes.", variant: "error" })
        ]);
        expect($(element, ".save-button").disabled).toBe(false);
    });

    it("does not save when a field is invalid", async () => {
        const { element, toasts } = await renderLoaded();
        await makeDirty(element);
        setValidity(element, false);

        $(element, ".save-button").click();
        await flush();

        expect(saveSettings).not.toHaveBeenCalled();
        expect(toasts).toHaveLength(0);
    });

    it("connect opens the sign-in URL in the same tab", async () => {
        const open = jest.spyOn(window, "open").mockImplementation(() => null);
        getConnectUrl.mockResolvedValue("https://example.my.salesforce.com/services/auth/xds/Google");
        const { element } = await renderLoaded();

        $(element, "lightning-datatable").dispatchEvent(
            new CustomEvent("rowaction", { detail: { action: { name: "connect" }, row: CONNECTION.principals[1] } })
        );
        await flush();

        expect(getConnectUrl).toHaveBeenCalledWith({ principalKey: "Google_Drive_EC/Backup" });
        expect(open).toHaveBeenCalledWith("https://example.my.salesforce.com/services/auth/xds/Google", "_self");
        open.mockRestore();
    });

    it("connect errors show a toast", async () => {
        const open = jest.spyOn(window, "open").mockImplementation(() => null);
        getConnectUrl.mockRejectedValue({ body: { message: "You can't change Cloud Connector settings." } });
        const { element, toasts } = await renderLoaded();

        $(element, "lightning-datatable").dispatchEvent(
            new CustomEvent("rowaction", { detail: { action: { name: "connect" }, row: CONNECTION.principals[0] } })
        );
        await flush();

        expect(open).not.toHaveBeenCalled();
        expect(toasts[0]).toMatchObject({ message: "You can't change Cloud Connector settings.", variant: "error" });
        open.mockRestore();
    });

    it("test connection shows the signed-in account", async () => {
        testConnection.mockResolvedValue({ email: "drive@example.com", usageBytes: 1024, limitBytes: null });
        const { element } = await renderLoaded();

        $(element, ".test-button").click();
        await flush();

        expect(testConnection).toHaveBeenCalledTimes(1);
        // Labels resolve to their names in Jest; the real label has {0} {1} {2} placeholders.
        expect($(element, ".account-result").textContent).toBe("c.CFC_Connection_Ok");
        expect($(element, ".account-error")).toBeNull();
        expect($(element, ".test-button").disabled).toBe(false);
    });

    it("test connection shows the provider error", async () => {
        testConnection.mockRejectedValue({ body: { message: "Google Drive error 401: Invalid Credentials" } });
        const { element } = await renderLoaded();

        $(element, ".test-button").click();
        await flush();

        expect($(element, ".account-error").textContent).toBe("Google Drive error 401: Invalid Credentials");
        expect($(element, ".account-result")).toBeNull();
    });

    it("refresh reloads settings and accounts", async () => {
        const { element } = await renderLoaded();

        $(element, "lightning-button-icon").click();
        await flush();

        expect(getSettings).toHaveBeenCalledTimes(2);
        expect(getConnection).toHaveBeenCalledTimes(2);
    });

    it("stops polling when removed from the page", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        const { element } = await renderLoaded();
        await makeDirty(element);
        setValidity(element, true);
        saveSettings.mockResolvedValue("0Af000000000001AAA");
        $(element, ".save-button").click();
        await flush();
        getSettings.mockClear();

        document.body.removeChild(element);
        jest.advanceTimersByTime(SAVE_POLL_MS * 2);
        await flush();

        expect(getSettings).not.toHaveBeenCalled();
    });
});

describe("formatBytes", () => {
    it("formats sizes with binary units", () => {
        expect(formatBytes(0)).toBe("0 B");
        expect(formatBytes(512)).toBe("512 B");
        expect(formatBytes(1536)).toBe("1.5 KB");
        expect(formatBytes(15 * 1024 * 1024 * 1024)).toBe("15.0 GB");
        expect(formatBytes(3 * 1024 ** 5)).toBe("3072.0 TB");
    });

    it("treats a missing limit as unlimited", () => {
        expect(formatBytes(null)).toBe("c.CFC_Unlimited");
        expect(formatBytes(undefined)).toBe("c.CFC_Unlimited");
    });
});
