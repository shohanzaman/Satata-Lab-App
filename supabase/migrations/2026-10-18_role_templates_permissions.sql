-- Satata Lab App: database-backed role templates and granular permissions.
-- Additive migration: preserves existing user profiles and business data.
begin;

alter table public.user_profiles
  add column if not exists email text,
  add column if not exists custom_role text,
  add column if not exists permissions_override jsonb;

update public.user_profiles p
set email=u.email
from auth.users u
where u.id=p.id and (p.email is null or p.email='');

create or replace function public.sync_lab_profile_identity()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  insert into public.user_profiles(id,display_name,email,role)
  values(new.id,coalesce(new.raw_user_meta_data->>'full_name',split_part(new.email,'@',1)),new.email,'reception')
  on conflict(id) do update set email=excluded.email, updated_at=now();
  return new;
end $$;

drop trigger if exists on_auth_user_created_lab on auth.users;
create trigger on_auth_user_created_lab after insert on auth.users
for each row execute function public.sync_lab_profile_identity();
drop trigger if exists on_auth_user_updated_lab_profile on auth.users;
create trigger on_auth_user_updated_lab_profile after update of email,raw_user_meta_data on auth.users
for each row execute function public.sync_lab_profile_identity();

create table if not exists public.lab_role_templates (
  id uuid primary key default gen_random_uuid(),
  role_key text not null unique,
  label text not null,
  description text,
  permissions jsonb not null default '{}'::jsonb,
  is_system boolean not null default false,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_role_templates_key_check check (role_key ~ '^[a-z][a-z0-9_-]{1,39}$'),
  constraint lab_role_templates_permissions_object check (jsonb_typeof(permissions)='object')
);

insert into public.lab_role_templates(role_key,label,description,permissions,is_system) values
('admin','Administrator','Full application access and user administration','{"dashboard.view":true,"patients.view":true,"patients.create":true,"patients.edit":true,"patients.delete":true,"invoice.view":true,"invoice.create":true,"invoice.edit":true,"invoice.delete":true,"payment.receive":true,"discount.apply":true,"invoice.print":true,"catalog.view":true,"catalog.manage":true,"results.view":true,"results.create":true,"results.edit":true,"results.release":true,"reports.view":true,"reports.print":true,"ultrasound.view":true,"ultrasound.manage":true,"analytics.view":true,"accounts.view":true,"expenses.manage":true,"directory.manage":true,"reagents.view":true,"reagents.manage":true,"hr.view":true,"hr.manage":true,"settings.manage":true,"users.manage":true,"audit.view":true}'::jsonb,true),
('reception','Reception','Patient registration, invoices and permitted collections','{"dashboard.view":true,"patients.view":true,"patients.create":true,"invoice.view":true,"invoice.create":true,"payment.receive":true,"invoice.print":true,"reports.view":true,"reports.print":true,"directory.manage":false}'::jsonb,true),
('technician','Laboratory','Laboratory result entry and report preparation','{"dashboard.view":true,"patients.view":true,"invoice.view":true,"catalog.view":true,"results.view":true,"results.create":true,"results.edit":true,"reports.view":true,"reports.print":true,"reagents.view":true}'::jsonb,true),
('verifier','Report Verifier','Review and release laboratory reports','{"dashboard.view":true,"patients.view":true,"results.view":true,"results.edit":true,"results.release":true,"reports.view":true,"reports.print":true}'::jsonb,true),
('accounts','Accounts','Collections, expenses and financial reports','{"dashboard.view":true,"invoice.view":true,"payment.receive":true,"accounts.view":true,"expenses.manage":true,"analytics.view":true}'::jsonb,true)
on conflict(role_key) do nothing;

alter table public.lab_role_templates enable row level security;
drop policy if exists lab_role_templates_admin_all on public.lab_role_templates;
create policy lab_role_templates_admin_all on public.lab_role_templates
for all to authenticated
using (public.lab_is_admin())
with check (public.lab_is_admin());

drop policy if exists profile_admin_update on public.user_profiles;
create policy profile_admin_update on public.user_profiles
for update to authenticated
using (public.lab_is_admin())
with check (public.lab_is_admin());

drop policy if exists profile_admin_insert on public.user_profiles;
create policy profile_admin_insert on public.user_profiles
for insert to authenticated
with check (public.lab_is_admin());

create or replace function public.lab_has_permission(p_permission text)
returns boolean
language plpgsql stable security definer set search_path=public
as $$
declare
  v_role text;
  v_active boolean;
  v_override jsonb;
  v_permissions jsonb;
begin
  if auth.uid() is null or nullif(trim(p_permission),'') is null then return false; end if;
  select coalesce(custom_role,role::text),active,permissions_override
    into v_role,v_active,v_override
  from public.user_profiles where id=auth.uid();
  if not found or not v_active then return false; end if;
  if v_role='admin' then return true; end if;
  if v_override is not null then
    return coalesce((v_override->>p_permission)::boolean,false);
  end if;
  select permissions into v_permissions from public.lab_role_templates where role_key=v_role;
  return coalesce((v_permissions->>p_permission)::boolean,false);
exception when invalid_text_representation then
  return false;
end $$;
grant execute on function public.lab_has_permission(text) to authenticated;

-- Enforce permissions for core patient/invoice/result operations at the database boundary.
drop policy if exists patients_insert_own on public.patients;
create policy patients_insert_own on public.patients for insert to authenticated
with check (user_id=auth.uid() and public.lab_has_permission('patients.create'));
drop policy if exists patients_admin_update on public.patients;
create policy patients_admin_update on public.patients for update to authenticated
using (user_id=auth.uid() and public.lab_has_permission('patients.edit'))
with check (user_id=auth.uid() and public.lab_has_permission('patients.edit'));

drop policy if exists invoices_insert_own on public.invoices;
create policy invoices_insert_own on public.invoices for insert to authenticated
with check (user_id=auth.uid() and public.lab_has_permission('invoice.create'));
drop policy if exists invoices_admin_update on public.invoices;
create policy invoices_admin_update on public.invoices for update to authenticated
using (user_id=auth.uid() and public.lab_has_permission('invoice.edit'))
with check (user_id=auth.uid() and public.lab_has_permission('invoice.edit'));

drop policy if exists items_insert_own on public.invoice_items;
create policy items_insert_own on public.invoice_items for insert to authenticated
with check (user_id=auth.uid() and public.lab_has_permission('invoice.create'));

drop policy if exists results_admin_write on public.lab_results;
create policy results_permission_write on public.lab_results for all to authenticated
using (user_id=auth.uid() and (public.lab_has_permission('results.edit') or public.lab_has_permission('results.create')))
with check (user_id=auth.uid() and (public.lab_has_permission('results.edit') or public.lab_has_permission('results.create')));

commit;
