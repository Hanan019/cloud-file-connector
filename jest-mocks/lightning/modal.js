import { LightningElement } from "lwc";

/**
 * Jest stand-in for lightning/modal (sfdx-lwc-jest ships no stub for it).
 * close(result) fires a "close" event with { result } so tests can read what the dialog returned.
 */
export default class LightningModal extends LightningElement {
    close(result) {
        this.dispatchEvent(new CustomEvent("close", { detail: { result } }));
    }

    static open() {
        return Promise.resolve();
    }
}
