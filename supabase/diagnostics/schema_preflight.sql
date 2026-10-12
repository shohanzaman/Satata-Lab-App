-- Satata Lab schema preflight (READ ONLY).
-- Run in the target project's Supabase SQL Editor before applying another migration.
-- This script does not insert, update, delete, or alter any data.

with expected(schema_name, table_name, column_name, feature) as (
  values
    ('public','user_profiles',null,'Authentication / staff roles'),
    ('public','doctors','name','Doctor directory'),
    ('public','local_referrers','name','Referrer directory'),
    ('public','test_catalog','department','Test catalog'),
    ('public','test_catalog','service_type','Test catalog'),
    ('public','patients','doctor_name','Doctor name snapshot'),
    ('public','invoices','payer_responsibility','Patient/referrer payer responsibility'),
    ('public','invoice_items','invoice_id','Invoice items'),
    ('public','lab_results','invoice_item_id','Basic result entry'),
    ('public','lab_report_templates','test_id','Report templates'),
    ('public','lab_report_templates','department','Report templates'),
    ('public','lab_report_template_fields','template_id','Report template fields'),
    ('public','lab_report_template_fields','field_key','Report template fields'),
    ('public','lab_report_values','invoice_item_id','Saved reports'),
    ('public','lab_report_values','result_values','Saved reports'),
    ('public','lab_report_values','notes','Saved report notes')
)
select
  e.feature,
  e.schema_name,
  e.table_name,
  e.column_name,
  case
    when t.table_name is null then 'MISSING TABLE'
    when e.column_name is null then 'TABLE OK'
    when c.column_name is null then 'MISSING COLUMN'
    else 'OK'
  end as status
from expected e
left join information_schema.tables t
  on t.table_schema=e.schema_name and t.table_name=e.table_name
left join information_schema.columns c
  on c.table_schema=e.schema_name and c.table_name=e.table_name
 and c.column_name=e.column_name
order by
  case
    when t.table_name is null then 0
    when e.column_name is not null and c.column_name is null then 1
    else 2
  end,
  e.feature,
  e.table_name,
  e.column_name;
