import { createElement } from "@lwc/engine-dom";
import CloudObjectModal, { MAX_OPTIONS } from "c/cloudObjectModal";
import getAvailableObjects from "@salesforce/apex/CloudConnectorAdminController.getAvailableObjects";

jest.mock("@salesforce/apex/CloudConnectorAdminController.getAvailableObjects", () => ({ default: jest.fn() }), {
    virtual: true
});

const OBJECTS = [
    { label: "Account", value: "Account" },
    { label: "Contact", value: "Contact" },
    { label: "Invoice", value: "Invoice__c" },
    { label: "Lead", value: "Lead" }
];
const ACCOUNTS = [{ label: "Google Drive", value: "a3B000000000001AAA" }];

const flush = () => new Promise((resolve) => process.nextTick(resolve));

async function render({ objects = OBJECTS, ...props } = {}) {
    getAvailableObjects.mockResolvedValue(objects);
    const element = createElement("c-cloud-object-modal", { is: CloudObjectModal });
    Object.assign(element, { accounts: ACCOUNTS, configured: [], ...props });
    document.body.appendChild(element);
    await flush();
    await flush();
    const closed = jest.fn();
    element.addEventListener("close", (event) => closed(event.detail.result));
    stubValidity(element);
    return { element, closed };
}

/** Base-component stubs have no reportValidity. */
function stubValidity(element, valid = true) {
    element.shadowRoot.querySelectorAll("[data-validate]").forEach((input) => {
        input.reportValidity = () => valid;
    });
}

const $ = (element, selector) => element.shadowRoot.querySelector(selector);
const $$ = (element, selector) => [...element.shadowRoot.querySelectorAll(selector)];
const optionValues = (element) => $$(element, ".object-option").map((row) => row.dataset.value);

async function type(element, text) {
    const input = $(element, ".search-input");
    input.value = text;
    input.dispatchEvent(new CustomEvent("input"));
    await flush();
}

async function key(element, name) {
    $(element, ".search-input").dispatchEvent(new KeyboardEvent("keydown", { key: name }));
    await flush();
}

describe("c-cloud-object-modal", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it("lists objects that are not configured yet", async () => {
        const { element } = await render({ configured: ["lead"] });

        expect(optionValues(element)).toEqual(["Account", "Contact", "Invoice__c"]);
        expect($(element, ".no-matches")).toBeNull();
    });

    it("filters by label or API name as the user types", async () => {
        const { element } = await render();

        await type(element, "invoice__");
        expect(optionValues(element)).toEqual(["Invoice__c"]);

        await type(element, "cont");
        expect(optionValues(element)).toEqual(["Contact"]);

        await type(element, "zzz");
        expect(optionValues(element)).toEqual([]);
        expect($(element, ".no-matches")).not.toBeNull();
    });

    it("picks an object with a click, clears it and saves the choice", async () => {
        const { element, closed } = await render();

        $$(element, ".object-option")[1].click();
        await flush();
        expect($(element, ".selected-object").value).toBe("Contact (Contact)");
        expect($(element, ".search-input")).toBeNull();

        $(element, ".clear-button").click();
        await flush();
        expect($(element, ".search-input")).not.toBeNull();

        $$(element, ".object-option")[0].click();
        await flush();
        stubValidity(element);
        $(element, ".save-button").click();

        expect(closed).toHaveBeenCalledWith({
            id: undefined,
            objectApiName: "Account",
            accountId: ACCOUNTS[0].value,
            active: true
        });
    });

    it("supports arrow keys and Enter", async () => {
        const { element } = await render();

        await key(element, "ArrowDown");
        await key(element, "ArrowDown");
        expect($$(element, ".object-option")[1].getAttribute("aria-selected")).toBe("true");
        await key(element, "ArrowUp");
        await key(element, "ArrowUp");
        expect($$(element, ".object-option")[3].classList).toContain("is-highlighted");

        await key(element, "Enter");
        expect($(element, ".selected-object").value).toBe("Lead (Lead)");
    });

    it("selects the only match on Enter", async () => {
        const { element } = await render();

        await type(element, "acc");
        await key(element, "Enter");

        expect($(element, ".selected-object").value).toBe("Account (Account)");
    });

    it("blocks save without an object", async () => {
        const { element, closed } = await render();

        $(element, ".save-button").click();
        await flush();

        expect(closed).not.toHaveBeenCalled();
        expect($(element, ".object-error")).not.toBeNull();
        expect($(element, ".slds-form-element").classList).toContain("slds-has-error");
    });

    it("caps the list and says there are more", async () => {
        const many = Array.from({ length: MAX_OPTIONS + 5 }, (_, i) => ({ label: `Object ${i}`, value: `Obj${i}__c` }));
        const { element } = await render({ objects: many });
        await flush();

        expect(optionValues(element)).toHaveLength(MAX_OPTIONS);
        expect($(element, ".more-results")).not.toBeNull();
    });

    it("shows a spinner while loading and the error if loading fails", async () => {
        let resolve;
        getAvailableObjects.mockReturnValue(new Promise((done) => (resolve = done)));
        const element = createElement("c-cloud-object-modal", { is: CloudObjectModal });
        document.body.appendChild(element);
        await flush();
        expect(element.shadowRoot.querySelector(".objects-loading")).not.toBeNull();
        expect(element.shadowRoot.querySelector(".no-matches")).toBeNull();
        resolve([{ label: "Account", value: "Account" }]);
        await flush();
        await flush();
        expect(element.shadowRoot.querySelector(".objects-loading")).toBeNull();
        expect(optionValues(element)).toEqual(["Account"]);

        document.body.removeChild(element);
        getAvailableObjects.mockRejectedValue({ body: { message: "No access" } });
        const failed = createElement("c-cloud-object-modal", { is: CloudObjectModal });
        document.body.appendChild(failed);
        await flush();
        await flush();
        expect(failed.shadowRoot.querySelector(".load-error").textContent.trim()).toBe("No access");
        expect(failed.shadowRoot.querySelector(".no-matches")).toBeNull();
    });

    it("edits an existing setting without the picker", async () => {
        const setting = {
            id: "a3C000000000001AAA",
            objectApiName: "Lead",
            objectLabel: "Lead",
            accountId: ACCOUNTS[0].value,
            active: false
        };
        const { element, closed } = await render({ setting });

        expect(getAvailableObjects).not.toHaveBeenCalled();
        expect($(element, ".search-input")).toBeNull();
        expect($(element, ".edit-object").textContent).toBe("Lead (Lead)");

        $(element, ".save-button").click();
        expect(closed).toHaveBeenCalledWith({
            id: setting.id,
            objectApiName: "Lead",
            accountId: ACCOUNTS[0].value,
            active: false
        });
    });

    it("returns nothing on cancel", async () => {
        const { element, closed } = await render();

        $(element, ".cancel-button").click();

        expect(closed).toHaveBeenCalledWith(undefined);
    });
});
