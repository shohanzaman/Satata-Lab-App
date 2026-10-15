-- Permit report templates for all existing laboratory departments (including Serology/Widal).
-- Additive schema change only; existing templates and report values are preserved.
alter table public.lab_report_templates
  drop constraint if exists lab_report_templates_department_check;

alter table public.lab_report_templates
  add constraint lab_report_templates_department_check
  check (department in (
    'blood','urine','biochemistry','serology','hormone','immunology',
    'microbiology','stool','cytology','histopathology'
  ));
