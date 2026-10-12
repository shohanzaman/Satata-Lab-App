# Satata Lab — Pathology Management System Blueprint

## Objective

Evolve the current application into a modular Laboratory Information System (LIS) with connected patient workflow, test catalog, report generation, inventory, billing, refunds, expenses, and analytics. This plan is dependency-first: modules share the same records and transaction rules instead of maintaining duplicate lists or totals.

## Current baseline (reviewed from main)

The current baseline is a static HTML/CSS/JavaScript PWA backed by Supabase Auth and PostgreSQL. It has the beginnings of patient registration, invoice creation, catalog, doctor/referrer directories, basic result entry, and template-based report entry. The schema uses user-scoped rows and staff roles, but it does not yet provide a complete shared-centre membership model, group/subgroup taxonomy, reagent ledger, refunds, or full cashbook/accounting. The report-template module presently loads Blood and Urine tests only. These are gaps to close, not production-ready capabilities to assume.

## Non-negotiable design rules

1. **One source of truth:** the billed invoice item links the purchased service, test definition, report/template, reagent recipe, refund and test-wise statistics.
2. **Stable IDs, snapshots for history:** use foreign keys for relationships; preserve billed name/code/rate and patient/doctor/referrer/report signer snapshots needed to reproduce old invoices and reports after a catalog change.
3. **No silent stock or financial edits:** stock changes are immutable ledger movements; payments and refunds are separate entries; corrections use reversal/adjustment entries with a reason and actor.
4. **Transactional writes:** a multi-item invoice is all-or-nothing. A refund approval/payment must be validated in the database, not only in JavaScript.
5. **Role-based permissions:** owner/admin, reception, technician, verifier, and accounts have different permissions. Staff must share authorised centre records without sharing passwords.
6. **Tenant isolation first:** introduce a centre/member model and explicit active-centre scoping before adding new operational tables. Current user_id-only assumptions are insufficient for a professional multi-staff workspace.
7. **Additive migrations:** preserve existing data. Inspect current schema before migration; do not repeat migrations already applied, and do not use DROP/TRUNCATE to reset the app.
8. **No invented clinical reference ranges:** the laboratory must approve values, units, reference ranges and report wording before clinical use.
9. **Every phase includes tests:** migration preflight, role/RLS checks, mobile workflow, duplicate-click protection, printer preview and post-deploy smoke test.

## Planned module map and dependencies

| Phase | Module | Depends on | Completion gate |
|---|---|---|---|
| 0 | Stabilisation and schema inventory | Existing main branch and actual Supabase schema | Required tables/columns verified; migrations classified as applied/not applied; baseline smoke tests documented |
| 1 | Centre, staff, roles, audit, settings | Auth and existing user profiles | Members share only their centre's records; each role's reads/writes are tested; audit actor is recorded |
| 2 | Test groups/subgroups and catalog | Phase 1 | Supports Haematology, Biochemistry, Serology, Hormone, Immunology, Urine, Ultrasound, Microbiology and custom groups; subgroup filters; rates and active status; no duplicate code per centre |
| 3 | Patient, order, invoice-item, sample/worklist workflow | Phases 1–2 | Searchable test picker; invoice-item snapshots; patient/invoice history; sample collection/received/in-process/completed/rejected status; optional barcode/accession label |
| 4 | Report templates, results, verification, release and printing | Phases 1–3 | Each test selects its own template; multiple reports per patient invoice; draft → entered → verified → released; revision-aware released report; signer name, designation, registration number and private signature asset; A4 print/reprint |
| 5 | Reagent and consumable inventory | Phases 1–3; test/reagent mapping | Reagent master, supplier, lot/batch, expiry, purchase/receiving, opening stock, stock ledger, low-stock/expiry alerts, per-test consumption recipe, adjustment reason and transaction-safe consumption |
| 6 | Payments, due ledger, refunds and cash closing | Phases 1–3 | Multiple receipts per invoice; due balance derives from posted receipts/adjustments; refund request → approval → payment/rejection; refund limit enforcement; cashier shift/day closing and reconciliation |
| 7 | Expenses and financial reports | Phase 6 | Expense categories and notes; daily/monthly/yearly collections, dues, refunds, expenses and net cash reports; financial totals reconcile with the transaction ledger |
| 8 | Management analytics and operations | Phases 2–7 | Daily/monthly/yearly test counts by test/group/subgroup/modality; revenue by test; stock valuation/expiry; consumable usage; exception reports |
| 9 | Hardening and production readiness | All | Least-privilege RLS, audit coverage, backup/restore drill, migration replay safety, accessibility/mobile checks, regression checklist and recovery procedure |

