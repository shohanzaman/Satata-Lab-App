-- Satata Lab: automatic specimen consumables + Accounts/HR foundation.
-- Additive migration. Does not delete or rewrite existing patient, invoice, result, or inventory data.
begin;

create table if not exists public.hr_employees (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  employee_code text not null,
  full_name text not null,
  designation text not null,
  department text,
  phone text,
  email text,
  joining_date date not null default current_date,
  salary_amount numeric(12,2) not null default 0 check (salary_amount >= 0),
  employment_status text not null default 'active' check (employment_status in ('active','on_leave','inactive')),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, employee_code)
);
create table if not exists public.hr_attendance (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  employee_id uuid not null references public.hr_employees(id) on delete restrict,
  attendance_date date not null default current_date,
  status text not null check (status in ('present','absent','late','half_day','leave')),
  check_in time,
  check_out time,
  notes text,
  created_at timestamptz not null default now(),
  unique(user_id, employee_id, attendance_date)
);
create table if not exists public.hr_leave_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  employee_id uuid not null references public.hr_employees(id) on delete restrict,
  leave_type text not null default 'casual',
  start_date date not null,
  end_date date not null,
  reason text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check (end_date >= start_date)
);
create table if not exists public.hr_payroll (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  employee_id uuid not null references public.hr_employees(id) on delete restrict,
  pay_month date not null,
  base_salary numeric(12,2) not null default 0 check (base_salary >= 0),
  additions numeric(12,2) not null default 0 check (additions >= 0),
  deductions numeric(12,2) not null default 0 check (deductions >= 0),
  net_salary numeric(12,2) generated always as (base_salary + additions - deductions) stored,
  paid_amount numeric(12,2) not null default 0 check (paid_amount >= 0),
  payment_date date,
  payment_method text not null default 'cash',
  notes text,
  created_at timestamptz not null default now(),
  unique(user_id, employee_id, pay_month),
  check (paid_amount <= base_salary + additions - deductions)
);

alter table public.hr_employees enable row level security;
alter table public.hr_attendance enable row level security;
alter table public.hr_leave_requests enable row level security;
alter table public.hr_payroll enable row level security;
drop policy if exists hr_employees_owner_all on public.hr_employees;
create policy hr_employees_owner_all on public.hr_employees for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists hr_attendance_owner_all on public.hr_attendance;
create policy hr_attendance_owner_all on public.hr_attendance for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists hr_leave_owner_all on public.hr_leave_requests;
create policy hr_leave_owner_all on public.hr_leave_requests for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists hr_payroll_owner_all on public.hr_payroll;
create policy hr_payroll_owner_all on public.hr_payroll for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());

create index if not exists idx_hr_attendance_date on public.hr_attendance(user_id, attendance_date desc);
create index if not exists idx_hr_leave_status on public.hr_leave_requests(user_id, status, start_date);
create index if not exists idx_hr_payroll_month on public.hr_payroll(user_id, pay_month desc);

-- One consumable of each required type per invoice, regardless of how many qualifying tests are on it.
create or replace function public.add_invoice_specimen_consumables()
returns trigger language plpgsql security definer set search_path=public
as $$
declare
  v_is_cbc boolean := false;
  v_is_biochem boolean := false;
  v_is_serum boolean := false;
  v_is_urine boolean := false;
  v_has_cbc boolean := false;
  v_has_biochem boolean := false;
  v_has_serum boolean := false;
  v_has_urine boolean := false;
begin
  if coalesce(new.category,'')='Consumables' or new.test_id is null then return new; end if;
  select
    bool_or((lower(coalesce(tc.name,new.item_name)) like '%cbc%' or lower(coalesce(tc.code,new.item_code,''))='cbc') and tc.department='blood'),
    bool_or(tc.department='biochemistry'),
    bool_or(tc.department in ('serology','hormone','immunology') or lower(coalesce(tc.specimen,'')) like '%serum%'),
    bool_or(tc.department='urine')
  into v_is_cbc,v_is_biochem,v_is_serum,v_is_urine
  from public.test_catalog tc where tc.id=new.test_id and tc.user_id=new.user_id;

  select
    coalesce(bool_or((lower(item_name) like '%cbc%' or lower(coalesce(item_code,''))='cbc') and department='blood'),false),
    coalesce(bool_or(department='biochemistry'),false),
    coalesce(bool_or(department in ('serology','hormone','immunology')),false),
    coalesce(bool_or(department='urine'),false)
  into v_has_cbc,v_has_biochem,v_has_serum,v_has_urine
  from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and id<>new.id and coalesce(category,'')<>'Consumables';

  v_is_cbc:=coalesce(v_is_cbc,false) or v_has_cbc;
  v_is_biochem:=coalesce(v_is_biochem,false) or v_has_biochem;
  v_is_serum:=coalesce(v_is_serum,false) or v_has_serum;
  v_is_urine:=coalesce(v_is_urine,false) or v_has_urine;

  if v_is_cbc then
    if not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and category='Consumables' and item_code='CON-EDTA') then
      insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
      values(new.user_id,new.invoice_id,null,'EDTA Tube','CON-EDTA','Consumables','invoice_only','blood',1,10,10);
    end if;
    if not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and category='Consumables' and item_code='CON-ESR') then
      insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
      values(new.user_id,new.invoice_id,null,'ESR Tube','CON-ESR','Consumables','invoice_only','blood',1,10,10);
    end if;
  end if;
  if v_is_biochem or v_is_serum or v_is_cbc then
    if (v_is_biochem or v_is_serum) and not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and category='Consumables' and item_code='CON-RED') then
      insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
      values(new.user_id,new.invoice_id,null,'RED Tube','CON-RED','Consumables','invoice_only','blood',1,5,5);
    end if;
    if not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and category='Consumables' and item_code='CON-SYRINGE') then
      insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
      values(new.user_id,new.invoice_id,null,'Syringe','CON-SYRINGE','Consumables','invoice_only','blood',1,5,5);
    end if;
  end if;
  if v_is_urine and not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and category='Consumables' and item_code='CON-URINE-POT') then
    insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
    values(new.user_id,new.invoice_id,null,'Urine Pot','CON-URINE-POT','Consumables','invoice_only','urine',1,10,10);
  end if;
  return new;
end $$;

drop trigger if exists trg_invoice_specimen_consumables on public.invoice_items;
create trigger trg_invoice_specimen_consumables after insert on public.invoice_items
for each row execute function public.add_invoice_specimen_consumables();

commit;
