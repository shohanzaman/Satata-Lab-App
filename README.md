# Satata Lab App

A new English-only laboratory management PWA for Blood and Urine testing, with X-Ray and ECG available as invoice-only services.

## Stack
- Static PWA frontend (HTML, CSS, JavaScript)
- Supabase Auth and PostgreSQL with Row Level Security
- Vercel deployment from the `main` branch

## Current scope
- One-screen patient registration + searchable test/service selection + invoice
- Blood and Urine test catalog and future result/report workflow
- Doctors and Local Referrers
- X-Ray and ECG invoice-only services (no report or stock workflow)

## Setup
1. Create/configure a Supabase project.
2. Run the SQL migration in `supabase/migrations/` in the Supabase SQL Editor.
3. Configure the Supabase URL and publishable/anon key in `assets/js/config.js`.
4. Deploy this repository to Vercel as a static site.

Never commit a Supabase `service_role` key. This project is a foundation and should be tested with a non-production Supabase project before real patient data is entered.
