-- Satata Lab invoice persistence upgrade. Additive only; existing rows are preserved.
begin;
alter table public.patients add column if not exists date_of_birth date;
alter table public.invoices
  add column if not exists discount_percent numeric(5,2) not null default 0 check (discount_percent between 0 and 100),
  add column if not exists extra_discount numeric(12,2) not null default 0 check (extra_discount >= 0),
  add column if not exists report_delivery_date date,
  add column if not exists report_delivery_time time;

create or replace function public.create_lab_invoice_v2(
  p_patient_name text,
  p_age text default null,
  p_gender text default null,
  p_phone text default null,
  p_address text default null,
  p_doctor_id uuid default null,
  p_referrer_id uuid default null,
  p_notes text default null,
  p_discount_percent numeric default 0,
  p_extra_discount numeric default 0,
  p_paid numeric default 0,
  p_payment_method text default 'cash',
  p_items jsonb default '[]'::jsonb,
  p_date_of_birth date default null,
  p_report_delivery_date date default null,
  p_report_delivery_time time default null
) returns jsonb language plpgsql security invoker set search_path=public
as $$
declare
 v_uid uuid:=auth.uid(); v_patient_id uuid; v_invoice_id uuid; v_patient_no text; v_invoice_no text;
 v_subtotal numeric(12,2):=0; v_discount numeric(12,2):=0; v_total numeric(12,2):=0; v_due numeric(12,2):=0;
 v_item jsonb; v_test_id uuid; v_name text; v_code text; v_category text; v_service_type text; v_department text; v_qty integer; v_rate numeric(12,2);
begin
 if v_uid is null then raise exception 'Authentication required'; end if;
 if nullif(trim(p_patient_name),'') is null then raise exception 'Patient name is required'; end if;
 if p_date_of_birth is not null and p_date_of_birth>current_date then raise exception 'Date of birth cannot be in the future'; end if;
 if coalesce(p_discount_percent,0)<0 or coalesce(p_discount_percent,0)>100 then raise exception 'Discount percentage must be between 0 and 100'; end if;
 if coalesce(p_extra_discount,0)<0 or coalesce(p_paid,0)<0 then raise exception 'Extra discount and paid amount must be non-negative'; end if;
 if jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Select at least one test or service'; end if;
 v_patient_no:='P-'||to_char(now(),'YYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
 v_invoice_no:='INV-'||to_char(now(),'YYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
 insert into public.patients(user_id,patient_no,patient_name,age,gender,phone,address,doctor_id,referrer_id,notes,date_of_birth)
 values(v_uid,v_patient_no,trim(p_patient_name),nullif(trim(coalesce(p_age,'')),''),nullif(trim(coalesce(p_gender,'')),''),nullif(trim(coalesce(p_phone,'')),''),nullif(trim(coalesce(p_address,'')),''),p_doctor_id,p_referrer_id,nullif(trim(coalesce(p_notes,'')),''),p_date_of_birth) returning id into v_patient_id;
 insert into public.invoices(user_id,invoice_no,patient_id,subtotal,discount,discount_percent,extra_discount,total,paid,due,payment_method,report_delivery_date,report_delivery_time,status)
 values(v_uid,v_invoice_no,v_patient_id,0,0,coalesce(p_discount_percent,0),coalesce(p_extra_discount,0),0,coalesce(p_paid,0),0,coalesce(p_payment_method,'cash'),p_report_delivery_date,p_report_delivery_time,'open') returning id into v_invoice_id;
 for v_item in select value from jsonb_array_elements(p_items) loop
   v_test_id:=nullif(v_item->>'test_id','')::uuid;
   v_qty:=greatest(1,least(99,coalesce((v_item->>'quantity')::integer,1)));
   select name,code,category,service_type,department,price into v_name,v_code,v_category,v_service_type,v_department,v_rate
   from public.test_catalog where id=v_test_id and user_id=v_uid and active=true;
   if not found then raise exception 'A selected test is unavailable. Refresh the catalog and try again.'; end if;
   insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
   values(v_uid,v_invoice_id,v_test_id,v_name,v_code,v_category,v_service_type,v_department,v_qty,v_rate,v_qty*v_rate);
 end loop;
 select coalesce(sum(amount),0) into v_subtotal from public.invoice_items where invoice_id=v_invoice_id and user_id=v_uid;
 v_discount:=round((v_subtotal*coalesce(p_discount_percent,0)/100+coalesce(p_extra_discount,0))::numeric,2);
 if v_discount>v_subtotal then raise exception 'Total discount cannot exceed subtotal'; end if;
 v_total:=v_subtotal-v_discount;
 if coalesce(p_paid,0)>v_total then raise exception 'Paid amount cannot exceed invoice total'; end if;
 v_due:=v_total-coalesce(p_paid,0);
 update public.invoices set subtotal=v_subtotal,discount=v_discount,total=v_total,due=v_due,
 status=case when v_due=0 then 'paid' when coalesce(p_paid,0)>0 then 'partial' else 'open' end
 where id=v_invoice_id and user_id=v_uid;
 return jsonb_build_object('invoice_id',v_invoice_id,'invoice_no',v_invoice_no,'patient_id',v_patient_id,'patient_no',v_patient_no,
 'subtotal',v_subtotal,'discount',v_discount,'discount_percent',coalesce(p_discount_percent,0),'extra_discount',coalesce(p_extra_discount,0),
 'total',v_total,'paid',coalesce(p_paid,0),'due',v_due,'date_of_birth',p_date_of_birth,
 'report_delivery_date',p_report_delivery_date,'report_delivery_time',p_report_delivery_time);
end;
$$;
revoke all on function public.create_lab_invoice_v2(text,text,text,text,text,uuid,uuid,text,numeric,numeric,numeric,text,jsonb,date,date,time) from public,anon;
grant execute on function public.create_lab_invoice_v2(text,text,text,text,text,uuid,uuid,text,numeric,numeric,numeric,text,jsonb,date,date,time) to authenticated;
commit;
