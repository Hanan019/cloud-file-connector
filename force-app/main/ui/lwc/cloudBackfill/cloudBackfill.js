import { LightningElement, api } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import LightningConfirm from "lightning/confirm";
import { formatBytes, formatLabel, errorMessage } from "c/cloudConnectorUtils";

import getObjectSettings from "@salesforce/apex/CloudConnectorAdminController.getObjectSettings";
import getBackfill from "@salesforce/apex/CloudConnectorAdminController.getBackfill";
import startBackfill from "@salesforce/apex/CloudConnectorAdminController.startBackfill";
import stopBackfill from "@salesforce/apex/CloudConnectorAdminController.stopBackfill";

import TITLE from "@salesforce/label/c.CFC_Backfill_Title";
import HELP from "@salesforce/label/c.CFC_Backfill_Help";
import NEED_OBJECT from "@salesforce/label/c.CFC_Backfill_Need_Object";
import OBJECT from "@salesforce/label/c.CFC_Backfill_Object";
import ESTIMATE from "@salesforce/label/c.CFC_Backfill_Estimate";
import MOVE from "@salesforce/label/c.CFC_Backfill_Move";
import STOP from "@salesforce/label/c.CFC_Backfill_Stop";
import MAX from "@salesforce/label/c.CFC_Backfill_Max";
import MAX_HELP from "@salesforce/label/c.CFC_Backfill_Max_Help";
import SCANNING from "@salesforce/label/c.CFC_Backfill_Scanning";
import MOVING from "@salesforce/label/c.CFC_Backfill_Moving";
import STOPPING from "@salesforce/label/c.CFC_Backfill_Stopping";
import ESTIMATED from "@salesforce/label/c.CFC_Backfill_Estimated";
import NOTHING from "@salesforce/label/c.CFC_Backfill_Nothing";
import COMPLETED from "@salesforce/label/c.CFC_Backfill_Completed";
import STOPPED from "@salesforce/label/c.CFC_Backfill_Stopped";
import FAILED from "@salesforce/label/c.CFC_Backfill_Failed";
import LEFT from "@salesforce/label/c.CFC_Backfill_Left";
import LEFT_LINKED from "@salesforce/label/c.CFC_Backfill_Left_Linked";
import LEFT_VERSIONS from "@salesforce/label/c.CFC_Backfill_Left_Versions";
import LEFT_PUBLIC from "@salesforce/label/c.CFC_Backfill_Left_Public";
import LEFT_LARGE from "@salesforce/label/c.CFC_Backfill_Left_Large";
import LEFT_FAILED from "@salesforce/label/c.CFC_Backfill_Left_Failed";
import LEFT_CHANGED from "@salesforce/label/c.CFC_Backfill_Left_Changed";
import JOBS from "@salesforce/label/c.CFC_Backfill_Jobs";
import DELETES from "@salesforce/label/c.CFC_Backfill_Deletes";
import KEEPS from "@salesforce/label/c.CFC_Backfill_Keeps";
import SHARES from "@salesforce/label/c.CFC_Backfill_Shares";
import STORAGE_NOTE from "@salesforce/label/c.CFC_Backfill_Storage_Note";
import CONFIRM from "@salesforce/label/c.CFC_Backfill_Confirm";
import STARTED from "@salesforce/label/c.CFC_Backfill_Started";
import MOVING_OFF from "@salesforce/label/c.CFC_Error_Backfill_Inactive";
import LOADING from "@salesforce/label/c.CFC_Loading";

/** While a run is active, its progress is read again after this time. */
export const POLL_MS = 5000;
/** Records per scan job, same as BackfillService.SCAN_SCOPE. */
const RECORDS_PER_JOB = 100;

/**
 * Existing files card (ADR-0017): estimates and moves files that were in Salesforce before their object was set
 * up. Move is offered only for the object that was just estimated. The run lives on the server, so its progress is
 * still here after a page reload.
 */
