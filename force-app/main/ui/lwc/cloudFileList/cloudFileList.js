import { LightningElement, api } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { errorMessage, formatLabel } from "c/cloudConnectorUtils";
import retryFile from "@salesforce/apex/CloudFileController.retryFile";
import getFiles from "@salesforce/apex/CloudFileController.getFiles";

import CLOUD_FILES from "@salesforce/label/c.CFC_Cloud_Files";
import UPLOAD from "@salesforce/label/c.CFC_Upload";
import REFRESH from "@salesforce/label/c.CFC_Refresh";
import LOADING from "@salesforce/label/c.CFC_Loading";
import NO_FILES from "@salesforce/label/c.CFC_No_Files";
import PREVIEW from "@salesforce/label/c.CFC_Preview";
import OPEN_IN_STORAGE from "@salesforce/label/c.CFC_Open_In_Storage";
import CLOSE from "@salesforce/label/c.CFC_Close";
import STATUS_PENDING from "@salesforce/label/c.CFC_Status_Pending";
import STATUS_FAILED from "@salesforce/label/c.CFC_Status_Failed";
import STATUS_SKIPPED from "@salesforce/label/c.CFC_Status_Skipped";
import STATUS_QUEUED from "@salesforce/label/c.CFC_Status_Queued";
import LOAD_ERROR from "@salesforce/label/c.CFC_Load_Error";
import VIEW_ALL from "@salesforce/label/c.CFC_View_All";
import SHOW_LESS from "@salesforce/label/c.CFC_Show_Less";
import FILES_UPLOADED from "@salesforce/label/c.CFC_Files_Uploaded";
import STILL_MOVING from "@salesforce/label/c.CFC_Still_Moving";
import RETRY from "@salesforce/label/c.CFC_Retry";
import RETRY_STARTED from "@salesforce/label/c.CFC_Retry_Started";

/** While a file is moving, reload every POLL_MS, at most MAX_POLLS times (≈ 3 minutes). */
export const POLL_MS = 5000;
export const MAX_POLLS = 36;
/** Rows shown before "View all". */
export const PAGE_SIZE = 10;
/** Same limit as CloudFileController.MAX_ROWS. */
export const MAX_ROWS = 200;

/** Badge per status; text + icon, so color is never the only signal. */
const STATUS = {
    Pending: { label: STATUS_PENDING, icon: "utility:sync" },
    Queued: { label: STATUS_QUEUED, icon: "utility:clock" },
    In_Progress: { label: STATUS_PENDING, icon: "utility:sync" },
    Failed: { label: STATUS_FAILED, icon: "utility:error", reasonClass: "slds-text-color_error" },
    Skipped: { label: STATUS_SKIPPED, icon: "utility:info", reasonClass: "slds-text-color_weak" }
};

const ICON_BY_EXTENSION = {
    pdf: "doctype:pdf",
    doc: "doctype:word",
    docx: "doctype:word",
    xls: "doctype:excel",
    xlsx: "doctype:excel",
    csv: "doctype:csv",
    ppt: "doctype:ppt",
    pptx: "doctype:ppt",
    txt: "doctype:txt",
    rtf: "doctype:rtf",
    zip: "doctype:zip",
    png: "doctype:image",
    jpg: "doctype:image",
    jpeg: "doctype:image",
    gif: "doctype:image",
    bmp: "doctype:image",
    svg: "doctype:image",
    webp: "doctype:image",
    mp3: "doctype:audio",
    wav: "doctype:audio",
    mp4: "doctype:video",
    mov: "doctype:video",
    html: "doctype:html",
    xml: "doctype:xml"
};

