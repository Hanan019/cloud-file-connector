import { createElement } from "@lwc/engine-dom";
import CloudFileList, { formatSize, POLL_MS, MAX_POLLS, PAGE_SIZE } from "c/cloudFileList";
import getFiles from "@salesforce/apex/CloudFileController.getFiles";
import retryFile from "@salesforce/apex/CloudFileController.retryFile";

jest.mock("@salesforce/apex/CloudFileController.getFiles", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/CloudFileController.retryFile", () => ({ default: jest.fn() }), { virtual: true });

const RECORD_ID = "00Q000000000001AAA";

const MOVED = {
    Id: "a01000000000001AAA",
    File_Name__c: "Contract.pdf",
    File_Extension__c: "pdf",
    Size_Bytes__c: 2048,
    Status__c: "Moved",
    Web_Url__c: "https://drive.google.com/file/d/F1/view",
    Preview_Url__c: "https://drive.google.com/file/d/F1/preview",
    Moved_On__c: "2026-11-05T10:00:00.000Z"
};
const PENDING = {
    Id: "a01000000000002AAA",
    File_Name__c: "Photo.png",
    File_Extension__c: "png",
    Size_Bytes__c: 500,
    Status__c: "Pending"
};
const SKIPPED = {
    Id: "a01000000000003AAA",
    File_Name__c: "Big.zip",
    File_Extension__c: "zip",
    Size_Bytes__c: 20 * 1024 * 1024,
    Status__c: "Skipped",
    Error_Message__c: "File is larger than 10 MB (ADR-0003)."
};

const flush = () => new Promise((resolve) => process.nextTick(resolve));

function render() {
    const element = createElement("c-cloud-file-list", { is: CloudFileList });
    element.recordId = RECORD_ID;
    document.body.appendChild(element);
    return element;
}

describe("c-cloud-file-list", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
        jest.useRealTimers();
    });

    it("retries a skipped file and shows it moving again", async () => {
        getFiles
            .mockResolvedValueOnce([MOVED, SKIPPED])
            .mockResolvedValue([MOVED, { ...SKIPPED, Status__c: "Pending" }]);
        retryFile.mockResolvedValue();
        const element = render();
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        await flush();

        const buttons = element.shadowRoot.querySelectorAll("lightning-button.retry-button");
        expect(buttons).toHaveLength(1);
        expect(buttons[0].dataset.id).toBe(SKIPPED.Id);
        buttons[0].click();
        await flush();
        await flush();

        expect(retryFile).toHaveBeenCalledWith({ cloudFileId: SKIPPED.Id });
        expect(toasts.mock.calls[0][0].detail).toMatchObject({ message: "c.CFC_Retry_Started", variant: "success" });
        expect(element.shadowRoot.querySelector("lightning-button.retry-button")).toBeNull();
    });

    it("shows why a retry failed", async () => {
        getFiles.mockResolvedValue([SKIPPED]);
        retryFile.mockRejectedValue({ body: { message: "This file can't be retried." } });
        const element = render();
        const toasts = jest.fn();
        element.addEventListener("lightning__showtoast", toasts);
        await flush();

        element.shadowRoot.querySelector("lightning-button.retry-button").click();
        await flush();
        await flush();

        expect(toasts.mock.calls[0][0].detail).toMatchObject({
            message: "This file can't be retried.",
            variant: "error"
        });
        expect(element.shadowRoot.querySelector("lightning-button.retry-button").disabled).toBe(false);
    });

    it("lists files with link, size and status", async () => {
        getFiles.mockResolvedValue([MOVED, SKIPPED]);
        const element = render();
        await flush();

        expect(getFiles).toHaveBeenCalledWith({ recordId: RECORD_ID });
        const card = element.shadowRoot.querySelector("lightning-card");
        expect(card.title).toBe("c.CFC_Cloud_Files (2)");

        const link = element.shadowRoot.querySelector("a.file-link");
        expect(link.textContent).toBe("Contract.pdf");
        expect(link.href).toBe(MOVED.Web_Url__c);

        const icons = [...element.shadowRoot.querySelectorAll("lightning-icon")].map((i) => i.iconName);
        expect(icons).toEqual(["doctype:pdf", "doctype:zip"]);

        const status = element.shadowRoot.querySelector("lightning-badge.file-status");
        expect(status.label).toBe("c.CFC_Status_Skipped");
        expect(status.iconName).toBe("utility:info");
        // The reason is visible text, not only a tooltip.
        const reason = element.shadowRoot.querySelector(".file-reason");
        expect(reason.textContent).toBe(SKIPPED.Error_Message__c);
    });

    it("shows a file waiting in a backfill without polling for it", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        getFiles.mockResolvedValue([{ ...PENDING, Status__c: "Queued" }]);
        const element = render();
        await flush();

        const status = element.shadowRoot.querySelector("lightning-badge.file-status");
        expect(status.label).toBe("c.CFC_Status_Queued");
        jest.advanceTimersByTime(60000);
        await flush();
        expect(getFiles).toHaveBeenCalledTimes(1);
        jest.useRealTimers();
    });

    it("shows a failed file with its error and the upload date", async () => {
        getFiles.mockResolvedValue([
            {
                ...PENDING,
                Status__c: "Failed",
                Error_Message__c: "Drive returned 403",
                CreatedDate: "2026-11-05T09:00:00.000Z"
            }
        ]);
        const element = render();
        await flush();

        expect(element.shadowRoot.querySelector("lightning-badge.file-status").iconName).toBe("utility:error");
        const reason = element.shadowRoot.querySelector(".file-reason");
        expect(reason.textContent).toBe("Drive returned 403");
        expect(reason.className).toContain("slds-text-color_error");
        expect(element.shadowRoot.querySelector("lightning-formatted-date-time").value).toBe(
            "2026-11-05T09:00:00.000Z"
        );
    });

    it("shows the first rows and a View all button when there are many files", async () => {
        const rows = Array.from({ length: PAGE_SIZE + 2 }, (_, i) => ({ ...MOVED, Id: `a0100000000000${i}AAA` }));
        getFiles.mockResolvedValue(rows);
        const element = render();
        await flush();

        expect(element.shadowRoot.querySelectorAll("li")).toHaveLength(PAGE_SIZE);
        const toggle = element.shadowRoot.querySelector("lightning-button.toggle-all");
        expect(toggle.label).toBe("c.CFC_View_All");

        toggle.click();
        await flush();
        expect(element.shadowRoot.querySelectorAll("li")).toHaveLength(PAGE_SIZE + 2);
        expect(toggle.label).toBe("c.CFC_Show_Less");
    });

    it("hides View all when the list is short", async () => {
        getFiles.mockResolvedValue([MOVED]);
        const element = render();
        await flush();
        expect(element.shadowRoot.querySelector("lightning-button.toggle-all")).toBeNull();
    });

    it("shows the empty state", async () => {
        getFiles.mockResolvedValue([]);
        const element = render();
        await flush();

        expect(element.shadowRoot.querySelector(".empty").textContent).toBe("c.CFC_No_Files");
        expect(element.shadowRoot.querySelector("a.file-link")).toBeNull();
    });

    it("shows an error when loading fails", async () => {
        getFiles.mockRejectedValue({ body: { message: "No access to Cloud_File__c" } });
        const element = render();
        await flush();

        const alert = element.shadowRoot.querySelector('[role="alert"]');
        expect(alert.textContent).toBe("c.CFC_Load_Error No access to Cloud_File__c");
        expect(element.shadowRoot.querySelector(".empty")).toBeNull();
    });

    it("opens the preview in a modal and closes it", async () => {
        getFiles.mockResolvedValue([MOVED]);
        const openSpy = jest.spyOn(window, "open").mockImplementation(() => null);
        const element = render();
        await flush();

        element.shadowRoot.querySelector("a.file-link").click();
        await flush();

        const frame = element.shadowRoot.querySelector("iframe.preview-frame");
        expect(frame.src).toBe(MOVED.Preview_Url__c);
        expect(element.shadowRoot.querySelector("#cfc-preview-title, .slds-modal__title").textContent).toContain(
            "Contract.pdf"
        );

        element.shadowRoot.querySelector("lightning-button.open-button").click();
        expect(openSpy).toHaveBeenCalledWith(MOVED.Web_Url__c, "_blank", "noopener");

        element.shadowRoot.querySelector("lightning-button.close-button").click();
        await flush();
        expect(element.shadowRoot.querySelector("iframe")).toBeNull();
        openSpy.mockRestore();
    });

    it("closes the preview with Escape", async () => {
        getFiles.mockResolvedValue([MOVED]);
        const element = render();
        await flush();
        element.shadowRoot.querySelector("a.file-link").click();
        await flush();

        element.shadowRoot
            .querySelector("section[role='dialog']")
            .dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
        await flush();

        expect(element.shadowRoot.querySelector("iframe")).toBeNull();
    });

    it("polls while a file is moving and stops once it is moved", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        getFiles.mockResolvedValueOnce([PENDING]).mockResolvedValueOnce([{ ...MOVED, Id: PENDING.Id }]);
        const element = render();
        await flush();

        expect(element.shadowRoot.querySelector(".file-status").label).toBe("c.CFC_Status_Pending");
        expect(element.shadowRoot.querySelector("a.file-link")).toBeNull();

        jest.advanceTimersByTime(POLL_MS);
        // Background reload: the list stays, no spinner.
        expect(element.shadowRoot.querySelector("lightning-spinner")).toBeNull();
        await flush();

        expect(getFiles).toHaveBeenCalledTimes(2);
        expect(element.shadowRoot.querySelector("a.file-link")).not.toBeNull();

        jest.advanceTimersByTime(POLL_MS * 3);
        await flush();
        expect(getFiles).toHaveBeenCalledTimes(2);
    });

    it("stops polling after the maximum number of tries", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        getFiles.mockResolvedValue([PENDING]);
        const element = render();
        await flush();
        expect(element.shadowRoot.querySelector(".still-moving")).toBeNull();

        for (let i = 0; i < MAX_POLLS + 3; i++) {
            jest.advanceTimersByTime(POLL_MS);
            // eslint-disable-next-line no-await-in-loop
            await flush();
        }

        expect(getFiles).toHaveBeenCalledTimes(MAX_POLLS + 1);
        expect(element.shadowRoot.querySelector(".still-moving").textContent).toContain("c.CFC_Still_Moving");
    });

    it("confirms an upload with a toast", async () => {
        getFiles.mockResolvedValue([]);
        const element = render();
        await flush();
        const handler = jest.fn();
        element.addEventListener("lightning__showtoast", handler);

        element.shadowRoot
            .querySelector("lightning-file-upload")
            .dispatchEvent(new CustomEvent("uploadfinished", { detail: { files: [{}, {}] } }));
        await flush();

        expect(handler).toHaveBeenCalledTimes(1);
        expect(handler.mock.calls[0][0].detail.variant).toBe("success");
        expect(getFiles).toHaveBeenCalledTimes(2);
    });

    it("opens the file in cloud storage when it has no embeddable preview", async () => {
        getFiles.mockResolvedValue([{ ...MOVED, Preview_Url__c: null }]);
        const openSpy = jest.spyOn(window, "open").mockImplementation(() => null);
        const element = render();
        await flush();

        element.shadowRoot.querySelector("a.file-link").click();
        await flush();

        expect(openSpy).toHaveBeenCalledWith(MOVED.Web_Url__c, "_blank", "noopener");
        expect(element.shadowRoot.querySelector("section[role='dialog']")).toBeNull();
        openSpy.mockRestore();
    });

    it("closes the preview with the header close button", async () => {
        getFiles.mockResolvedValue([MOVED]);
        const element = render();
        await flush();
        element.shadowRoot.querySelector("a.file-link").click();
        await flush();

        element.shadowRoot.querySelector("lightning-button-icon.header-close").click();
        await flush();
        expect(element.shadowRoot.querySelector("section[role='dialog']")).toBeNull();
    });

    it("reloads after an upload and on refresh", async () => {
        getFiles.mockResolvedValue([]);
        const element = render();
        await flush();

        element.shadowRoot.querySelector("lightning-file-upload").dispatchEvent(new CustomEvent("uploadfinished"));
        await flush();
        element.shadowRoot.querySelector("lightning-button-icon").click();
        await flush();

        expect(getFiles).toHaveBeenCalledTimes(3);
        expect(element.shadowRoot.querySelector("lightning-file-upload").recordId).toBe(RECORD_ID);
    });

    it("stops polling when removed from the page", async () => {
        jest.useFakeTimers({ doNotFake: ["nextTick"] });
        getFiles.mockResolvedValue([PENDING]);
        const element = render();
        await flush();

        document.body.removeChild(element);
        jest.advanceTimersByTime(POLL_MS * 2);
        await flush();

        expect(getFiles).toHaveBeenCalledTimes(1);
    });
});

describe("formatSize", () => {
    it("formats bytes, KB and MB", () => {
        expect(formatSize(undefined)).toBe("");
        expect(formatSize(512)).toBe("512 B");
        expect(formatSize(2048)).toBe("2.0 KB");
        expect(formatSize(5 * 1024 * 1024)).toBe("5.0 MB");
    });
});
