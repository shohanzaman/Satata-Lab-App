-- Administrator-managed report layout and diagnostic letterhead image.
-- Additive only; does not modify report results, invoices or patient records.
begin;
create table if not exists public.report_layout_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  settings jsonb not null default '{}'::jsonb,
  letterhead_data_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint report_layout_settings_letterhead_size check (
    letterhead_data_url is null or length(letterhead_data_url) <= 3500000
  )
);
alter table public.report_layout_settings enable row level security;
drop policy if exists report_layout_settings_admin_select on public.report_layout_settings;
create policy report_layout_settings_admin_select on public.report_layout_settings
for select to authenticated using (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists report_layout_settings_admin_insert on public.report_layout_settings;
create policy report_layout_settings_admin_insert on public.report_layout_settings
for insert to authenticated with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists report_layout_settings_admin_update on public.report_layout_settings;
create policy report_layout_settings_admin_update on public.report_layout_settings
for update to authenticated using (user_id=auth.uid() and public.lab_is_admin())
with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists report_layout_settings_admin_delete on public.report_layout_settings;
create policy report_layout_settings_admin_delete on public.report_layout_settings
for delete to authenticated using (user_id=auth.uid() and public.lab_is_admin());
grant select, insert, update, delete on public.report_layout_settings to authenticated;
commit;
