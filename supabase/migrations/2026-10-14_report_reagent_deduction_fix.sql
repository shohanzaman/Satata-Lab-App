-- Connect reagent deduction to the actual Lab Reports workflow (lab_report_values).
-- The standalone Result Entry module writes lab_results; Lab Reports writes lab_report_values.
begin;
alter table public.lab_report_values add column if not exists stock_override boolean not null default false;

drop trigger if exists trg_consume_reagents_on_report_value_insert on public.lab_report_values;
create trigger trg_consume_reagents_on_report_value_insert
after insert on public.lab_report_values
for each row execute function public.consume_reagents_for_lab_result();

commit;