## Shared data model

### Identity and tenancy
- lab_centres: diagnostic centre/workspace with owner and settings.
- lab_centre_members: centre membership, role and active state. A person is a member only where explicitly authorised.
- Centre-scoped operational records include centre_id, actor IDs, and created/updated timestamps. Existing user_id columns may remain as creator/owner metadata during migration; they must not be the only future authorisation boundary.

### Test catalogue and workflow
- test_groups → test_subgroups → test_catalog.
- The catalog defines code, display name, group/subgroup, modality/department, service mode (lab test, imaging report, or invoice-only), specimen, price, active state, report-enabled state and inventory-tracking state.
- invoice_items stores a billed snapshot and links to an accession/work item. Blood/Urine and Ultrasound may have templates; X-Ray/ECG can remain invoice-only unless reporting is enabled separately.
- Report templates/fields are versionable; report values and released revisions reference the billed item. The report stores who entered, verified and released it, with timestamps and signer snapshot.

### Inventory
- reagents and consumables are master records with stock unit and reorder threshold.
- reagent_suppliers, reagent_lots, reagent_purchases and purchase items capture supplier, batch/lot, expiry, quantity and cost.
- test_reagent_requirements links a test to required reagent quantities with units. A test may require multiple reagents; a reagent may be used by many tests.
- reagent_stock_movements is the stock ledger (opening, receipt, consumption, adjustment, wastage, expiry and return). Current stock is derived from the ledger. Every movement has lot, quantity delta, reason, actor and source reference. Do not deduct at invoice creation: the operational workflow must specify when a test is actually processed and prevent duplicate consumption.

### Finance
- invoice_payments represents each receipt; invoices.paid must not be the only historical payment record.
- invoice_refunds records requested, approved, paid, rejected or cancelled refunds; approval and payout are distinct actions. Refunds are never implemented by deleting an invoice or silently overwriting original payments.
- Expenses remain independent entries but are included in cash/expense reporting. Daily cash closing reconciles opening cash + receipts − refunds − expenses ± documented adjustments.
- Test-wise revenue uses invoice-item snapshots/discount allocation and posted payment/refund logic. Test counts use billed item quantities and documented cancellation/credit-note treatment.

## Workflow invariants

1. Register patient → choose catalog tests/services → create invoice and billed items atomically.
2. For laboratory tests: invoice item → sample/worklist → result template → technician entry → verifier review → report release/signature → print/reprint.
3. For reagent-tracked tests: only a confirmed processing event consumes stock. Re-entry, reprint and report correction must never deduct the same reagents twice.
4. Refund: locate invoice → enter reason and amount (and affected items if applicable) → authorise → record actual payout → reconcile cash ledger. A refund request alone does not count as money paid out.
5. Financial and test reports are generated from shared transactions and item snapshots, not independent frontend counters.

## Implementation and migration protocol

- GitHub main remains the source of truth.
- Before each schema change, fetch the latest main files, inspect related migrations/functions/RLS dependencies, and confirm actual table/column existence with a read-only preflight in the target Supabase project.
- Every new migration has a single purpose, safe idempotency where practical, explicit prerequisites and a data-preservation strategy.
- Deploy database and frontend in a compatible order; if a feature requires a new column, its UI must show a useful migration-required message until the schema is ready.
- Test with admin, reception, technician, verifier and accounts roles; verify one centre cannot query another centre's data.
- Each milestone documents changes, exact migrations to run (and skip), manual setup, and test results.

## Current scope warning

The existing app is not yet a completed production LIS/accounting system. Reagent consumption, refund processing, full multi-staff centre scoping, report sign-off, full cashbook and annual analytics must not be represented as operational until database, UI, permissions and end-to-end tests are completed together.
