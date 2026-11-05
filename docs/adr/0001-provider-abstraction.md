# ADR-0001: Storage provider behind an interface

Date: 2026-11-05 · Status: Accepted

## Context

Google Drive now, SharePoint later, maybe others. The transfer logic (folders, verify, delete, records)
is the same for every provider.

## Decision

Core code depends only on `IStorageProvider`. Each provider is an adapter in
`force-app/main/providers/<name>/`. `StorageProviderFactory` picks the adapter from
`Cloud_Connector_Setting__mdt.Provider__c`. The interface is `public`, not `global`.

## Consequences

- Adding a provider never touches core classes.
- The interface must stay generic: no Drive-only concepts (e.g. "parents" arrays) in its signatures.
- Changing the interface later means updating every adapter — keep it small.
