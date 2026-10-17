-- Cloud-backed, administrator-only invoice settings.
-- Additive migration: does not modify or delete patients, invoices, payments, or existing settings.
begin;

create table if not exists public.invoice_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  center_name text not null default 'maa nursing home and diagnostic center'
    check (length(trim(center_name)) between 1 and 180),
  center_address text not null default 'sadar hospital road Chuadanga'
    check (length(trim(center_address)) between 1 and 250),
  center_mobile text not null default '01711-482011, 01740-959497'
    check (length(trim(center_mobile)) between 1 and 100),
  default_delivery_minutes integer not null default 120
    check (default_delivery_minutes between 0 and 10080),
  default_delivery_date date,
  default_delivery_time time,
  paper_size text not null default 'a5'
    check (paper_size in ('a5','a4','receipt')),
  custom_footer text not null default ''
    check (length(custom_footer) <= 500),
  show_header boolean not null default true,
  show_patient_id boolean not null default true,
  show_dob boolean not null default true,
  show_age_gender boolean not null default true,
  show_patient_mobile boolean not null default true,
  show_doctor boolean not null default true,
  show_referrer boolean not null default false,
  show_discount boolean not null default true,
  show_paid boolean not null default true,
  show_due boolean not null default true,
  show_payment_responsible boolean not null default true,
  show_delivery boolean not null default true,
  show_qr boolean not null default true,
  show_signature boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.invoice_settings enable row level security;

drop policy if exists invoice_settings_admin_select on public.invoice_settings;
create policy invoice_settings_admin_select
  on public.invoice_settings
  for select to authenticated
  using (user_id = auth.uid() and public.lab_is_admin());

drop policy if exists invoice_settings_admin_insert on public.invoice_settings;
create policy invoice_settings_admin_insert
  on public.invoice_settings
  for insert to authenticated
  with check (user_id = auth.uid() and public.lab_is_admin());

drop policy if exists invoice_settings_admin_update on public.invoice_settings;
create policy invoice_settings_admin_update
  on public.invoice_settings
  for update to authenticated
  using (user_id = auth.uid() and public.lab_is_admin())
  with check (user_id = auth.uid() and public.lab_is_admin());

drop policy if exists invoice_settings_admin_delete on public.invoice_settings;
create policy invoice_settings_admin_delete
  on public.invoice_settings
  for delete to authenticated
  using (user_id = auth.uid() and public.lab_is_admin());

grant select, insert, update, delete on public.invoice_settings to authenticated;

commit;
