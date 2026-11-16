#!/usr/bin/env node
/**
 * Blocks a commit when the staged changes contain a secret: Salesforce auth URLs or session ids, Google
 * OAuth client secrets and tokens, private keys, GitHub/AWS/Slack tokens. Run by the pre-commit hook.
 * Secrets belong in Setup (Auth Provider, External Credential) or GitHub Actions secrets, never in Git.
 */
const { execSync } = require("child_process");

const PATTERNS = [
    ["Salesforce auth URL", /force:\/\/[A-Za-z0-9]/],
    ["Salesforce session id", /00D[A-Za-z0-9]{12,15}![A-Za-z0-9._]{20,}/],
    ["Google OAuth client secret", /GOCSPX-[A-Za-z0-9_-]{10,}/],
    ["Google access token", /ya29\.[A-Za-z0-9_-]{20,}/],
    ["Google refresh token", /1\/\/0[A-Za-z0-9_-]{20,}/],
    ["consumer/client secret", /(consumerSecret|client_secret|clientSecret)["'>\s:=]+[A-Za-z0-9._~-]{8,}/],
    ["private key", /-----BEGIN [A-Z ]*PRIVATE KEY/],
    ["GitHub token", /(ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{20,})/],
    ["AWS key", /AKIA[0-9A-Z]{16}/],
    ["Slack token", /xox[bp]-[A-Za-z0-9-]{10,}/]
];

const diff = execSync("git diff --cached --unified=0 --no-color", { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 });
let file = "";
const hits = [];
for (const line of diff.split("\n")) {
    if (line.startsWith("+++ ")) {
        file = line.replace(/^\+\+\+ b\//, "");
    } else if (line.startsWith("+") && file !== "scripts/check-secrets.js") {
        for (const [name, pattern] of PATTERNS) {
            if (pattern.test(line)) {
                hits.push(`${file}: ${name}`);
            }
        }
    }
}

if (hits.length) {
    console.error("Commit blocked: possible secrets in staged changes:\n  " + [...new Set(hits)].join("\n  "));
    console.error("Remove them (keep secrets in Setup or GitHub Actions secrets) and commit again.");
    process.exit(1);
}
