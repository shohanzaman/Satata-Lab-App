-- Phase 2 foundation: test group/subgroup taxonomy and expanded diagnostic departments.
-- Additive migration. Preserves existing catalog rows and invoice history.
-- Prerequisite: initial lab schema is already installed.

create table if not exists public.test_groups (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  name text not null,
  code text,
  active boolean not null default true,
  display_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, name)
);

create table if not exists public.test_subgroups (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  group_id uuid not null references public.test_groups(id) on delete restrict,
  name text not null,
  code text,
  active boolean not null default true,
  display_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(group_id, name)
);

alter table public.test_catalog
  add column if not exists group_id uuid references public.test_groups(id) on delete set null,
  add column if not exists subgroup_id uuid references public.test_subgroups(id) on delete set null,
  add column if not exists report_enabled boolean not null default true,
  add column if not exists inventory_tracked boolean not null default false;

-- Replace the original narrow department check without removing any catalog rows.
alter table public.test_catalog drop constraint if exists test_catalog_department_check;
alter table public.test_catalog
  add constraint test_catalog_department_check
  check (department in (
    'blood','urine','biochemistry','serology','hormone','immunology',
    'microbiology','stool','cytology','histopathology','ultrasound',
    'xray_invoice','ecg_invoice','imaging'
  ));

-- Keep current service modes and add explicit report-capable imaging where needed.
alter table public.test_catalog drop constraint if exists test_catalog_service_type_check;
alter table public.test_catalog
  add constraint test_catalog_service_type_check
  check (service_type in ('lab_test','imaging_report','invoice_only'));

-- Add a wider department vocabulary for templates. Existing Blood/Urine rows remain valid.
alter table public.lab_report_templates drop constraint if exists lab_report_templates_department_check;
alter table public.lab_report_templates
  add constraint lab_report_templates_department_check
  check (department in (
    'blood','urine','biochemistry','serology','hormone','immunology',
    'microbiology','stool','cytology','histopathology','ultrasound','imaging'
  ));

create index if not exists idx_test_catalog_group on public.test_catalog(user_id, group_id, subgroup_id, active);
create index if not exists idx_test_groups_user_active on public.test_groups(user_id, active, display_order);
create index if not exists idx_test_subgroups_group on public.test_subgroups(user_id, group_id, active, display_order);

alter table public.test_groups enable row level security;
alter table public.test_subgroups enable row level security;

drop policy if exists "test_groups_read_own" on public.test_groups;
create policy "test_groups_read_own" on public.test_groups
  for select to authenticated using (user_id = auth.uid());
drop policy if exists "test_groups_admin_write" on public.test_groups;
create policy "test_groups_admin_write" on public.test_groups
  for all to authenticated using (user_id = auth.uid() and public.lab_is_admin())
  with check (user_id = auth.uid() and public.lab_is_admin());

drop policy if exists "test_subgroups_read_own" on public.test_subgroups;
create policy "test_subgroups_read_own" on public.test_subgroups
  for select to authenticated using (user_id = auth.uid());
drop policy if exists "test_subgroups_admin_write" on public.test_subgroups;
create policy "test_subgroups_admin_write" on public.test_subgroups
  for all to authenticated using (user_id = auth.uid() and public.lab_is_admin())
  with check (user_id = auth.uid() and public.lab_is_admin());

grant select, insert, update, delete on public.test_groups, public.test_subgroups to authenticated;

-- Backfill one group for each existing category and link existing catalog rows.
-- Existing category labels and all existing test IDs/rates are retained.
insert into public.test_groups(user_id, name, code)
select distinct tc.user_id, nullif(trim(tc.category), ''), upper(regexp_replace(trim(tc.category), '[^A-Za-z0-9]+', '_', 'g'))
from public.test_catalog tc
where nullif(trim(tc.category), '') is not null
on conflict (user_id, name) do nothing;

update public.test_catalog tc
set group_id = tg.id
from public.test_groups tg
where tg.user_id = tc.user_id
  and lower(tg.name) = lower(trim(tc.category))
  and tc.group_id is null;
