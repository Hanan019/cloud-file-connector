import { createElement } from "@lwc/engine-dom";
import CloudConnectorSettings, { SAVE_POLL_MS, SAVE_MAX_POLLS } from "c/cloudConnectorSettings";
import getSettings from "@salesforce/apex/CloudConnectorAdminController.getSettings";
import saveSettings from "@salesforce/apex/CloudConnectorAdminController.saveSettings";
import getAccounts from "@salesforce/apex/CloudConnectorAdminController.getAccounts";
import getObjectSettings from "@salesforce/apex/CloudConnectorAdminController.getObjectSettings";
import setRetrySchedule from "@salesforce/apex/CloudConnectorAdminController.setRetrySchedule";

jest.mock("@salesforce/apex/CloudConnectorAdminController.getSettings", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.setRetrySchedule", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.saveSettings", () => ({ default: jest.fn() }), {
    virtual: true
});
// Child cards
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
jest.mock("@salesforce/apex/CloudConnectorAdminController.getObjectSettings", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.saveObjectSetting", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.removeObjectSetting", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock(
    "@salesforce/apex/CloudConnectorAdminController.getAvailableObjects",
    () => {
        const { createApexTestWireAdapter } = require("@salesforce/sfdx-lwc-jest");
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);
// lightning/modal and lightning/confirm have no Jest stubs; the dialogs are mocked as modules.
jest.mock("c/cloudAccountModal", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });
jest.mock("c/cloudObjectModal", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });
jest.mock("lightning/confirm", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });

const SETTINGS = {
    active: false,
    delayMinutes: 0,
    maxFileSizeMb: 10,
    maxAttempts: 3,
    deleteAfterVerify: true,
    shareWithLink: true,
    canEdit: true,
    maxAccounts: 3,
    maxFileSizeLimitMb: 20,
    providers: [{ label: "Google Drive", value: "Google_Drive" }]
};

const flush = () => new Promise((resolve) => process.nextTick(resolve));

async function render(settings = SETTINGS) {
    getSettings.mockResolvedValue(settings);
    const element = createElement("c-cloud-connector-settings", { is: CloudConnectorSettings });
    document.body.appendChild(element);
    await flush();
    await flush();
    return element;
}

function input(element, name) {
    return [...element.shadowRoot.querySelectorAll("lightning-input")].find((field) => field.name === name);
}

/** Base component stubs have no validation; treat every field as valid. */
function clickSave(element) {
    element.shadowRoot.querySelectorAll("[data-validate]").forEach((field) => {
        field.reportValidity = () => true;
    });
    element.shadowRoot.querySelector(".save-button").click();
}

function change(target, props) {
    Object.assign(target, props);
    target.dispatchEvent(new CustomEvent("change"));
}