export default class CloudBackfill extends LightningElement {
    labels = {
        title: TITLE,
        help: HELP,
        needObject: NEED_OBJECT,
        object: OBJECT,
        estimate: ESTIMATE,
        move: MOVE,
        stop: STOP,
        max: MAX,
        maxHelp: MAX_HELP,
        left: LEFT,
        storageNote: STORAGE_NOTE,
        loading: LOADING
    };

    objects = [];
    selectedObject;
    maxFiles;
    overview;
    error;
    isLoading = true;
    isBusy = false;

    pollTimer;
    detached = false;
    loadCount = 0;

    connectedCallback() {
        this.detached = false;
        this.load();
    }

    disconnectedCallback() {
        this.detached = true;
        this.stopPolling();
    }

    /** Reloads objects and the newest run (the parent calls this after objects change). */
    @api
    async load() {
        this.stopPolling();
        this.loadCount += 1;
        const current = this.loadCount;
        try {
            const [settings, overview] = await Promise.all([getObjectSettings(), getBackfill()]);
            if (this.detached || current !== this.loadCount) {
                return; // a newer load is under way
            }
            this.objects = (settings || [])
                .filter((setting) => setting.active)
                .map((setting) => ({ label: setting.objectLabel, value: setting.objectApiName }));
            this.overview = overview;
            this.selectObject();
            this.error = undefined;
        } catch (e) {
            if (this.detached || current !== this.loadCount) {
                return;
            }
            this.error = errorMessage(e);
        }
        this.isLoading = false;
        this.schedulePoll();
    }

    /** Keeps the choice; otherwise the object of the newest run, or the only object. */
    selectObject() {
        const available = (name) => this.objects.some((option) => option.value === name);
        if (available(this.selectedObject)) {
            return;
        }
        if (available(this.run?.objectApiName)) {
            this.selectedObject = this.run.objectApiName;
        } else {
            this.selectedObject = this.objects.length === 1 ? this.objects[0].value : undefined;
        }
    }

    // ---------- view state ----------

    get run() {
        return this.overview?.run;
    }

    get isActive() {
        return this.run?.active === true;
    }

    get hasObjects() {
        return this.objects.length > 0;
    }

    get showNeedObject() {
        return !this.isLoading && !this.error && !this.hasObjects;
    }

    get objectDisabled() {
        return this.isBusy || this.isActive;
    }

    get estimateDisabled() {
        return this.objectDisabled || !this.selectedObject;
    }

    get isMove() {
        return this.run?.mode === "Move";
    }

    get canStop() {
        return this.isActive && this.run.status !== "Stopping";
    }

    get showProgressBar() {
        return this.run?.status === "Moving";
    }

    get filesDone() {
        return this.run.filesMoved + this.run.filesFailed + this.run.filesChanged;
    }

    get progress() {
        const total = this.run.filesEligible;
        return total > 0 ? Math.min(100, Math.round((this.filesDone / total) * 100)) : 0;
    }

    get summary() {
        const run = this.run;
        const moved = [run.objectLabel, run.filesMoved, formatBytes(run.bytesMoved)];
        switch (run.status) {
            case "Scanning":
                return formatLabel(SCANNING, [run.objectLabel, run.recordsScanned]);
            case "Moving":
                return formatLabel(MOVING, [run.objectLabel, this.filesDone, run.filesEligible]);
            case "Stopping":
                return STOPPING;
            case "Stopped":
                return formatLabel(STOPPED, moved);
            case "Failed":
                return formatLabel(FAILED, [run.objectLabel]);
            default:
        }
        if (run.filesEligible === 0) {
            return formatLabel(NOTHING, [run.objectLabel]);
        }
        return this.isMove
            ? formatLabel(COMPLETED, moved)
            : formatLabel(ESTIMATED, [run.objectLabel, run.filesEligible, formatBytes(run.bytesEligible)]);
    }

