# ADR-0002: One 2GP managed package, built package-ready from day one

Date: 2026-11-05 · Status: Accepted (this repository builds 1GP instead: ADR-0015)

## Context

The connector will be sold/installed as a managed package. Retro-fitting package rules later is costly.

## Decision

- One package directory, `force-app`, = package `CloudFileConnector`.
- Per-org config (auth) lives in `unpackaged/` and is never packaged.
- No namespace yet. Code must not depend on a namespace string, so adding one later is a config change.
- Rules in `CLAUDE.md` (no `global`, no hard-coded IDs/URLs, user-mode queries, ≥ 90% tests).

## Consequences

- Development in MySDO works without a namespace.
- Before the first beta version we need a Dev Hub + namespace org (ROADMAP slice 8).
- If SharePoint grows large, it can be split into an extension package that depends on the core.