describe("c-cloud-connector-settings", () => {
    beforeEach(() => {
        getAccounts.mockResolvedValue([]);
        getObjectSettings.mockResolvedValue([]);
    });

    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
        jest.useRealTimers();
    });

    it("shows the global settings and both cards", async () => {
        const element = await render();

        expect(input(element, "active").checked).toBe(false);
        expect(input(element, "delayMinutes").value).toBe(0);
        expect(element.shadowRoot.querySelector(".read-only")).toBeNull();
        const accounts = element.shadowRoot.querySelector("c-cloud-storage-accounts");
        expect(accounts.canEdit).toBe(true);
        expect(accounts.maxAccounts).toBe(3);
        expect(accounts.providers).toEqual(SETTINGS.providers);
        expect(element.shadowRoot.querySelector("c-cloud-object-settings").canEdit).toBe(true);
    });

    it("limits the file size to what the org can move", async () => {
        const element = await render();
        expect(input(element, "maxFileSizeMb").max).toBe(20);

        document.body.removeChild(element);
        const oldLimits = await render({ ...SETTINGS, maxFileSizeLimitMb: 10 });
        expect(input(oldLimits, "maxFileSizeMb").max).toBe(10);
    });

    it("is read-only without the manage permission", async () => {
        const element = await render({ ...SETTINGS, canEdit: false });

        expect(element.shadowRoot.querySelector(".read-only")).not.toBeNull();
        expect(input(element, "active").disabled).toBe(true);
        expect(element.shadowRoot.querySelector(".save-button").disabled).toBe(true);
    });

    it("enables save when dirty and cancel restores the saved values", async () => {
        const element = await render();
        const save = element.shadowRoot.querySelector(".save-button");
        expect(save.disabled).toBe(true);

        change(input(element, "active"), { checked: true });
        change(input(element, "maxAttempts"), { value: "5" });
        await flush();
        expect(save.disabled).toBe(false);

        element.shadowRoot.querySelector(".cancel-button").click();
        await flush();
        expect(input(element, "active").checked).toBe(false);
        expect(save.disabled).toBe(true);
    });

    it("saves and waits until the read-back shows the new values", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        const element = await render();
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        saveSettings.mockResolvedValue("0Af000000000001");

        change(input(element, "active"), { checked: true });
        await flush();
        clickSave(element);
        await flush();

        expect(JSON.parse(saveSettings.mock.calls[0][0].settingsJson).active).toBe(true);
        getSettings.mockResolvedValueOnce(SETTINGS).mockResolvedValueOnce({ ...SETTINGS, active: true });
        jest.advanceTimersByTime(SAVE_POLL_MS);
        await flush();
        jest.advanceTimersByTime(SAVE_POLL_MS);
        await flush();

        const variants = toasts.mock.calls.map((call) => call[0].detail.variant);
        expect(variants).toEqual(["info", "success"]);
        expect(element.shadowRoot.querySelector(".save-button").disabled).toBe(true);
    });

    it("warns when the save doesn't show up in time", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        const element = await render();
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        saveSettings.mockResolvedValue("0Af000000000001");

        change(input(element, "active"), { checked: true });
        await flush();
        clickSave(element);
        await flush();
        getSettings.mockRejectedValueOnce(new Error("busy")).mockResolvedValue(SETTINGS);
        for (let i = 0; i < SAVE_MAX_POLLS; i++) {
            jest.advanceTimersByTime(SAVE_POLL_MS);
            // eslint-disable-next-line no-await-in-loop
            await flush();
        }

        expect(toasts.mock.calls.at(-1)[0].detail.variant).toBe("warning");
    });

    it("shows save errors", async () => {
        const element = await render();
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        saveSettings.mockRejectedValue({ body: { message: "Delay must be 0-10." } });

        change(input(element, "active"), { checked: true });
        await flush();
        clickSave(element);
        await flush();

        expect(toasts.mock.calls[0][0].detail).toMatchObject({ message: "Delay must be 0-10.", variant: "error" });
    });

    it("shows load errors", async () => {
        getSettings.mockRejectedValue({ body: { message: "Settings record missing" } });
        const element = createElement("c-cloud-connector-settings", { is: CloudConnectorSettings });
        document.body.appendChild(element);
        await flush();

        expect(element.shadowRoot.querySelector(".load-error").textContent).toBe("Settings record missing");
    });

    it("refresh reloads settings and both cards", async () => {
        const element = await render();
        getSettings.mockClear();
        getAccounts.mockClear();
        getObjectSettings.mockClear();

        element.shadowRoot.querySelector(".refresh-button").click();
        await flush();

        expect(getSettings).toHaveBeenCalledTimes(1);
        expect(getAccounts).toHaveBeenCalled();
        expect(getObjectSettings).toHaveBeenCalled();
    });

    it("reloads the other card when accounts or objects change", async () => {
        const element = await render();
        getAccounts.mockClear();
        getObjectSettings.mockClear();

        element.shadowRoot.querySelector("c-cloud-storage-accounts").dispatchEvent(new CustomEvent("accountschange"));
        element.shadowRoot.querySelector("c-cloud-object-settings").dispatchEvent(new CustomEvent("objectschange"));
        await flush();

        expect(getObjectSettings).toHaveBeenCalled();
        expect(getAccounts).toHaveBeenCalled();
    });

    it("shows the Get started steps until an account is connected and an object is added", async () => {
        getAccounts.mockResolvedValue([{ id: "a3B1", name: "Drive", connected: false, objectCount: 0 }]);
        const element = await render();
        await flush();

        const steps = [...element.shadowRoot.querySelectorAll(".setup-step")];
        expect(steps.map((step) => step.dataset.step)).toEqual(["auth", "account", "connect", "object", "page"]);
        const states = steps.map((step) => step.querySelector("lightning-icon").alternativeText);
        expect(states).toEqual([
            "c.CFC_Step_Done",
            "c.CFC_Step_Done",
            "c.CFC_Step_Todo",
            "c.CFC_Step_Todo",
            "c.CFC_Step_Todo"
        ]);
        expect(element.shadowRoot.querySelector("a.auth-link").getAttribute("href")).toBe(
            "/lightning/setup/AuthProviders/home"
        );
    });

    it("hides the Get started steps once set up, and for read-only users", async () => {
        getAccounts.mockResolvedValue([{ id: "a3B1", name: "Drive", connected: true, objectCount: 1 }]);
        getObjectSettings.mockResolvedValue([
            { id: "a3C1", objectApiName: "Lead", objectLabel: "Lead", accountName: "Drive", active: true }
        ]);
        let element = await render();
        await flush();
        expect(element.shadowRoot.querySelector(".setup-card")).toBeNull();

        document.body.removeChild(element);
        getAccounts.mockResolvedValue([]);
        getObjectSettings.mockResolvedValue([]);
        element = await render({ ...SETTINGS, canEdit: false });
        await flush();
        expect(element.shadowRoot.querySelector(".setup-card")).toBeNull();
    });

    it("warns while moving files is off", async () => {
        let element = await render();
        expect(element.shadowRoot.querySelector(".inactive-warning").textContent).toContain("c.CFC_Inactive_Warning");

        document.body.removeChild(element);
        element = await render({ ...SETTINGS, active: true });
        expect(element.shadowRoot.querySelector(".inactive-warning")).toBeNull();
    });

    it("turns the hourly retry on right away and reverts on error", async () => {
        const element = await render({ ...SETTINGS, retryScheduled: false });
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        const toggle = element.shadowRoot.querySelector("lightning-input.retry-toggle");
        expect(toggle.checked).toBe(false);

        setRetrySchedule.mockResolvedValueOnce();
        change(toggle, { checked: true });
        await flush();
        expect(setRetrySchedule).toHaveBeenCalledWith({ enabled: true });
        expect(toasts.mock.calls.at(-1)[0].detail.message).toBe("c.CFC_Auto_Retry_On");
        expect(saveSettings).not.toHaveBeenCalled();

        setRetrySchedule.mockRejectedValueOnce({ body: { message: "No permission" } });
        change(toggle, { checked: false });
        await flush();
        expect(toggle.checked).toBe(true);
        expect(toasts.mock.calls.at(-1)[0].detail).toMatchObject({ message: "No permission", variant: "error" });
    });

    it("disables the hourly retry switch for read-only users", async () => {
        const element = await render({ ...SETTINGS, canEdit: false, retryScheduled: true });
        const toggle = element.shadowRoot.querySelector("lightning-input.retry-toggle");
        expect(toggle.checked).toBe(true);
        expect(toggle.disabled).toBe(true);
    });
});
