-- Fix invoice totals for approved reception users when RLS hides inserted rows or blocks summary updates.
-- Uses SECURITY DEFINER only with explicit session, approval and permission checks.
-- Existing invoices and patient records are not modified by this migration.
begin;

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
) returns jsonb language plpgsql security definer set search_path=public, pg_temp
as $$
declare
 v_uid uuid:=auth.uid(); v_patient_id uuid; v_invoice_id uuid; v_patient_no text; v_invoice_no text;
 v_subtotal numeric(12,2):=0; v_discount numeric(12,2):=0; v_total numeric(12,2):=0; v_due numeric(12,2):=0;
 v_item jsonb; v_test_id uuid; v_name text; v_code text; v_category text; v_service_type text; v_department text; v_qty integer; v_rate numeric(12,2);
begin
 if v_uid is null then raise exception 'Authentication required'; end if;
 if not public.lab_is_approved() or not public.lab_has_permission('patients.create') or not public.lab_has_permission('invoice.create') then raise exception 'You are not permitted to create patients and invoices'; end if;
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

revoke all on function public.create_lab_invoice_v2(text,text,text,text,text,uuid,uuid,text,numeric,numeric,numeric,text,jsonb,date,date,time) from public, anon;
grant execute on function public.create_lab_invoice_v2(text,text,text,text,text,uuid,uuid,text,numeric,numeric,numeric,text,jsonb,date,date,time) to authenticated;


CREATE OR REPLACE FUNCTION public.create_lab_invoice_for_existing_patient_v1(
  p_patient_id uuid,
  p_discount_percent numeric DEFAULT 0,
  p_extra_discount numeric DEFAULT 0,
  p_paid numeric DEFAULT 0,
  p_payment_method text DEFAULT 'cash',
  p_items jsonb DEFAULT '[]'::jsonb,
  p_report_delivery_date date DEFAULT NULL,
  p_report_delivery_time time without time zone DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_patient public.patients%ROWTYPE;
  v_invoice_id uuid;
  v_invoice_no text;
  v_subtotal numeric(12,2) := 0;
  v_discount numeric(12,2) := 0;
  v_total numeric(12,2) := 0;
  v_due numeric(12,2) := 0;
  v_item jsonb;
  v_test_id uuid;
  v_name text;
  v_code text;
  v_category text;
  v_service_type text;
  v_department text;
  v_qty integer;
  v_rate numeric(12,2);
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF NOT public.lab_is_approved() OR NOT public.lab_has_permission('patients.view') OR NOT public.lab_has_permission('invoice.create') THEN
    RAISE EXCEPTION 'You are not permitted to create an invoice for this patient';
  END IF;
  SELECT * INTO v_patient FROM public.patients WHERE id=p_patient_id;
  -- SELECT RLS limits this to approved shared-clinic patients visible to this user.
  IF NOT FOUND THEN RAISE EXCEPTION 'Existing patient was not found or is not accessible to this account'; END IF;
  IF NOT public.lab_is_approved() OR NOT public.lab_has_permission('patients.view') OR NOT public.lab_has_permission('invoice.create') THEN
    RAISE EXCEPTION 'You are not permitted to create an invoice for this patient';
  END IF;
  IF COALESCE(p_discount_percent,0)<0 OR COALESCE(p_discount_percent,0)>100 THEN
    RAISE EXCEPTION 'Discount percentage must be between 0 and 100';
  END IF;
  IF COALESCE(p_extra_discount,0)<0 OR COALESCE(p_paid,0)<0 THEN
    RAISE EXCEPTION 'Extra discount and paid amount must be non-negative';
  END IF;
  IF jsonb_typeof(p_items)<>'array' OR jsonb_array_length(p_items)=0 THEN
    RAISE EXCEPTION 'Select at least one test or service';
  END IF;

  v_invoice_no := 'INV-'||to_char(now(),'YYMMDD')||'-'||
    upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
  INSERT INTO public.invoices(
    user_id,invoice_no,patient_id,subtotal,discount,discount_percent,extra_discount,
    total,paid,due,payment_method,report_delivery_date,report_delivery_time,status
  ) VALUES(
    v_uid,v_invoice_no,v_patient.id,0,0,COALESCE(p_discount_percent,0),
    COALESCE(p_extra_discount,0),0,COALESCE(p_paid,0),0,
    COALESCE(p_payment_method,'cash'),p_report_delivery_date,p_report_delivery_time,'open'
  ) RETURNING id INTO v_invoice_id;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items) LOOP
    v_test_id := NULLIF(v_item->>'test_id','')::uuid;
    v_qty := GREATEST(1,LEAST(99,COALESCE((v_item->>'quantity')::integer,1)));
    SELECT name,code,category,service_type,department,price
      INTO v_name,v_code,v_category,v_service_type,v_department,v_rate
      FROM public.test_catalog
      WHERE id=v_test_id AND active=true;
    IF NOT FOUND THEN RAISE EXCEPTION 'A selected test is unavailable. Refresh the catalog and try again.'; END IF;
    INSERT INTO public.invoice_items(
      user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount
    ) VALUES(
      v_uid,v_invoice_id,v_test_id,v_name,v_code,v_category,v_service_type,v_department,v_qty,v_rate,v_qty*v_rate
    );
  END LOOP;

  SELECT COALESCE(SUM((GREATEST(1,LEAST(99,COALESCE((value->>'quantity')::integer,1))) * tc.price)),0) INTO v_subtotal
    FROM jsonb_array_elements(p_items) value
    JOIN public.test_catalog tc ON tc.id=NULLIF(value->>'test_id','')::uuid AND tc.active=true;
  v_discount := ROUND((v_subtotal*COALESCE(p_discount_percent,0)/100+
    COALESCE(p_extra_discount,0))::numeric,2);
  IF v_discount>v_subtotal THEN RAISE EXCEPTION 'Total discount cannot exceed subtotal'; END IF;
  v_total := v_subtotal-v_discount;
  IF COALESCE(p_paid,0)>v_total THEN RAISE EXCEPTION 'Paid amount cannot exceed invoice total'; END IF;
  v_due := v_total-COALESCE(p_paid,0);

  UPDATE public.invoices SET subtotal=v_subtotal,discount=v_discount,total=v_total,due=v_due,
    status=CASE WHEN v_due=0 THEN 'paid' WHEN COALESCE(p_paid,0)>0 THEN 'partial' ELSE 'open' END
    WHERE id=v_invoice_id AND user_id=v_uid;

  RETURN jsonb_build_object(
    'invoice_id',v_invoice_id,'invoice_no',v_invoice_no,'patient_id',v_patient.id,
    'patient_no',v_patient.patient_no,'subtotal',v_subtotal,'discount',v_discount,
    'discount_percent',COALESCE(p_discount_percent,0),'extra_discount',COALESCE(p_extra_discount,0),
    'total',v_total,'paid',COALESCE(p_paid,0),'due',v_due,'date_of_birth',v_patient.date_of_birth,
    'report_delivery_date',p_report_delivery_date,'report_delivery_time',p_report_delivery_time
  );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.create_lab_invoice_for_existing_patient_v1(
  uuid,numeric,numeric,numeric,text,jsonb,date,time without time zone
) TO authenticated;


revoke all on function public.create_lab_invoice_for_existing_patient_v1(uuid,numeric,numeric,numeric,text,jsonb,date,time without time zone) from public, anon;
grant execute on function public.create_lab_invoice_for_existing_patient_v1(uuid,numeric,numeric,numeric,text,jsonb,date,time without time zone) to authenticated;

commit;
