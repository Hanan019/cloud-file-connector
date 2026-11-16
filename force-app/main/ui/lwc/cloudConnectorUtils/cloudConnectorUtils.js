/**
 * Shared helpers for the Cloud Connector components (no UI).
 */
import UNLIMITED from "@salesforce/label/c.CFC_Unlimited";

/** Setup list of the org's Auth Providers (same relative path in every org). */
export const AUTH_PROVIDERS_URL = "/lightning/setup/AuthProviders/home";

/** "9043238934" bytes → "8.4 GB". null/undefined → "unlimited". */
export function formatBytes(bytes) {
    if (bytes === null || bytes === undefined) {
        return UNLIMITED;
    }
    const units = ["B", "KB", "MB", "GB", "TB"];
    let value = Number(bytes);
    let unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
        value /= 1024;
        unit += 1;
    }
    return `${unit === 0 ? value : value.toFixed(1)} ${units[unit]}`;
}

/** Fills {0}, {1} … in a Custom Label. */
export function formatLabel(template, values) {
    return (template || "").replace(/\{(\d+)\}/g, (match, index) => values[Number(index)] ?? match);
}

/** Readable message from an Apex/AuraHandledException or JS error. */
export function errorMessage(error) {
    return error?.body?.message || error?.message || String(error);
}
