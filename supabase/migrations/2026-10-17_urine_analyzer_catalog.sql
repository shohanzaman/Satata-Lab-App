-- Add Urine for Analyzer to each existing Satata Lab user's invoice catalog.
-- Additive and idempotent: does not modify invoices or existing test prices.
begin;
insert into public.test_catalog (
  user_id, code, name, category, service_type, department, price,
  unit, reference_range, specimen, active
)
select u.user_id, 'URINE-ANALYZER', 'Urine for Analyzer', 'Urine', 'lab_test', 'urine', 250,
       null, null, 'Urine', true
from (select distinct user_id from public.test_catalog where user_id is not null) u
where not exists (
  select 1 from public.test_catalog existing
  where existing.user_id = u.user_id
    and (lower(trim(existing.name)) in ('urine for analyzer','urine for analyser')
         or upper(trim(coalesce(existing.code,''))) = 'URINE-ANALYZER')
);
commit;
