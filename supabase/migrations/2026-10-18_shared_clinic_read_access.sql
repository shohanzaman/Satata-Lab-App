-- Allow approved staff with the relevant view permission to read shared clinic records.
-- This changes SELECT visibility only; it does not transfer ownership or broaden write policies.
begin;

drop policy if exists patients_select_own on public.patients;
create policy patients_select_own
on public.patients
for select
to authenticated
using (public.lab_is_approved() and public.lab_has_permission('patients.view'));

drop policy if exists invoices_select_own on public.invoices;
create policy invoices_select_own
on public.invoices
for select
to authenticated
using (public.lab_is_approved() and public.lab_has_permission('invoice.view'));

drop policy if exists items_select_own on public.invoice_items;
create policy items_select_own
on public.invoice_items
for select
to authenticated
using (public.lab_is_approved() and public.lab_has_permission('invoice.view'));

drop policy if exists results_select_own on public.lab_results;
create policy results_select_own
on public.lab_results
for select
to authenticated
using (
  public.lab_is_approved()
  and (
    public.lab_has_permission('results.view')
    or public.lab_has_permission('reports.view')
  )
);

commit;
