import { LightningElement, api } from "lwc";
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
import LOAD_ERROR from "@salesforce/label/c.CFC_Load_Error";

/** While a file is moving, reload every POLL_MS, at most MAX_POLLS times (≈ 3 minutes). */
export const POLL_MS = 5000;
export const MAX_POLLS = 36;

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
        close: CLOSE
    };

    files = [];
    error;
    isLoading = false;
    selected;

    pollTimer;
    pollCount = 0;

    connectedCallback() {
        this.load();
    }

    disconnectedCallback() {
        this.stopPolling();
    }

    get cardTitle() {
        return `${CLOUD_FILES} (${this.files.length})`;
    }

    get hasFiles() {
        return this.files.length > 0;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && !this.hasFiles;
    }

    async load() {
        this.isLoading = true;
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
        let statusText = "";
        if (status === "Pending" || status === "In_Progress") {
            statusText = STATUS_PENDING;
        } else if (status === "Failed") {
            statusText = STATUS_FAILED;
        } else if (status === "Skipped") {
            statusText = STATUS_SKIPPED;
        }
        return {
            id: row.Id,
            name: row.File_Name__c || row.Id,
            iconName: ICON_BY_EXTENSION[extension] || "doctype:attachment",
            size: formatSize(row.Size_Bytes__c),
            movedOn: row.Moved_On__c,
            webUrl: row.Web_Url__c,
            previewUrl: row.Preview_Url__c,
            isMoved: status === "Moved" && !!row.Web_Url__c,
            isPending: status === "Pending" || status === "In_Progress",
            statusText,
            reason: status === "Failed" || status === "Skipped" ? row.Error_Message__c : undefined
        };
    }

    /** Keeps reloading while any file is still moving, so the link appears without a page refresh. */
    schedulePoll() {
        this.stopPolling();
        const moving = this.files.some((file) => file.isPending);
        if (!moving || this.pollCount >= MAX_POLLS) {
            return;
        }
        this.pollCount += 1;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.pollTimer = setTimeout(() => this.load(), POLL_MS);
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

    handleUploadFinished() {
        this.pollCount = 0;
        this.load();
    }

    handlePreview(event) {
        event.preventDefault();
        const id = event.currentTarget.dataset.id;
        this.selected = this.files.find((file) => file.id === id);
    }

    handleOpenInStorage() {
        if (this.selected?.webUrl) {
            window.open(this.selected.webUrl, "_blank", "noopener");
        }
    }

    handleClosePreview() {
        this.selected = undefined;
    }

    handleModalKeydown(event) {
        if (event.key === "Escape") {
            this.handleClosePreview();
        }
    }
}
