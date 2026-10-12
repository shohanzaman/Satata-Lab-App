# Satata Lab App

An English-only laboratory management PWA for Blood and Urine tests, with X-Ray and ECG available as invoice-only services.

## Stack
- Static PWA frontend (HTML, CSS, JavaScript)
- Supabase Auth and PostgreSQL with Row Level Security
- Vercel deployment from the `main` branch

## Frontend structure
- `index.html` — semantic page shell and script/style links only
- `assets/css/style.css` — responsive layout, components, and light/dark themes
- `assets/js/config.js` — Supabase URL and browser publishable key
- `assets/js/core.js` — shared state, utilities, Supabase client, and common guards
- `assets/js/auth.js` — sign-in, staff account creation, and sign-out
- `assets/js/navigation.js` — sidebar navigation and theme switching
- `assets/js/dashboard.js` — dashboard statistics
- `assets/js/test-catalog.js` — catalog loading, searching, filtering, and display
- `assets/js/invoice.js` — patient/invoice submission, item selection, totals, and payment
- `assets/js/patients.js` — invoice/patient listing and search
- `assets/js/results.js` — basic Blood and Urine result entry
- `assets/js/reports.js` — test-wise report templates, multiple patient reports, template-driven result entry, and A4 print preview
- `assets/js/doctors.js` — doctor directory display and form
- `assets/js/referrers.js` — local-referrer directory display and form
- `assets/js/app.js` — application startup and shared module wiring
- `manifest.json` and `sw.js` — installable PWA metadata and shell caching

## Current scope
- Single form for patient registration, multiple tests/services, invoice totals, and payment
- Blood and Urine test catalog
- X-Ray and ECG invoice-only services; no imaging reports or imaging stock module
- Separate Doctors and Local Referrers directories
- Result entry and printable Blood/Urine reports are available; the reagent inventory and analyzer-name field are added by the reagent migration. Refunds and full accounts remain future work

## Setup
1. Run `supabase/migrations/2026-10-12_initial_lab_schema.sql` in the Supabase SQL Editor for the new project.
2. After the initial schema exists, run `supabase/migrations/2026-10-12_report_templates.sql` to add report templates and preload CBC parameters.
3. Create the owner account, then promote it to `admin` as described in `supabase/SETUP.md`.
4. Add the initial test catalog with actual rates.
5. Deploy this repository to Vercel as a static site.

Never commit a Supabase `service_role` key. Use only the browser publishable/anon key with Row Level Security enabled. Test with non-production data before entering real patient information.


## Invoice and referrer workflow
- Patients & Invoices supports patient-name, patient-ID, mobile and invoice-number search, date range filters, invoice reprint, and WhatsApp invoice sharing to the linked local referrer.
- Patient mobile and local referrer are required for new invoices; referring doctor is optional.
- Payment responsibility can be assigned to the patient or local referrer. Run `supabase/migrations/2026-10-12_invoice_referrer_workflow.sql` after the initial schema to enable payer responsibility.
- Local Referrers includes a date-filtered statement and WhatsApp outstanding-balance reminder. WhatsApp opens a prefilled message for the counter to review and send; it does not send silently or require a WhatsApp API integration.


- To persist an optional selected doctor's name as a snapshot on the patient record, run `supabase/migrations/2026-10-12_doctor_name_snapshot.sql`. It adds `patients.doctor_name`, backfills existing records where possible, and updates the invoice RPC to validate and save the selected doctor name.


## Integrated Pathology System Roadmap

The dependency-first design, shared data model, workflow rules, delivery phases, and release gates are documented in [docs/PATHOLOGY_SYSTEM_BLUEPRINT.md](docs/PATHOLOGY_SYSTEM_BLUEPRINT.md). The existing application is still an evolving foundation, not a fully production-validated LIS or accounting system. Reagent inventory and test-wise deduction are now implemented as a first phase; refunds, complete shared-centre staff scoping, signed report release, cashbook, and monthly/yearly analytics remain to be implemented and tested with their database policies and UI together.

Before adding a migration to the target Supabase project, run the read-only [schema preflight](supabase/diagnostics/schema_preflight.sql). This identifies missing active-feature tables/columns without changing data. Compare the results against the exact migrations already run in that project; do not blindly rerun migrations or drop existing records.


## Test groups and subgroups migration

After confirming the target database already has the initial schema, run `supabase/migrations/2026-10-13_test_group_subgroup_catalog.sql`. This is additive: it creates test group/subgroup tables, adds optional taxonomy and workflow flags to the catalog, expands supported diagnostic departments, and links existing tests to groups based on their current category. It does not delete catalog rows or invoice history. Review the migration and take a database backup before running it. Verify the group tables and department/service constraints afterward. The Test Catalog now includes group/subgroup creation and optional group/subgroup assignment when the migration is installed. The UI detects a missing migration and keeps the existing catalog available. This phase does not implement reagent inventory, refunds, or full accounts.


## Reagent inventory and biochemical analyzer field

After reviewing and backing up the target database, run `supabase/migrations/2026-10-13_reagent_inventory_machine_name.sql` once. It adds reagent master data, batches/expiry, test-wise recipes, a stock movement ledger, `lab_results.machine_name`, expanded billable diagnostic departments, and automatic FEFO reagent consumption when a new lab result is first saved. Reagent units are explicit: Hormone kits and Haematology use pieces; Biochemistry uses microliters; Serology supports drops or pieces. A recipe must use a reagent from the matching department (or the general-purpose Other department). Insufficient non-expired stock prevents the new result and stock deduction from committing.

The Reagent Inventory screen lets an Admin add reagents, receive batches, set test-wise usage quantities, review current stock and movement history. The Result Entry form requires an analyzer/machine name for Biochemistry results. This is an additive migration; do not rerun it after a successful application. Test the workflow with non-production data first.
