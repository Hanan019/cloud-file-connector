#!/usr/bin/env node
/**
 * npm run deploy: deploys force-app to your default org, but keeps what the app changes in the org at runtime.
 * The global settings record and the credential slots of connected accounts are also files in force-app, with
 * their factory values. A plain deploy would turn "Move files automatically" off and disconnect accounts.
 *
 * So each of them is deployed only when the org doesn't have it yet (e.g. a new org).
 *
 *   npm run deploy                            your default org
 *   npm run deploy -- --target-org <alias>    other options are passed on to "sf project deploy start"
 *   npm run deploy -- --reset-settings        also resets settings and credential slots to factory values
 *
 * Not used for the packaging org: "npm run deploy:packaging" always deploys everything.
 */
const { exec, spawnSync } = require("child_process");
const fs = require("fs");
const path = require("path");

const ROOT = path.join(__dirname, "..");
const CORE = "force-app/main/core";
const RESET_FLAG = "--reset-settings";

/** Folders with files the org may have changed; nameOf turns a file name into the DeveloperName in the org. */
const KEPT = [
    {
        folder: `${CORE}/customMetadata`,
        query: "sf data query --file scripts/soql/org-settings.soql",
        nameOf: (file) => file.replace("Cloud_Connector_Setting.", "").replace(".md-meta.xml", "")
    },
    {
        folder: `${CORE}/namedCredentials`,
        query: "sf data query --use-tooling-api --file scripts/soql/org-named-credentials.soql",
        nameOf: (file) => file.replace(".namedCredential-meta.xml", "")
    },
    {
        folder: `${CORE}/externalCredentials`,
        query: "sf data query --use-tooling-api --file scripts/soql/org-external-credentials.soql",
        nameOf: (file) => file.replace(".externalCredential-meta.xml", "")
    }
];

const list = (folder) => fs.readdirSync(path.join(ROOT, folder)).filter((name) => !name.startsWith("."));
const quote = (arg) => (/^[\w@.:/\\=,-]+$/.test(arg) ? arg : `"${arg.replace(/"/g, '\\"')}"`);

/** The --target-org / -o part of the options, so the checks look at the same org as the deploy. */
function targetOrg(args) {
    const index = args.findIndex((arg) => /^(--target-org|-o)(=|$)/.test(arg));
    if (index < 0) {
        return "";
    }
    return args[index].includes("=") ? quote(args[index]) : `${args[index]} ${quote(args[index + 1] || "")}`;
}

/** DeveloperNames in the org. Empty when the org doesn't know the type yet; any other error stops the deploy. */
function namesInOrg(query, org) {
    return new Promise((resolve, reject) => {
        exec(`${query} ${org} --json`, { cwd: ROOT, maxBuffer: 16 * 1024 * 1024 }, (error, stdout) => {
            let answer;
            try {
                answer = JSON.parse(stdout);
            } catch {
                reject(new Error(error ? error.message : "Unexpected answer from the Salesforce CLI."));
                return;
            }
            if (answer.result?.records) {
                resolve(new Set(answer.result.records.map((record) => record.DeveloperName)));
            } else if (answer.name === "INVALID_TYPE") {
                resolve(new Set());
            } else {
                reject(new Error(answer.message || "Query failed."));
            }
        });
    });
}

/** Everything in force-app except the kept folders. New folders are picked up without changing this script. */
function alwaysDeployed() {
    const kept = KEPT.map((item) => item.folder);
    const children = (folder) => list(folder).map((name) => `${folder}/${name}`);
    return [
        ...children("force-app").filter((folder) => folder !== "force-app/main"),
        ...children("force-app/main").filter((folder) => folder !== CORE),
        ...children(CORE).filter((folder) => !kept.includes(folder))
    ];
}

async function main() {
    const args = process.argv.slice(2);
    const passedOn = args.filter((arg) => arg !== RESET_FLAG);
    let sources = ["force-app"];

    if (!args.includes(RESET_FLAG)) {
        const org = targetOrg(passedOn);
        const existing = await Promise.all(KEPT.map((item) => namesInOrg(item.query, org)));
        const missing = [];
        const keptNames = [];
        KEPT.forEach((item, index) => {
            for (const file of list(item.folder)) {
                const name = item.nameOf(file);
                if (existing[index].has(name)) {
                    keptNames.push(name);
                } else {
                    missing.push(`${item.folder}/${file}`);
                }
            }
        });
        sources = [...alwaysDeployed(), ...missing];
        console.log(`Kept as they are in the org: ${keptNames.join(", ") || "nothing (first deploy)"}`);
    }

    const command = ["sf project deploy start", ...sources.map((source) => `--source-dir ${source}`)];
    const result = spawnSync([...command, ...passedOn.map(quote)].join(" "), {
        cwd: ROOT,
        shell: true,
        stdio: "inherit"
    });
    process.exit(result.status ?? 1);
}

main().catch((error) => {
    console.error(`Nothing was deployed: could not check the org's settings. ${error.message}`);
    process.exit(1);
});
