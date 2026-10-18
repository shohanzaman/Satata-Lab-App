-- Require admin approval before any pending account can read operational records.
-- Additive and rerunnable: only replaces the four known own-row SELECT policies.
begin;

create or replace function public.lab_is_approved()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select up.active = true and up.approved = true
    from public.user_profiles up
    where up.id = auth.uid()
  ), false);
$$;

revoke all on function public.lab_is_approved() from public;
grant execute on function public.lab_is_approved() to authenticated;

drop policy if exists patients_select_own on public.patients;
create policy patients_select_own
on public.patients
for select
to authenticated
using (user_id = auth.uid() and public.lab_is_approved());

drop policy if exists invoices_select_own on public.invoices;
create policy invoices_select_own
on public.invoices
for select
to authenticated
using (user_id = auth.uid() and public.lab_is_approved());

drop policy if exists items_select_own on public.invoice_items;
create policy items_select_own
on public.invoice_items
for select
to authenticated
using (user_id = auth.uid() and public.lab_is_approved());

drop policy if exists results_select_own on public.lab_results;
create policy results_select_own
on public.lab_results
for select
to authenticated
using (user_id = auth.uid() and public.lab_is_approved());

commit;
