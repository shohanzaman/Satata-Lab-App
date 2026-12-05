# Satata Lab App — Offline & Ownership Audit

Audit date: 2026-12-05
Repository: shohanzaman/Satata-Lab-App
Baseline: main
Working branch: offline-foundation

## Executive finding

The current application is a static HTML/CSS/JavaScript PWA backed directly by Supabase Auth and PostgreSQL. It is installable and has an application-shell cache, but it is **not an operational offline laboratory application** and it does not yet support multi-computer LAN operation.

No production branch, deployment, or database was changed during this audit.

## Verified implementation facts

1. README documents a static PWA frontend, Supabase Auth/PostgreSQL with RLS, and Vercel deployment from `main`.
2. `index.html` loads the frontend as a static page and references `manifest.json`, `assets/css/style.css`, and the current app shell.
3. `sw.js` precaches the shell and uses a network-first fetch strategy with cache fallback. This supports loading cached application assets; it does not provide offline data persistence or transactional write replay.
4. `assets/js/config.js` configures the browser Supabase client using the project URL and a publishable browser key. No service-role key was observed in this file.
5. `assets/js/core.js` creates the Supabase browser client, and `requireClient()` rejects operations when there is no authenticated session or when `navigator.onLine` is false. The shared query helper reads directly from Supabase.
6. `assets/js/auth.js` requires internet for sign-in and staff account creation.
7. `assets/js/app.js` loads catalog and patient data through the current Supabase-backed modules.
8. Some settings (for example invoice presentation settings in `assets/js/invoice.js`) are stored in browser localStorage. This is not a shared multi-PC database.
9. The README explicitly describes the current application as an evolving foundation, not a fully production-validated LIS/accounting system; it lists material features that remain future work.
10. Existing SQL migrations contain transactional invoice creation and RLS policies. Those rules must be preserved or deliberately reimplemented in the Local API; simply changing the database URL is unsafe.

## Consequences

- PWA shell cache alone cannot make patient registration, billing, results, accounts, or reports fully offline.
- The current direct-to-Supabase data access must be isolated behind a repository/data-service boundary before introducing a local backend.
- Multi-PC offline mode requires a persistent LAN server and a central local database. Browser localStorage/IndexedDB alone is not a suitable shared source of truth.
- Supabase Auth cannot be assumed to work when the internet is down. Local authentication and role enforcement need an explicit migration design.
- Existing data and RLS policies must be backed up and mapped before schema changes.
- Cloud sync must be idempotent, auditable, retryable, and conflict-aware. Financial records should be append-only/reversal-based rather than last-write-wins.

## Recommended implementation sequence

### Gate 0 — Recovery and source preservation
- Keep `main` unchanged.
- Work only on `offline-foundation` until tests pass.
- Capture a full source archive and commit SHA.
- Obtain a verified database schema/data backup and a separate Storage export before any migration.

### Gate 1 — Inventory and data contract
- Inventory every frontend module, SQL migration, table, RPC, trigger, policy, storage bucket, and Auth dependency.
- Produce a table/field mapping and document all current business workflows.
- Identify current Preview vs Production configuration without exposing secrets.

### Gate 2 — Local platform foundation
- Add a Windows Local Server runtime and LAN HTTP/API service.
- Use PostgreSQL as the shared local database.
- Implement local authentication, roles, sessions, and audit events.
- Preserve the existing UI while moving database calls behind a provider-neutral data layer.

### Gate 3 — Offline transactions
- Make patient, invoice, payment, result, report, and other supported workflows save to the local database.
- Add an outbox/change journal with stable event IDs, idempotency keys, retries, and acknowledgements.
- Add conflict review for mutable clinical/master data; do not silently overwrite financial history.

### Gate 4 — Cloud synchronization
- Build authenticated branch registration and sync endpoints.
- Add branch identity, per-record ownership, schema versioning, and sync checkpoints.
- Reconcile existing Supabase records without duplicating patients, invoices, payments, or stock movements.
- Keep each customer's/dedicated installation's data isolated.

### Gate 5 — Backup, restore, and installer
- Create scheduled local PostgreSQL backups and verified restore tooling.
- Export Storage objects and provide a manifest/checksum.
- Package the Local Server installer, configuration templates, and operator documentation.

### Gate 6 — Release validation
- Test concurrent LAN users, internet loss/recovery, duplicate event delivery, interrupted sync, server restart, backup restore, role enforcement, and data integrity.
- Do not call the release production-ready until all critical workflows pass.

## Current release blockers

- No local API/server runtime is currently present in the audited entry points.
- No shared local PostgreSQL persistence layer is currently present in the audited entry points.
- No durable outbox/sync engine is currently present in the audited entry points.
- Offline sign-in and local authorization are not implemented in the audited authentication module.
- No verified full database + Storage + Auth backup has yet been captured in this work session.

## Safety rules

- Never run destructive migrations against Production as part of development.
- Never put Supabase service-role credentials in browser code or source control.
- Do not delete or rewrite existing patient, invoice, payment, result, or stock history.
- Keep secrets in environment-specific files excluded from Git.
- Every migration must be additive where practical, reversible where possible, and tested on a restored non-production database first.