export function formatSize(bytes) {
    if (bytes === null || bytes === undefined) {
        return "";
    }
    if (bytes < 1024) {
        return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
        return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export default class CloudFileList extends LightningElement {
    @api recordId;

    labels = {
        upload: UPLOAD,
        refresh: REFRESH,
        loading: LOADING,
        noFiles: NO_FILES,
        preview: PREVIEW,
        openInStorage: OPEN_IN_STORAGE,
        close: CLOSE,
        stillMoving: STILL_MOVING,
        retry: RETRY
    };

    isRetrying = false;

    files = [];
    error;
    isLoading = false;
    selected;
    showAll = false;
    pollTimedOut = false;

    pollTimer;
    pollCount = 0;
    /** "dialog" or "link": where to move focus after the next render (preview opened / closed). */
    focusTarget;
    lastPreviewId;

    connectedCallback() {
        this.load();
    }

    disconnectedCallback() {
        this.stopPolling();
    }

    renderedCallback() {
        if (this.focusTarget === "dialog") {
            this.template.querySelector(".close-button")?.focus();
        } else if (this.focusTarget === "link") {
            this.template.querySelector(`a.file-link[data-id="${this.lastPreviewId}"]`)?.focus();
        }
        this.focusTarget = undefined;
    }

    get cardTitle() {
        const count = this.files.length >= MAX_ROWS ? `${MAX_ROWS}+` : this.files.length;
        return `${CLOUD_FILES} (${count})`;
    }

    get visibleFiles() {
        return this.showAll ? this.files : this.files.slice(0, PAGE_SIZE);
    }

    get hasMore() {
        return this.files.length > PAGE_SIZE;
    }

    get toggleLabel() {
        return this.showAll ? SHOW_LESS : formatLabel(VIEW_ALL, [this.files.length]);
    }

    get hasFiles() {
        return this.files.length > 0;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && !this.hasFiles;
    }

    /** background = poll: keep the list on screen without a spinner flashing every few seconds. */
    async load(background = false) {
        this.isLoading = !background;
        try {
            const rows = await getFiles({ recordId: this.recordId });
            this.files = (rows || []).map((row) => this.toView(row));
            this.error = undefined;
        } catch (e) {
            this.error = e?.body?.message ? `${LOAD_ERROR} ${e.body.message}` : LOAD_ERROR;
        } finally {
            this.isLoading = false;
        }
        this.schedulePoll();
    }

    toView(row) {
        const status = row.Status__c;
        const extension = (row.File_Extension__c || "").toLowerCase();
        const badge = STATUS[status];
        return {
            id: row.Id,
            name: row.File_Name__c || row.Id,
            iconName: ICON_BY_EXTENSION[extension] || "doctype:attachment",
            size: formatSize(row.Size_Bytes__c),
            date: row.Moved_On__c || row.CreatedDate,
            webUrl: row.Web_Url__c,
            previewUrl: row.Preview_Url__c,
            isMoved: status === "Moved" && !!row.Web_Url__c,
            isPending: status === "Pending" || status === "In_Progress",
            canRetry: status === "Failed" || status === "Skipped",
            statusText: badge?.label,
            statusIcon: badge?.icon,
            reason: badge?.reasonClass ? row.Error_Message__c : undefined,
            reasonClass: `file-reason slds-text-body_small slds-line-clamp_small ${badge?.reasonClass || ""}`
        };
    }

    /** Keeps reloading while any file is still moving, so the link appears without a page refresh. */
    schedulePoll() {
        this.stopPolling();
        const moving = this.files.some((file) => file.isPending);
        this.pollTimedOut = moving && this.pollCount >= MAX_POLLS;
        if (!moving || this.pollTimedOut) {
            return;
        }
        this.pollCount += 1;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.pollTimer = setTimeout(() => this.load(true), POLL_MS);
    }

    stopPolling() {
        if (this.pollTimer) {
            clearTimeout(this.pollTimer);
            this.pollTimer = undefined;
        }
    }

    handleRefresh() {
        this.pollCount = 0;
        this.load();
    }

    handleUploadFinished(event) {
        const count = event.detail?.files?.length || 0;
        if (count) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: CLOUD_FILES,
                    message: formatLabel(FILES_UPLOADED, [count]),
                    variant: "success"
                })
            );
        }
        this.pollCount = 0;
        this.load();
    }

    /** Sends a Failed or Skipped file through the transfer again, then follows it until it moves. */
    async handleRetry(event) {
        const file = this.files.find((row) => row.id === event.currentTarget.dataset.id);
        if (!file || this.isRetrying) {
            return;
        }
        this.isRetrying = true;
        try {
            await retryFile({ cloudFileId: file.id });
            this.toast(formatLabel(RETRY_STARTED, [file.name]), "success");
            this.pollCount = 0;
            await this.load(true);
        } catch (e) {
            this.toast(errorMessage(e), "error");
        } finally {
            this.isRetrying = false;
        }
    }

    toast(message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: CLOUD_FILES, message, variant }));
    }

    handleToggleAll() {
        this.showAll = !this.showAll;
    }

    handlePreview(event) {
        event.preventDefault();
        const id = event.currentTarget.dataset.id;
        const file = this.files.find((row) => row.id === id);
        if (!file?.previewUrl) {
            // No embeddable preview (e.g. link sharing off): open the file in cloud storage instead.
            window.open(file?.webUrl, "_blank", "noopener");
            return;
        }
        this.selected = file;
        this.lastPreviewId = id;
        this.focusTarget = "dialog";
    }

    handleOpenInStorage() {
        if (this.selected?.webUrl) {
            window.open(this.selected.webUrl, "_blank", "noopener");
        }
    }

    handleClosePreview() {
        this.selected = undefined;
        this.focusTarget = "link";
    }

    handleModalKeydown(event) {
        if (event.key === "Escape") {
            this.handleClosePreview();
        }
    }
}
