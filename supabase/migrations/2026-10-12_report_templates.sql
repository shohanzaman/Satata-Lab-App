-- Additive report-template system for Satata Lab. Safe to apply to the existing schema; no data is dropped.
create table if not exists public.lab_report_templates (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  test_id uuid not null references public.test_catalog(id) on delete cascade,
  title text not null,
  department text not null check (department in ('blood','urine')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id,test_id)
);
create table if not exists public.lab_report_template_fields (
  id uuid primary key default gen_random_uuid(),
  template_id uuid not null references public.lab_report_templates(id) on delete cascade,
  field_key text not null,
  label text not null,
  unit text,
  reference_range text,
  display_order integer not null default 0,
  created_at timestamptz not null default now(),
  unique(template_id,field_key)
);
create table if not exists public.lab_report_values (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  invoice_item_id uuid not null references public.invoice_items(id) on delete cascade,
  template_id uuid not null references public.lab_report_templates(id),
  result_values jsonb not null default '{}'::jsonb,
  status text not null default 'entered' check (status in ('entered','verified','released')),
  entered_by uuid references auth.users(id),
  entered_at timestamptz not null default now(),
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(invoice_item_id)
);
create index if not exists idx_lab_report_templates_user on public.lab_report_templates(user_id,active);
create index if not exists idx_lab_report_fields_order on public.lab_report_template_fields(template_id,display_order);
create index if not exists idx_lab_report_values_user on public.lab_report_values(user_id,created_at desc);
alter table public.lab_report_templates enable row level security;
alter table public.lab_report_template_fields enable row level security;
alter table public.lab_report_values enable row level security;
drop policy if exists "report_templates_read_own" on public.lab_report_templates;
create policy "report_templates_read_own" on public.lab_report_templates for select to authenticated using(user_id=auth.uid());
drop policy if exists "report_templates_admin_write" on public.lab_report_templates;
create policy "report_templates_admin_write" on public.lab_report_templates for all to authenticated using(user_id=auth.uid() and public.lab_is_admin()) with check(user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "report_fields_read_own" on public.lab_report_template_fields;
create policy "report_fields_read_own" on public.lab_report_template_fields for select to authenticated using(exists(select 1 from public.lab_report_templates t where t.id=template_id and t.user_id=auth.uid()));
drop policy if exists "report_fields_admin_write" on public.lab_report_template_fields;
create policy "report_fields_admin_write" on public.lab_report_template_fields for all to authenticated using(exists(select 1 from public.lab_report_templates t where t.id=template_id and t.user_id=auth.uid() and public.lab_is_admin())) with check(exists(select 1 from public.lab_report_templates t where t.id=template_id and t.user_id=auth.uid() and public.lab_is_admin()));
drop policy if exists "report_values_read_own" on public.lab_report_values;
create policy "report_values_read_own" on public.lab_report_values for select to authenticated using(user_id=auth.uid());
drop policy if exists "report_values_tech_write" on public.lab_report_values;
create policy "report_values_tech_write" on public.lab_report_values for all to authenticated using(user_id=auth.uid() and public.current_lab_role() in ('admin','technician')) with check(user_id=auth.uid() and public.current_lab_role() in ('admin','technician'));
grant select,insert,update,delete on public.lab_report_templates,public.lab_report_template_fields,public.lab_report_values to authenticated;

-- Preload an 18-parameter CBC template for each existing CBC catalog item.
-- Values are intentionally blank; reference ranges are configurable and must be approved by the laboratory.
do $$
declare t record; template_uuid uuid;
begin
 for t in select id,user_id,department,name from public.test_catalog
   where active=true and (name ilike '%CBC%' or code ilike '%CBC%') and department='blood'
 loop
   insert into public.lab_report_templates(user_id,test_id,title,department)
   result_values(t.user_id,t.id,'Complete Blood Count (CBC)','blood')
   on conflict(user_id,test_id) do update set title=excluded.title
   returning id into template_uuid;
   insert into public.lab_report_template_fields(template_id,field_key,label,unit,reference_range,display_order) result_values
    (template_uuid,'haemoglobin','Haemoglobin (Hb)','g/dL','',1),
    (template_uuid,'rbc','Red Blood Cell Count (RBC)','10^12/L','',2),
    (template_uuid,'haematocrit','Haematocrit (HCT)','%','',3),
    (template_uuid,'mcv','Mean Corpuscular Volume (MCV)','fL','',4),
    (template_uuid,'mch','Mean Corpuscular Haemoglobin (MCH)','pg','',5),
    (template_uuid,'mchc','Mean Corpuscular Haemoglobin Concentration (MCHC)','g/dL','',6),
    (template_uuid,'rdw_cv','RDW-CV','%','',7),
    (template_uuid,'total_wbc','Total WBC Count','10^9/L','',8),
    (template_uuid,'neutrophils','Neutrophils','%','',9),
    (template_uuid,'lymphocytes','Lymphocytes','%','',10),
    (template_uuid,'monocytes','Monocytes','%','',11),
    (template_uuid,'eosinophils','Eosinophils','%','',12),
    (template_uuid,'basophils','Basophils','%','',13),
    (template_uuid,'platelet_count','Platelet Count','10^9/L','',14),
    (template_uuid,'mpv','Mean Platelet Volume (MPV)','fL','',15),
    (template_uuid,'pct','Plateletcrit (PCT)','%','',16),
    (template_uuid,'pdw','Platelet Distribution Width (PDW)','fL','',17),
    (template_uuid,'esr','ESR','mm/hr','',18)
   on conflict(template_id,field_key) do nothing;
 end loop;
end $$;
