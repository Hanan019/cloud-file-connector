import { createElement } from "@lwc/engine-dom";
import CloudAccountModal from "c/cloudAccountModal";

const PROVIDERS = [
    { label: "Google Drive", value: "GoogleDrive" },
    { label: "SharePoint", value: "SharePoint" }
];

const flush = () => new Promise((resolve) => process.nextTick(resolve));

async function render(props = {}) {
    const element = createElement("c-cloud-account-modal", { is: CloudAccountModal });
    Object.assign(element, { providers: PROVIDERS, ...props });
    document.body.appendChild(element);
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
        expect(closed).toHaveBeenCalledWith({
            name: "Sales Drive",
            provider: "SharePoint",
            rootFolderId: "1AbC_folder"
        });
    });

    it("returns an empty root folder when none is entered", async () => {
        const { element, closed } = await render();

        await change(element, ".name-input", "Drive");
        await click(element, ".save-button");

        expect(closed).toHaveBeenCalledWith({ name: "Drive", provider: "GoogleDrive", rootFolderId: "" });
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
    });
});
