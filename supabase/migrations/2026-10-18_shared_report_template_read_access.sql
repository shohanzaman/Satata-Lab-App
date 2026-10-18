-- Share report templates with approved staff who can view reports.
-- Only administrators can write templates; no existing rows are modified.
begin;

drop policy if exists "report_templates_read_own" on public.lab_report_templates;
create policy "report_templates_read_own"
on public.lab_report_templates
for select
to authenticated
using (
  public.lab_is_approved()
  and (
    user_id = auth.uid()
    or public.lab_has_permission('reports.view')
  )
);

drop policy if exists "report_fields_read_own" on public.lab_report_template_fields;
create policy "report_fields_read_own"
on public.lab_report_template_fields
for select
to authenticated
using (
  public.lab_is_approved()
  and exists (
    select 1
    from public.lab_report_templates t
    where t.id = template_id
      and (
        t.user_id = auth.uid()
        or public.lab_has_permission('reports.view')
      )
  )
);

commit;
