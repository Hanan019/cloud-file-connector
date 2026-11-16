# ADR-0015: First-generation (1GP) managed package in a copy of the repository

Date: 2026-11-16 · Status: Accepted · Changes ADR-0002 for this repository only

## Context

ADR-0002 planned a 2GP managed package. The owner chose to build a 1GP managed package first, in a copy of
the repository, so the 2GP repository stays unchanged.

## Decision

- This repository (`cloud-file-connector-1gp`) builds the 1GP package `CloudFileConnector`.
- A dedicated Developer Edition **packaging org** owns the namespace and the package. Git is still the
  source: changes are deployed with `manifest/package.xml` (which names the package), never edited in the
  packaging org directly.
- Same code rules as before (CLAUDE.md). Code never contains the namespace; runtime names use
  `PackageNamespace.prefix()`.
- Steps and open questions: `docs/PACKAGING_1GP.md`. Security notes: `docs/SECURITY_REVIEW.md`.

## Consequences

- The packaging org can't be replaced and must stay active; losing it means losing the ability to upgrade.
- Moving to 2GP later needs Salesforce's 1GP → 2GP package migration (same namespace).
- Released versions lock component names and `global` signatures, so release only tested betas.
