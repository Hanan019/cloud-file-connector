import { createElement } from "@lwc/engine-dom";
import CloudBackfill, { POLL_MS } from "c/cloudBackfill";
import LightningConfirm from "lightning/confirm";
import getObjectSettings from "@salesforce/apex/CloudConnectorAdminController.getObjectSettings";
import getBackfill from "@salesforce/apex/CloudConnectorAdminController.getBackfill";
import startBackfill from "@salesforce/apex/CloudConnectorAdminController.startBackfill";
import stopBackfill from "@salesforce/apex/CloudConnectorAdminController.stopBackfill";

jest.mock("@salesforce/apex/CloudConnectorAdminController.getObjectSettings", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.getBackfill", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.startBackfill", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("@salesforce/apex/CloudConnectorAdminController.stopBackfill", () => ({ default: jest.fn() }), {
    virtual: true
});
jest.mock("lightning/confirm", () => ({ __esModule: true, default: { open: jest.fn() } }), { virtual: true });
// Real label texts for the ones with values, so the tests see what users see.
jest.mock("@salesforce/label/c.CFC_Backfill_Estimated", () => ({ default: "{0}: {1} files ({2}) can move." }), {
    virtual: true
});
jest.mock("@salesforce/label/c.CFC_Backfill_Moving", () => ({ default: "Moving {0} files: {1} of {2} done." }), {
    virtual: true
});
jest.mock("@salesforce/label/c.CFC_Backfill_Left_Versions", () => ({ default: "{0} with older versions" }), {
    virtual: true
});
jest.mock("@salesforce/label/c.CFC_Backfill_Confirm", () => ({ default: "Move up to {0} existing {1} files?" }), {
    virtual: true
});
jest.mock("@salesforce/label/c.CFC_Backfill_Jobs", () => ({ default: "about {0} jobs" }), { virtual: true });

const OBJECTS = [
    { objectApiName: "Account", objectLabel: "Account", active: true },
    { objectApiName: "Lead", objectLabel: "Lead", active: true },
    { objectApiName: "Case", objectLabel: "Case", active: false }
];
const ESTIMATE = {
    id: "a3F000000000001AAA",
    objectApiName: "Account",
    objectLabel: "Account",
    mode: "Estimate",
    status: "Completed",
    active: false,
    recordsScanned: 250,
    filesEligible: 40,
    bytesEligible: 2048,
    filesMoved: 0,
    bytesMoved: 0,
    filesFailed: 0,
    filesChanged: 0,
    leftLinked: 0,
    leftVersions: 3,
    leftPublicLink: 0,
    leftTooLarge: 0
};
const MOVING = { ...ESTIMATE, mode: "Move", status: "Moving", active: true, filesMoved: 8, filesFailed: 2 };
const SETTINGS = { movingOn: true, deletesFiles: true, sharesLinks: true };

const flush = async () => {
    for (let i = 0; i < 6; i++) {
        // eslint-disable-next-line no-await-in-loop
        await new Promise((resolve) => process.nextTick(resolve));
    }
};

async function render(run, { settings = SETTINGS, objects = OBJECTS } = {}) {
    getObjectSettings.mockResolvedValue(objects);
    getBackfill.mockResolvedValue({ ...settings, run });
    const element = createElement("c-cloud-backfill", { is: CloudBackfill });
    document.body.appendChild(element);
    await flush();
    return element;
}

const find = (element, selector) => element.shadowRoot.querySelector(selector);

function validInput(element, valid = true) {
    find(element, ".max-files").reportValidity = () => valid;
}

describe("c-cloud-backfill", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
        jest.useRealTimers();
    });

    it("offers active objects and estimates the chosen one", async () => {
        const element = await render(undefined);
        const picker = find(element, ".object-picker");
        expect(picker.options.map((option) => option.value)).toEqual(["Account", "Lead"]);
        expect(find(element, ".estimate-button").disabled).toBe(true);
        expect(find(element, ".run")).toBeNull();

        picker.dispatchEvent(new CustomEvent("change", { detail: { value: "Lead" } }));
        await flush();
        find(element, ".estimate-button").click();
        await flush();

        expect(startBackfill).toHaveBeenCalledWith({ objectApiName: "Lead", moveFiles: false, maxFiles: null });
    });

    it("asks for an object first when none is active", async () => {
        const element = await render(undefined, { objects: [OBJECTS[2]] });
        expect(find(element, ".need-object")).not.toBeNull();
        expect(find(element, ".object-picker")).toBeNull();
    });

    it("shows the estimate, what stays and what a move does", async () => {
        const element = await render(ESTIMATE);

        expect(find(element, ".summary").textContent).toBe("Account: 40 files (2.0 KB) can move.");
        const left = [...element.shadowRoot.querySelectorAll(".left-line")].map((line) => line.textContent);
        expect(left).toEqual(["3 with older versions"]);
        const consequences = [...element.shadowRoot.querySelectorAll(".consequence")].map((line) => line.textContent);
        expect(consequences).toEqual(["c.CFC_Backfill_Deletes", "c.CFC_Backfill_Shares"]);
        expect(find(element, ".jobs").textContent).toBe("about 43 jobs");
        expect(find(element, ".stop-button")).toBeNull();
    });

    it("says so when files are only copied", async () => {
        const element = await render(ESTIMATE, { settings: { ...SETTINGS, deletesFiles: false, sharesLinks: false } });
        const consequences = [...element.shadowRoot.querySelectorAll(".consequence")].map((line) => line.textContent);
        expect(consequences).toEqual(["c.CFC_Backfill_Keeps"]);
    });

    it("offers Move only for the estimated object and only when files can move", async () => {
        const element = await render(ESTIMATE);
        expect(find(element, ".move-button")).not.toBeNull();
        find(element, ".object-picker").dispatchEvent(new CustomEvent("change", { detail: { value: "Lead" } }));
        await flush();
        expect(find(element, ".move-button")).toBeNull();

        const empty = await render({ ...ESTIMATE, filesEligible: 0 });
        expect(find(empty, ".move-button")).toBeNull();
        expect(find(empty, ".summary").textContent).toBe("c.CFC_Backfill_Nothing");
    });

    it("moves after confirming with the current settings", async () => {
        const element = await render(ESTIMATE);
        validInput(element);
        getBackfill.mockResolvedValue({ ...SETTINGS, sharesLinks: false, run: ESTIMATE }); // changed meanwhile
        LightningConfirm.open.mockResolvedValue(true);
        const input = find(element, ".max-files");
        input.value = "10";
        input.dispatchEvent(new CustomEvent("change"));
        find(element, ".move-button").click();
        await flush();

        expect(LightningConfirm.open.mock.calls[0][0].message).toBe(
            "Move up to 10 existing Account files? c.CFC_Backfill_Deletes"
        );
        expect(startBackfill).toHaveBeenCalledWith({ objectApiName: "Account", moveFiles: true, maxFiles: 10 });
    });

    it("never moves more files than were estimated", async () => {
        const element = await render(ESTIMATE);
        validInput(element);
        LightningConfirm.open.mockResolvedValue(true);
        find(element, ".move-button").click();
        await flush();
        expect(startBackfill).toHaveBeenCalledWith({ objectApiName: "Account", moveFiles: true, maxFiles: 40 });
    });

    it("does not move when cancelled, invalid or moving is off", async () => {
        const element = await render(ESTIMATE);
        const toast = jest.fn();
        element.addEventListener("lightning__showtoast", toast);
        validInput(element, false);
        find(element, ".move-button").click();
        await flush();
        expect(LightningConfirm.open).not.toHaveBeenCalled();

        validInput(element);
        LightningConfirm.open.mockResolvedValue(false);
        find(element, ".move-button").click();
        await flush();
        expect(LightningConfirm.open).toHaveBeenCalledTimes(1);

        getBackfill.mockResolvedValue({ ...SETTINGS, movingOn: false, run: ESTIMATE });
        find(element, ".move-button").click();
        await flush();
        expect(LightningConfirm.open).toHaveBeenCalledTimes(1);
        expect(toast.mock.calls.at(-1)[0].detail.message).toBe("c.CFC_Error_Backfill_Inactive");
        expect(startBackfill).not.toHaveBeenCalled();
    });

    it("shows progress, keeps reading it and stops when the run ends", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        const element = await render(MOVING);
        expect(find(element, ".summary").textContent).toBe("Moving Account files: 10 of 40 done.");
        expect(find(element, "lightning-progress-bar").value).toBe(25);
        expect(find(element, ".estimate-button").disabled).toBe(true);
        expect(find(element, ".move-button")).toBeNull();

        getBackfill.mockRejectedValueOnce(new Error("Network")); // one failed read doesn't end polling
        jest.advanceTimersByTime(POLL_MS);
        await flush();
        expect(find(element, ".load-error").textContent).toBe("Network");

        getBackfill.mockResolvedValue({
            ...SETTINGS,
            run: { ...MOVING, status: "Completed", active: false, filesMoved: 38 }
        });
        jest.advanceTimersByTime(POLL_MS);
        await flush();
        expect(find(element, ".load-error")).toBeNull();
        expect(find(element, ".summary").textContent).toBe("c.CFC_Backfill_Completed");
        expect(find(element, ".storage-note")).not.toBeNull();

        const reads = getBackfill.mock.calls.length;
        jest.advanceTimersByTime(POLL_MS * 3);
        await flush();
        expect(getBackfill).toHaveBeenCalledTimes(reads);
    });

    it("stops polling when the page is left", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        const element = await render(MOVING);
        document.body.removeChild(element);
        jest.advanceTimersByTime(POLL_MS * 2);
        await flush();
        expect(getBackfill).toHaveBeenCalledTimes(1);
    });

    it("stops a run once", async () => {
        const element = await render(MOVING);
        getBackfill.mockResolvedValue({ ...SETTINGS, run: { ...MOVING, status: "Stopping" } });
        find(element, ".stop-button").click();
        await flush();
        expect(stopBackfill).toHaveBeenCalledWith({ runId: MOVING.id });
        expect(find(element, ".summary").textContent).toBe("c.CFC_Backfill_Stopping");
        expect(find(element, ".stop-button")).toBeNull();
    });

    it.each([
        ["Scanning", true, "c.CFC_Backfill_Scanning"],
        ["Stopped", false, "c.CFC_Backfill_Stopped"],
        ["Failed", false, "c.CFC_Backfill_Failed"]
    ])("describes a %s run", async (status, active, summary) => {
        const element = await render({ ...MOVING, status, active, message: "Why" });
        expect(find(element, ".summary").textContent).toBe(summary);
        expect(find(element, ".run-message").textContent).toBe("Why");
        expect(find(element, ".move-button")).toBeNull();
    });

    it("shows a start error, e.g. when another admin's run is active", async () => {
        const element = await render(ESTIMATE);
        const toast = jest.fn();
        element.addEventListener("lightning__showtoast", toast);
        startBackfill.mockRejectedValueOnce({ body: { message: "Another run is still active." } });
        find(element, ".estimate-button").click();
        await flush();
        expect(toast.mock.calls[0][0].detail.message).toBe("Another run is still active.");
        expect(find(element, ".estimate-button").disabled).toBe(false);
    });
});
