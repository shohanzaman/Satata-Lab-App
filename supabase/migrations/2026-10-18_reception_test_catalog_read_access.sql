-- Allow approved reception staff who can create invoices to read the shared test catalog.
-- Catalog writes remain admin-only; no existing data is changed.
begin;

drop policy if exists catalog_select_own on public.test_catalog;
create policy catalog_select_own
on public.test_catalog
for select
to authenticated
using (
  public.lab_is_approved()
  and (
    public.lab_has_permission('catalog.view')
    or public.lab_has_permission('invoice.create')
  )
);

drop policy if exists test_groups_read_own on public.test_groups;
create policy test_groups_read_own
on public.test_groups
for select
to authenticated
using (
  public.lab_is_approved()
  and (
    public.lab_has_permission('catalog.view')
    or public.lab_has_permission('invoice.create')
  )
);

drop policy if exists test_subgroups_read_own on public.test_subgroups;
create policy test_subgroups_read_own
on public.test_subgroups
for select
to authenticated
using (
  public.lab_is_approved()
  and (
    public.lab_has_permission('catalog.view')
    or public.lab_has_permission('invoice.create')
  )
);

commit;
