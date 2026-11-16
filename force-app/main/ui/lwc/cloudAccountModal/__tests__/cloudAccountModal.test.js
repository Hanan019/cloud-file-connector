import { createElement } from "@lwc/engine-dom";
import CloudAccountModal from "c/cloudAccountModal";
import getAuthProviders from "@salesforce/apex/CloudConnectorAdminController.getAuthProviders";

jest.mock("@salesforce/apex/CloudConnectorAdminController.getAuthProviders", () => ({ default: jest.fn() }), {
    virtual: true
});

const AUTH_PROVIDERS = {
    options: [
        { label: "Google_Drive_Auth", value: "Google_Drive_Auth" },
        { label: "Other Google (Other_Google)", value: "Other_Google" }
    ],
    defaultValue: "Google_Drive_Auth"
};

const PROVIDERS = [
    { label: "Google Drive", value: "GoogleDrive" },
    { label: "SharePoint", value: "SharePoint" }
];

const flush = () => new Promise((resolve) => process.nextTick(resolve));

async function render(props = {}, authProviders = AUTH_PROVIDERS) {
    getAuthProviders.mockResolvedValue(authProviders);
    const element = createElement("c-cloud-account-modal", { is: CloudAccountModal });
    Object.assign(element, { providers: PROVIDERS, ...props });
    document.body.appendChild(element);
    await flush();
    await flush();
    const closed = jest.fn();
    element.addEventListener("close", (event) => closed(event.detail.result));
    stubValidity(element);
    return { element, closed };
}

/** Base-component stubs have no reportValidity; `invalid` lists classes that report invalid. */
function stubValidity(element, invalid = []) {
    element.shadowRoot.querySelectorAll("[data-validate]").forEach((input) => {
        input.reportValidity = jest.fn(() => !invalid.some((name) => input.classList.contains(name)));
    });
}

const $ = (element, selector) => element.shadowRoot.querySelector(selector);

async function change(element, selector, value, { detail = false } = {}) {
    const input = $(element, selector);
    input.value = value;
    input.dispatchEvent(detail ? new CustomEvent("change", { detail: { value } }) : new CustomEvent("change"));
    await flush();
}

async function click(element, selector) {
    $(element, selector).click();
    await flush();
}

describe("c-cloud-account-modal", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it("defaults the provider to the first option", async () => {
        const { element } = await render();

        expect($(element, ".provider-input").value).toBe("GoogleDrive");
        expect($(element, ".provider-input").options).toEqual(PROVIDERS);
        expect($(element, ".name-input").required).toBe(true);
        expect($(element, ".name-input").label).toBeTruthy();
    });

    it("returns the trimmed name, provider and root folder on save", async () => {
        const { element, closed } = await render();

        await change(element, ".name-input", "  Sales Drive  ");
        await change(element, ".provider-input", "SharePoint", { detail: true });
        await change(element, ".root-input", " 1AbC_folder ");
        await click(element, ".save-button");

        expect(closed).toHaveBeenCalledTimes(1);
        expect(getAuthProviders).toHaveBeenLastCalledWith({ provider: "SharePoint" });
        expect(closed).toHaveBeenCalledWith({
            name: "Sales Drive",
            provider: "SharePoint",
            rootFolderId: "1AbC_folder",
            authProvider: "Google_Drive_Auth"
        });
    });

    it("returns an empty root folder when none is entered", async () => {
        const { element, closed } = await render();

        await change(element, ".name-input", "Drive");
        await click(element, ".save-button");

        expect(closed).toHaveBeenCalledWith({
            name: "Drive",
            provider: "GoogleDrive",
            rootFolderId: "",
            authProvider: "Google_Drive_Auth"
        });
    });

    it("blocks save while an input is invalid and reports every input", async () => {
        const { element, closed } = await render();
        stubValidity(element, ["name-input"]);

        await click(element, ".save-button");

        expect(closed).not.toHaveBeenCalled();
        element.shadowRoot.querySelectorAll("[data-validate]").forEach((input) => {
            expect(input.reportValidity).toHaveBeenCalled();
        });
    });

    it("returns undefined on cancel", async () => {
        const { element, closed } = await render();

        await change(element, ".name-input", "Drive");
        await click(element, ".cancel-button");

        expect(closed).toHaveBeenCalledTimes(1);
        expect(closed).toHaveBeenCalledWith(undefined);
    });

    it("handles a missing provider list", async () => {
        const { element } = await render({ providers: undefined });

        expect($(element, ".provider-input").value).toBeUndefined();
        expect(getAuthProviders).not.toHaveBeenCalled();
    });

    it("lists matching Auth Providers, preselects the default and returns the choice", async () => {
        const { element, closed } = await render();

        expect(getAuthProviders).toHaveBeenCalledWith({ provider: "GoogleDrive" });
        expect($(element, ".auth-provider-input").options).toEqual(AUTH_PROVIDERS.options);
        expect($(element, ".auth-provider-input").value).toBe("Google_Drive_Auth");
        expect($(element, ".no-auth-providers")).toBeNull();

        await change(element, ".name-input", "Drive");
        await change(element, ".auth-provider-input", "Other_Google", { detail: true });
        await click(element, ".save-button");

        expect(closed.mock.calls[0][0].authProvider).toBe("Other_Google");
    });

    it("says when no Auth Provider fits and shows load errors", async () => {
        const { element } = await render({}, { options: [], defaultValue: null });

        expect($(element, ".no-auth-providers")).not.toBeNull();
        expect($(element, ".no-auth-providers a.auth-link").getAttribute("href")).toBe(
            "/lightning/setup/AuthProviders/home"
        );
        expect($(element, ".auth-provider-input").value).toBeNull();

        getAuthProviders.mockRejectedValue({ body: { message: "No permission" } });
        await change(element, ".provider-input", "SharePoint", { detail: true });
        await flush();

        expect($(element, ".load-error").textContent).toBe("No permission");
        expect($(element, ".no-auth-providers")).toBeNull();
    });
});
