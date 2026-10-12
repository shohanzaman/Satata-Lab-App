-- Satata Lab App: initial schema for a NEW Supabase project.
-- Review this migration before running it. It does not drop or truncate data.
create extension if not exists pgcrypto;

do $$ begin
  create type public.lab_role as enum ('admin','reception','technician','verifier','accounts');
exception when duplicate_object then null; end $$;

create table if not exists public.user_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  role public.lab_role not null default 'reception',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.doctors (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  name text not null,
  degree text,
  specialization text,
  phone text,
  address text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.local_referrers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  name text not null,
  referrer_type text not null default 'Local Referrer',
  phone text,
  address text,
  commission_type text not null default 'none' check (commission_type in ('none','fixed','percentage')),
  commission_value numeric(12,2) not null default 0 check (commission_value >= 0),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.test_catalog (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  code text not null,
  name text not null,
  category text not null,
  service_type text not null default 'lab_test' check (service_type in ('lab_test','invoice_only')),
  department text not null default 'blood' check (department in ('blood','urine','xray_invoice','ecg_invoice')),
  price numeric(12,2) not null default 0 check (price >= 0),
  specimen text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique(user_id, code)
);
create table if not exists public.patients (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  patient_no text not null,
  patient_name text not null,
  age text,
  gender text,
  phone text,
  address text,
  doctor_id uuid references public.doctors(id) on delete set null,
  referrer_id uuid references public.local_referrers(id) on delete set null,
  notes text,
  created_at timestamptz not null default now(),
  unique(user_id, patient_no)
);
create table if not exists public.invoices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  invoice_no text not null,
  patient_id uuid not null references public.patients(id),
  subtotal numeric(12,2) not null default 0 check (subtotal >= 0),
  discount numeric(12,2) not null default 0 check (discount >= 0),
  total numeric(12,2) not null default 0 check (total >= 0),
  paid numeric(12,2) not null default 0 check (paid >= 0),
  due numeric(12,2) not null default 0 check (due >= 0),
  payment_method text not null default 'cash',
  status text not null default 'open' check (status in ('open','partial','paid','cancelled')),
  created_at timestamptz not null default now(),
  unique(user_id, invoice_no)
);
create table if not exists public.invoice_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  invoice_id uuid not null references public.invoices(id) on delete cascade,
  test_id uuid references public.test_catalog(id) on delete set null,
  item_name text not null,
  item_code text,
  category text not null,
  service_type text not null check (service_type in ('lab_test','invoice_only')),
  department text not null check (department in ('blood','urine','xray_invoice','ecg_invoice')),
  quantity integer not null default 1 check (quantity > 0),
  rate numeric(12,2) not null check (rate >= 0),
  amount numeric(12,2) not null check (amount >= 0),
  created_at timestamptz not null default now()
);
create table if not exists public.lab_results (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  invoice_item_id uuid not null references public.invoice_items(id) on delete cascade,
  result_value text,
  unit text,
  reference_range text,
  status text not null default 'pending' check (status in ('pending','entered','verified','released')),
  entered_by uuid references auth.users(id),
  verified_by uuid references auth.users(id),
  entered_at timestamptz,
  verified_at timestamptz,
  notes text,
  created_at timestamptz not null default now(),
  unique(invoice_item_id)
);
create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  expense_date date not null default current_date,
  category text not null,
  description text,
  amount numeric(12,2) not null check (amount > 0),
  payment_method text not null default 'cash',
  created_at timestamptz not null default now()
);
create table if not exists public.audit_logs (
  id bigint generated always as identity primary key,
  user_id uuid references auth.users(id),
  action text not null,
  table_name text not null,
  record_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_patients_user_created on public.patients(user_id, created_at desc);
create index if not exists idx_patients_user_phone on public.patients(user_id, phone);
create index if not exists idx_invoices_user_created on public.invoices(user_id, created_at desc);
create index if not exists idx_invoice_items_invoice on public.invoice_items(invoice_id);
create index if not exists idx_test_catalog_user_active on public.test_catalog(user_id, active, name);
create index if not exists idx_lab_results_status on public.lab_results(user_id, status);

create or replace function public.current_lab_role()
returns public.lab_role language sql stable security definer set search_path=public
as $$ select role from public.user_profiles where id=auth.uid() and active=true $$;
create or replace function public.lab_is_admin()
returns boolean language sql stable security definer set search_path=public
as $$ select coalesce(public.current_lab_role()='admin',false) $$;
grant execute on function public.current_lab_role() to authenticated;
grant execute on function public.lab_is_admin() to authenticated;

create or replace function public.handle_lab_user_signup()
returns trigger language plpgsql security definer set search_path=public
as $$ begin
  insert into public.user_profiles(id,display_name,role)
  values(new.id,coalesce(new.raw_user_meta_data->>'full_name',split_part(new.email,'@',1)),'reception')
  on conflict(id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created_lab on auth.users;
create trigger on_auth_user_created_lab after insert on auth.users
for each row execute function public.handle_lab_user_signup();

-- Row Level Security: users can only access their own centre's rows.
alter table public.user_profiles enable row level security;
alter table public.doctors enable row level security;
alter table public.local_referrers enable row level security;
alter table public.test_catalog enable row level security;
alter table public.patients enable row level security;
alter table public.invoices enable row level security;
alter table public.invoice_items enable row level security;
alter table public.lab_results enable row level security;
alter table public.expenses enable row level security;
alter table public.audit_logs enable row level security;

drop policy if exists "profile_read_own" on public.user_profiles;
create policy "profile_read_own" on public.user_profiles for select to authenticated using (id=auth.uid());
drop policy if exists "profile_admin_read" on public.user_profiles;
create policy "profile_admin_read" on public.user_profiles for select to authenticated using (public.lab_is_admin());
drop policy if exists "doctors_select_own" on public.doctors;
create policy "doctors_select_own" on public.doctors for select to authenticated using (user_id=auth.uid());
drop policy if exists "doctors_admin_write" on public.doctors;
create policy "doctors_admin_write" on public.doctors for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "referrers_select_own" on public.local_referrers;
create policy "referrers_select_own" on public.local_referrers for select to authenticated using (user_id=auth.uid());
drop policy if exists "referrers_admin_write" on public.local_referrers;
create policy "referrers_admin_write" on public.local_referrers for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "catalog_select_own" on public.test_catalog;
create policy "catalog_select_own" on public.test_catalog for select to authenticated using (user_id=auth.uid());
drop policy if exists "catalog_admin_write" on public.test_catalog;
create policy "catalog_admin_write" on public.test_catalog for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "patients_select_own" on public.patients;
create policy "patients_select_own" on public.patients for select to authenticated using (user_id=auth.uid());
drop policy if exists "patients_insert_own" on public.patients;
create policy "patients_insert_own" on public.patients for insert to authenticated with check (user_id=auth.uid());
drop policy if exists "patients_admin_update" on public.patients;
create policy "patients_admin_update" on public.patients for update to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "invoices_select_own" on public.invoices;
create policy "invoices_select_own" on public.invoices for select to authenticated using (user_id=auth.uid());
drop policy if exists "invoices_insert_own" on public.invoices;
create policy "invoices_insert_own" on public.invoices for insert to authenticated with check (user_id=auth.uid());
drop policy if exists "invoices_admin_update" on public.invoices;
create policy "invoices_admin_update" on public.invoices for update to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "items_select_own" on public.invoice_items;
create policy "items_select_own" on public.invoice_items for select to authenticated using (user_id=auth.uid());
drop policy if exists "items_insert_own" on public.invoice_items;
create policy "items_insert_own" on public.invoice_items for insert to authenticated with check (user_id=auth.uid());
drop policy if exists "results_select_own" on public.lab_results;
create policy "results_select_own" on public.lab_results for select to authenticated using (user_id=auth.uid());
drop policy if exists "results_admin_write" on public.lab_results;
create policy "results_admin_write" on public.lab_results for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "expenses_admin_all" on public.expenses;
create policy "expenses_admin_all" on public.expenses for all to authenticated using (user_id=auth.uid() and public.lab_is_admin()) with check (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "audit_select_own" on public.audit_logs;
create policy "audit_select_own" on public.audit_logs for select to authenticated using (user_id=auth.uid() and public.lab_is_admin());
drop policy if exists "audit_insert_own" on public.audit_logs;
create policy "audit_insert_own" on public.audit_logs for insert to authenticated with check (user_id=auth.uid());

-- Transactional RPC: patient + invoice + all invoice items are saved together or rolled back.
create or replace function public.create_lab_invoice(
  p_patient_name text,
  p_age text default null,
  p_gender text default null,
  p_phone text default null,
  p_address text default null,
  p_doctor_id uuid default null,
  p_referrer_id uuid default null,
  p_notes text default null,
  p_discount numeric default 0,
  p_paid numeric default 0,
  p_payment_method text default 'cash',
  p_items jsonb default '[]'::jsonb
) returns jsonb language plpgsql security invoker set search_path=public
as $$
declare
  v_uid uuid := auth.uid();
  v_patient_id uuid;
  v_invoice_id uuid;
  v_patient_no text;
  v_invoice_no text;
  v_subtotal numeric(12,2);
  v_total numeric(12,2);
  v_due numeric(12,2);
  v_item jsonb;
  v_test_id uuid;
  v_name text;
  v_code text;
  v_category text;
  v_service_type text;
  v_department text;
  v_qty integer;
  v_rate numeric(12,2);
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if nullif(trim(p_patient_name),'') is null then raise exception 'Patient name is required'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items)=0 then raise exception 'Select at least one test or service'; end if;
  if coalesce(p_discount,0)<0 or coalesce(p_paid,0)<0 then raise exception 'Discount and paid amount must be non-negative'; end if;
  v_subtotal := 0;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_qty := greatest(1,least(99,coalesce((v_item->>'quantity')::integer,1)));
    v_rate := coalesce((v_item->>'rate')::numeric,0);
    if v_rate<0 then raise exception 'Invalid item rate'; end if;
    v_subtotal := v_subtotal + (v_qty*v_rate);
  end loop;
  if p_discount>v_subtotal then raise exception 'Discount cannot exceed subtotal'; end if;
  v_total := v_subtotal-coalesce(p_discount,0);
  if coalesce(p_paid,0)>v_total then raise exception 'Paid amount cannot exceed total'; end if;
  v_due := v_total-coalesce(p_paid,0);
  v_patient_no := 'P-'||to_char(now(),'YYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
  v_invoice_no := 'INV-'||to_char(now(),'YYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
  insert into public.patients(user_id,patient_no,patient_name,age,gender,phone,address,doctor_id,referrer_id,notes)
  values(v_uid,v_patient_no,trim(p_patient_name),nullif(trim(coalesce(p_age,'')),''),nullif(trim(coalesce(p_gender,'')),''),nullif(trim(coalesce(p_phone,'')),''),nullif(trim(coalesce(p_address,'')),''),p_doctor_id,p_referrer_id,nullif(trim(coalesce(p_notes,'')),''))
  returning id into v_patient_id;
  insert into public.invoices(user_id,invoice_no,patient_id,subtotal,discount,total,paid,due,payment_method,status)
  values(v_uid,v_invoice_no,v_patient_id,v_subtotal,coalesce(p_discount,0),v_total,coalesce(p_paid,0),v_due,coalesce(p_payment_method,'cash'),case when v_due=0 then 'paid' when coalesce(p_paid,0)>0 then 'partial' else 'open' end)
  returning id into v_invoice_id;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_test_id := nullif(v_item->>'test_id','')::uuid;
    v_qty := greatest(1,least(99,coalesce((v_item->>'quantity')::integer,1)));
    v_rate := coalesce((v_item->>'rate')::numeric,0);
    select name,code,category,service_type,department into v_name,v_code,v_category,v_service_type,v_department
      from public.test_catalog where id=v_test_id and user_id=v_uid and active=true;
    if not found then raise exception 'A selected test is unavailable. Refresh the catalog and try again.'; end if;
    -- Use authoritative database catalog values rather than trusting browser-provided prices/names.
    v_rate := (select price from public.test_catalog where id=v_test_id and user_id=v_uid);
    insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
    values(v_uid,v_invoice_id,v_test_id,v_name,v_code,v_category,v_service_type,v_department,v_qty,v_rate,v_qty*v_rate);
  end loop;
  -- Recalculate from authoritative catalog prices before finalizing invoice totals.
  select coalesce(sum(amount),0) into v_subtotal from public.invoice_items where invoice_id=v_invoice_id and user_id=v_uid;
  if p_discount>v_subtotal then raise exception 'Discount exceeds catalog total'; end if;
  v_total := v_subtotal-coalesce(p_discount,0);
  if coalesce(p_paid,0)>v_total then raise exception 'Paid amount exceeds catalog total'; end if;
  v_due := v_total-coalesce(p_paid,0);
  update public.invoices set subtotal=v_subtotal,total=v_total,due=v_due,status=case when v_due=0 then 'paid' when coalesce(p_paid,0)>0 then 'partial' else 'open' end where id=v_invoice_id;
  return jsonb_build_object('invoice_id',v_invoice_id,'invoice_no',v_invoice_no,'patient_id',v_patient_id,'patient_no',v_patient_no,'subtotal',v_subtotal,'discount',coalesce(p_discount,0),'total',v_total,'paid',coalesce(p_paid,0),'due',v_due);
end $$;
grant execute on function public.create_lab_invoice(text,text,text,text,text,uuid,uuid,text,numeric,numeric,text,jsonb) to authenticated;

-- First administrator bootstrap (run manually ONCE after the owner's account has been created):
-- update public.user_profiles set role='admin', updated_at=now() where id='OWNER_AUTH_USER_UUID';
-- Then add initial test catalog rows using the authenticated admin UI or SQL with the owner's user_id.
