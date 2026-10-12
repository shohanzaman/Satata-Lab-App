-- Add the report notes column omitted from the original report migration.
-- Safe to run more than once; preserves all existing report data.
alter table public.lab_report_values
  add column if not exists notes text;
