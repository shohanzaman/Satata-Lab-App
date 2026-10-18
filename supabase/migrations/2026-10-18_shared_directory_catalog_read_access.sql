-- Let approved staff read shared clinic directories/catalog, while keeping writes admin-only.
-- No ownership changes and no data modifications.
begin;

drop policy if exists doctors_select_own on public.doctors;
create policy doctors_select_own
on public.doctors
for select
to authenticated
using (public.lab_is_approved() and public.lab_has_permission('directory.manage'));

drop policy if exists referrers_select_own on public.local_referrers;
create policy referrers_select_own
on public.local_referrers
for select
to authenticated
using (public.lab_is_approved() and public.lab_has_permission('directory.manage'));

drop policy if exists catalog_select_own on public.test_catalog;
create policy catalog_select_own
on public.test_catalog
for select
to authenticated
using (public.lab_is_approved() and public.lab_has_permission('catalog.view'));

drop policy if exists test_groups_read_own on public.test_groups;
create policy test_groups_read_own
on public.test_groups
for select
to authenticated
using (public.lab_is_approved() and public.lab_has_permission('catalog.view'));

drop policy if exists test_subgroups_read_own on public.test_subgroups;
create policy test_subgroups_read_own
on public.test_subgroups
for select
to authenticated
using (public.lab_is_approved() and public.lab_has_permission('catalog.view'));

commit;
