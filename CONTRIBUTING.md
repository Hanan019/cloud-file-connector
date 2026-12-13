# Contributing

## Setup

Follow [docs/DEPLOY.md](docs/DEPLOY.md) section B: clone, `npm ci`, log in to **your own** Developer Edition
org as the default org, `npm run deploy`. Then read [CLAUDE.md](CLAUDE.md) (coding rules, also used by
Claude Code) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Workflow

`main` is protected: nobody pushes to it directly, every change goes through a pull request.

1. Start from the latest `main`:
   ```bash
   git checkout main && git pull
   git checkout -b feature/<short-name>      # or fix/<short-name>, docs/<short-name>
   ```
2. Make the change in small commits using [Conventional Commits](https://www.conventionalcommits.org):
   `feat:`, `fix:`, `test:`, `docs:`, `chore:`, `refactor:`.
3. Deploy to your org and test it there: `npm run deploy`, `npm run test:apex`, `npm run test:unit`.
4. Push the branch and open a pull request into `main`. Fill in the template.
5. CI must be green:
   - **lint-and-unit**: Prettier, ESLint, LWC Jest tests.
   - **apex-validate**: validates the deploy in the packaging org (nothing is saved) and runs all Apex tests
     with the package namespace.
6. One approving review from the other developer, then **merge** and delete the branch.
7. Pull `main` before starting the next branch. If `main` moved while your PR was open, merge `main` into
   your branch and fix conflicts locally.

Keep pull requests small (one feature or fix). Larger work: split it, or open a draft PR early.

## Rules that block a merge

- Anything in [CLAUDE.md → Package-ready rules](CLAUDE.md#package-ready-rules-non-negotiable): no hard-coded
  IDs/URLs/namespaces, no new `global`, user-mode queries, ≥ 90% Apex coverage per class, UI text in Custom
  Labels, nothing Google-specific outside `providers/google-drive`.
- **Secrets never in the repository.** The pre-commit hook (`scripts/check-secrets.js`) blocks tokens, auth
  URLs and keys; don't bypass it with `--no-verify`. If a secret was ever pushed, tell the owner at once: it
  must be revoked, deleting the commit is not enough.
- Design decisions that are hard to undo (new object or field, `global`, new permission, new provider) get a
  short ADR in `docs/adr/` in the same pull request.
- After the first **released** package version, fields, objects, `global` signatures and permission names can't
  be deleted or renamed. Ask before removing or renaming any of them.

## Packaging (owner)

The owner deploys `main` to the packaging org and uploads package versions:
[docs/PACKAGING_1GP.md](docs/PACKAGING_1GP.md). Contributors don't need access to the packaging org.

**apex-validate waits for the owner.** Its login to the packaging org is a secret of the `packaging-org`
environment, so each run waits until the owner approves it (Actions → the run → Review deployments). Before
approving, the owner checks that the pull request doesn't change `.github/workflows/`; a change there is
reviewed and merged on its own first.
