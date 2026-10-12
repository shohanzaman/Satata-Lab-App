# Supabase and Vercel Setup

## 1. Apply the database migration

Use a NEW Supabase project for Satata Lab. Open **SQL Editor**, paste and run `supabase/migrations/2026-10-12_initial_lab_schema.sql`.

The migration creates the initial tables and RLS policies. Review it before running. Do not run it against an unrelated production project.

## 2. Configure the frontend

Open `assets/js/config.js` and replace:
- `https://YOUR-PROJECT-REF.supabase.co` with the new Supabase Project URL
- `YOUR_SUPABASE_PUBLISHABLE_OR_ANON_KEY` with the project's publishable key (or legacy anon key)

Never use a `service_role` key in frontend code or commit it to GitHub.

## 3. Create the owner account and promote it to admin

Open the deployed app and create the owner's account using **Create staff account**. If email confirmation is enabled, confirm the email and sign in.

In Supabase SQL Editor, identify the exact account:
```sql
select id, email from auth.users order by created_at desc;
```

Then promote only the intended owner account (replace the UUID):
```sql
update public.user_profiles
set role = 'admin', active = true, updated_at = now()
where id = 'OWNER_AUTH_USER_UUID';
```

Verify:
```sql
select id, display_name, role, active
from public.user_profiles
where id = 'OWNER_AUTH_USER_UUID';
```

Do not make every user an administrator.

## 4. Add the initial test catalog

After the owner account is an admin, insert initial catalog rows in SQL Editor, using that owner's auth UUID as `user_id`. Use your laboratory's actual approved prices; the examples below intentionally do not invent rates.

```sql
-- Replace OWNER_AUTH_USER_UUID and set the actual price before running.
insert into public.test_catalog
  (user_id, code, name, category, service_type, department, price, specimen)
values
  ('OWNER_AUTH_USER_UUID', 'HEM001', 'Complete Blood Count (CBC)', 'Haematology', 'lab_test', 'blood', 0, 'Whole blood'),
  ('OWNER_AUTH_USER_UUID', 'URI001', 'Urine R/E', 'Urine', 'lab_test', 'urine', 0, 'Urine'),
  ('OWNER_AUTH_USER_UUID', 'XRAY001', 'X-Ray', 'Invoice-only', 'invoice_only', 'xray_invoice', 0, null),
  ('OWNER_AUTH_USER_UUID', 'ECG001', 'ECG', 'Invoice-only', 'invoice_only', 'ecg_invoice', 0, null);
```

**Important:** Replace the sample `0` values with real rates before using the app for billing. Add your complete approved test list. X-Ray and ECG are invoice-only entries and do not create an X-Ray/ECG reporting or stock module.

## 5. Deploy to Vercel

1. In Vercel, choose **Add New → Project** and import `shohanzaman/Satata-Lab-App`.
2. Framework Preset: **Other** (static site); Build Command: leave blank; Output Directory: `.`.
3. Deploy from the `main` branch.
4. In Supabase **Authentication → URL Configuration**, set the Site URL to the Vercel production URL and add that URL (and any preview URLs you intend to use) to Redirect URLs.
5. Test sign-in, invoice saving, RLS, and the PWA on desktop and mobile before entering real patient data.

## Current implementation status

The first foundation commit includes the responsive English UI, Supabase authentication shell, searchable test/service picker, invoice calculation UI, directory forms, initial schema, and transactional `create_lab_invoice` RPC. Result entry, report generation, full accounting, test-catalog editing UI, and production validation still need implementation. Do not treat this foundation as a completed or clinically validated LIS.