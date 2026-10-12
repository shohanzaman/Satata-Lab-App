-- Preserve the selected doctor's name on the patient record as well as the foreign key.
-- Additive only; existing patient records are retained.
alter table public.patients add column if not exists doctor_name text;

update public.patients p
set doctor_name=d.name
from public.doctors d
where p.doctor_id=d.id and p.user_id=d.user_id and p.doctor_name is null;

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
  v_doctor_name text;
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
  if p_doctor_id is not null then
    select name into v_doctor_name from public.doctors where id=p_doctor_id and user_id=v_uid and active=true;
    if not found then raise exception 'Selected doctor is unavailable. Refresh the doctor list and try again.'; end if;
  end if;
  insert into public.patients(user_id,patient_no,patient_name,age,gender,phone,address,doctor_id,doctor_name,referrer_id,notes)
  values(v_uid,v_patient_no,trim(p_patient_name),nullif(trim(coalesce(p_age,'')),''),nullif(trim(coalesce(p_gender,'')),''),nullif(trim(coalesce(p_phone,'')),''),nullif(trim(coalesce(p_address,'')),''),p_doctor_id,v_doctor_name,p_referrer_id,nullif(trim(coalesce(p_notes,'')),''))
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