    /** Files that stay in Salesforce, one line per reason that occurs. */
    get leftFiles() {
        if (this.isActive) {
            return [];
        }
        const run = this.run;
        return [
            { key: "linked", label: LEFT_LINKED, count: run.leftLinked },
            { key: "versions", label: LEFT_VERSIONS, count: run.leftVersions },
            { key: "public", label: LEFT_PUBLIC, count: run.leftPublicLink },
            { key: "large", label: LEFT_LARGE, count: run.leftTooLarge },
            { key: "failed", label: LEFT_FAILED, count: run.filesFailed },
            { key: "changed", label: LEFT_CHANGED, count: run.filesChanged }
        ]
            .filter((line) => line.count > 0)
            .map((line) => ({ key: line.key, text: formatLabel(line.label, [line.count]) }));
    }

    get hasLeftFiles() {
        return this.leftFiles.length > 0;
    }

    /** Move belongs to a finished estimate of the object that is selected now. */
    get showMove() {
        const run = this.run;
        return (
            !!run &&
            !this.isMove &&
            run.status === "Completed" &&
            run.filesEligible > 0 &&
            run.objectApiName === this.selectedObject
        );
    }

    get jobsText() {
        const run = this.run;
        return formatLabel(JOBS, [run.filesEligible + Math.ceil(run.recordsScanned / RECORDS_PER_JOB)]);
    }

    get consequences() {
        return consequencesOf(this.overview);
    }

    get showStorageNote() {
        return this.isMove && !this.isActive && this.run.filesMoved > 0 && this.overview.deletesFiles;
    }

    // ---------- actions ----------

    handleObjectChange(event) {
        this.selectedObject = event.detail.value;
    }

    handleMaxChange(event) {
        const value = event.target.value;
        this.maxFiles = value === "" || value === null || value === undefined ? null : Number(value);
    }

    async handleEstimate() {
        await this.act(() => startBackfill({ objectApiName: this.selectedObject, moveFiles: false, maxFiles: null }));
    }

    async handleMove() {
        const input = this.template.querySelector(".max-files");
        if (this.isBusy || !input.reportValidity()) {
            return;
        }
        await this.act(async () => {
            // The settings may have changed since the estimate; confirm what will really happen.
            const latest = await getBackfill();
            if (!latest.movingOn) {
                throw new Error(MOVING_OFF);
            }
            const { objectApiName, objectLabel, filesEligible } = this.run;
            const count = this.maxFiles ? Math.min(this.maxFiles, filesEligible) : filesEligible;
            const confirmed = await LightningConfirm.open({
                message: [
                    formatLabel(CONFIRM, [count, objectLabel]),
                    ...consequencesOf(latest).map((line) => line.text)
                ].join(" "),
                label: MOVE,
                theme: "warning"
            });
            if (confirmed) {
                // Always send a limit: files added since the estimate were not part of what was confirmed.
                await startBackfill({ objectApiName, moveFiles: true, maxFiles: count });
                this.toast(STARTED, "success");
            }
        });
    }

    async handleStop() {
        await this.act(() => stopBackfill({ runId: this.run.id }));
    }

    async act(change) {
        if (this.isBusy) {
            return;
        }
        this.isBusy = true;
        try {
            await change();
        } catch (e) {
            this.toast(errorMessage(e), "error");
        }
        await this.load();
        this.isBusy = false;
    }

    // ---------- polling ----------

    schedulePoll() {
        this.stopPolling();
        if (this.isActive && !this.detached) {
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            this.pollTimer = setTimeout(() => this.load(), POLL_MS);
        }
    }

    stopPolling() {
        clearTimeout(this.pollTimer);
        this.pollTimer = undefined;
    }

    toast(message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title: TITLE, message, variant }));
    }
}

/** What a move does to files under these settings. */
function consequencesOf(overview) {
    const lines = [{ key: "delete", text: overview.deletesFiles ? DELETES : KEEPS }];
    if (overview.sharesLinks) {
        lines.push({ key: "share", text: SHARES });
    }
    return lines;
}
