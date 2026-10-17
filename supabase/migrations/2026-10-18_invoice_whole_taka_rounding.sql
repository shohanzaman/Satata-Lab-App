-- Whole-taka invoice accounting; every invoice includes one non-discountable ৳5 syringe. EDTA/RED/ESR/urine-pot are not auto-added.
-- Apply ONLY to new/updated invoice operations after this migration.
-- Existing invoice rows and payment/discout history are not backfilled or rewritten.
-- Rounding policy: round subtotal to whole BDT; round combined percentage + extra
-- discount once; total = subtotal - discount; due = total - paid.
-- CREATE OR REPLACE preserves the existing function signatures and grants.

CREATE OR REPLACE FUNCTION public.create_lab_invoice_v2(
 p_patient_name text,
 p_age text DEFAULT NULL::text,
 p_gender text DEFAULT NULL::text,
 p_phone text DEFAULT NULL::text,
 p_address text DEFAULT NULL::text,
 p_doctor_id uuid DEFAULT NULL::uuid,
 p_referrer_id uuid DEFAULT NULL::uuid,
 p_notes text DEFAULT NULL::text,
 p_discount_percent numeric DEFAULT 0,
 p_extra_discount numeric DEFAULT 0,
 p_paid numeric DEFAULT 0,
 p_payment_method text DEFAULT 'cash'::text,
 p_items jsonb DEFAULT '[]'::jsonb,
 p_date_of_birth date DEFAULT NULL::date,
 p_report_delivery_date date DEFAULT NULL::date,
 p_report_delivery_time time without time zone DEFAULT NULL::time without time zone
)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
 v_uid uuid := auth.uid();
 v_patient_id uuid;
 v_invoice_id uuid;
 v_patient_no text;
 v_invoice_no text;
 v_subtotal numeric(12,2) := 0;
 v_test_subtotal numeric(12,2) := 0;
 v_discount numeric(12,2) := 0;
 v_total numeric(12,2) := 0;
 v_due numeric(12,2) := 0;
 v_paid numeric(12,2) := greatest(0, round(coalesce(p_paid,0)));
 v_pct numeric(5,2) := coalesce(p_discount_percent,0);
 v_extra numeric(12,2) := greatest(0, round(coalesce(p_extra_discount,0)));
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
 IF nullif(trim(p_patient_name),'') IS NULL THEN RAISE EXCEPTION 'Patient name is required'; END IF;
 IF p_date_of_birth IS NOT NULL AND p_date_of_birth > current_date THEN RAISE EXCEPTION 'Date of birth cannot be in the future'; END IF;
 IF v_pct < 0 OR v_pct > 100 THEN RAISE EXCEPTION 'Discount percentage must be between 0 and 100'; END IF;
 IF coalesce(p_extra_discount,0) < 0 OR coalesce(p_paid,0) < 0 THEN RAISE EXCEPTION 'Extra discount and paid amount must be non-negative'; END IF;
 IF jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items)=0 THEN RAISE EXCEPTION 'Select at least one test or service'; END IF;

 v_patient_no := 'P-'||to_char(now(),'YYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
 v_invoice_no := 'INV-'||to_char(now(),'YYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));

 INSERT INTO public.patients(user_id,patient_no,patient_name,age,gender,phone,address,doctor_id,referrer_id,notes,date_of_birth)
 VALUES(v_uid,v_patient_no,trim(p_patient_name),nullif(trim(coalesce(p_age,'')),''),nullif(trim(coalesce(p_gender,'')),''),nullif(trim(coalesce(p_phone,'')),''),nullif(trim(coalesce(p_address,'')),''),p_doctor_id,p_referrer_id,nullif(trim(coalesce(p_notes,'')),''),p_date_of_birth)
 RETURNING id INTO v_patient_id;

 INSERT INTO public.invoices(user_id,invoice_no,patient_id,subtotal,discount,discount_percent,extra_discount,total,paid,due,payment_method,report_delivery_date,report_delivery_time,status)
 VALUES(v_uid,v_invoice_no,v_patient_id,0,0,v_pct,v_extra,0,v_paid,0,coalesce(p_payment_method,'cash'),p_report_delivery_date,p_report_delivery_time,'open')
 RETURNING id INTO v_invoice_id;

 FOR v_item IN SELECT value FROM jsonb_array_elements(p_items) LOOP
   v_test_id := nullif(v_item->>'test_id','')::uuid;
   v_qty := greatest(1,least(99,coalesce((v_item->>'quantity')::integer,1)));
   SELECT name,code,category,service_type,department,price
     INTO v_name,v_code,v_category,v_service_type,v_department,v_rate
     FROM public.test_catalog
    WHERE id=v_test_id AND user_id=v_uid AND active=true;
   IF NOT FOUND THEN RAISE EXCEPTION 'A selected test is unavailable. Refresh the catalog and try again.'; END IF;
   INSERT INTO public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
   VALUES(v_uid,v_invoice_id,v_test_id,v_name,v_code,v_category,v_service_type,v_department,v_qty,v_rate,v_qty*v_rate);
 END LOOP;

 INSERT INTO public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
 VALUES(v_uid,v_invoice_id,NULL,'Syringe','CON-SYRINGE','Consumables','invoice_only','blood',1,5,5);

 SELECT round(coalesce(sum(amount),0)) INTO v_subtotal
   FROM public.invoice_items WHERE invoice_id=v_invoice_id AND user_id=v_uid;
 SELECT round(coalesce(sum(amount),0)) INTO v_test_subtotal
   FROM public.invoice_items WHERE invoice_id=v_invoice_id AND user_id=v_uid AND item_code<>'CON-SYRINGE';
 v_discount := least(v_test_subtotal,round(v_test_subtotal*v_pct/100+v_extra));
 IF v_paid > v_subtotal-v_discount THEN RAISE EXCEPTION 'Paid amount cannot exceed invoice total'; END IF;
 v_total := greatest(0,v_subtotal-v_discount);
 v_due := greatest(0,v_total-v_paid);

 UPDATE public.invoices
    SET subtotal=v_subtotal,discount=v_discount,discount_percent=v_pct,extra_discount=v_extra,
        total=v_total,paid=v_paid,due=v_due,
        status=CASE WHEN v_due=0 THEN 'paid' WHEN v_paid>0 THEN 'partial' ELSE 'open' END
  WHERE id=v_invoice_id AND user_id=v_uid;

 RETURN jsonb_build_object('invoice_id',v_invoice_id,'invoice_no',v_invoice_no,'patient_id',v_patient_id,'patient_no',v_patient_no,
   'subtotal',v_subtotal,'discount',v_discount,'discount_percent',v_pct,'extra_discount',v_extra,
   'total',v_total,'paid',v_paid,'due',v_due,'date_of_birth',p_date_of_birth,
   'report_delivery_date',p_report_delivery_date,'report_delivery_time',p_report_delivery_time);
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_lab_invoice_for_existing_patient_v1(
 p_patient_id uuid,
 p_discount_percent numeric DEFAULT 0,
 p_extra_discount numeric DEFAULT 0,
 p_paid numeric DEFAULT 0,
 p_payment_method text DEFAULT 'cash'::text,
 p_items jsonb DEFAULT '[]'::jsonb,
 p_report_delivery_date date DEFAULT NULL::date,
 p_report_delivery_time time without time zone DEFAULT NULL::time without time zone
)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
 v_uid uuid := auth.uid();
 v_patient public.patients%ROWTYPE;
 v_invoice_id uuid;
 v_invoice_no text;
 v_subtotal numeric(12,2) := 0;
 v_test_subtotal numeric(12,2) := 0;
 v_discount numeric(12,2) := 0;
 v_total numeric(12,2) := 0;
 v_due numeric(12,2) := 0;
 v_paid numeric(12,2) := greatest(0,round(coalesce(p_paid,0)));
 v_pct numeric(5,2) := coalesce(p_discount_percent,0);
 v_extra numeric(12,2) := greatest(0,round(coalesce(p_extra_discount,0)));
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
 SELECT * INTO v_patient FROM public.patients WHERE id=p_patient_id AND user_id=v_uid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Existing patient was not found in this account'; END IF;
 IF v_pct<0 OR v_pct>100 THEN RAISE EXCEPTION 'Discount percentage must be between 0 and 100'; END IF;
 IF coalesce(p_extra_discount,0)<0 OR coalesce(p_paid,0)<0 THEN RAISE EXCEPTION 'Extra discount and paid amount must be non-negative'; END IF;
 IF jsonb_typeof(p_items)<>'array' OR jsonb_array_length(p_items)=0 THEN RAISE EXCEPTION 'Select at least one test or service'; END IF;

 v_invoice_no := 'INV-'||to_char(now(),'YYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
 INSERT INTO public.invoices(user_id,invoice_no,patient_id,subtotal,discount,discount_percent,extra_discount,total,paid,due,payment_method,report_delivery_date,report_delivery_time,status)
 VALUES(v_uid,v_invoice_no,v_patient.id,0,0,v_pct,v_extra,0,v_paid,0,coalesce(p_payment_method,'cash'),p_report_delivery_date,p_report_delivery_time,'open')
 RETURNING id INTO v_invoice_id;

 FOR v_item IN SELECT value FROM jsonb_array_elements(p_items) LOOP
   v_test_id := nullif(v_item->>'test_id','')::uuid;
   v_qty := greatest(1,least(99,coalesce((v_item->>'quantity')::integer,1)));
   SELECT name,code,category,service_type,department,price
     INTO v_name,v_code,v_category,v_service_type,v_department,v_rate
     FROM public.test_catalog WHERE id=v_test_id AND user_id=v_uid AND active=true;
   IF NOT FOUND THEN RAISE EXCEPTION 'A selected test is unavailable. Refresh the catalog and try again.'; END IF;
   INSERT INTO public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
   VALUES(v_uid,v_invoice_id,v_test_id,v_name,v_code,v_category,v_service_type,v_department,v_qty,v_rate,v_qty*v_rate);
 END LOOP;

 INSERT INTO public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
 VALUES(v_uid,v_invoice_id,NULL,'Syringe','CON-SYRINGE','Consumables','invoice_only','blood',1,5,5);

 SELECT round(coalesce(sum(amount),0)) INTO v_subtotal
   FROM public.invoice_items WHERE invoice_id=v_invoice_id AND user_id=v_uid;
 SELECT round(coalesce(sum(amount),0)) INTO v_test_subtotal
   FROM public.invoice_items WHERE invoice_id=v_invoice_id AND user_id=v_uid AND item_code<>'CON-SYRINGE';
 v_discount := least(v_test_subtotal,round(v_test_subtotal*v_pct/100+v_extra));
 IF v_paid > v_subtotal-v_discount THEN RAISE EXCEPTION 'Paid amount cannot exceed invoice total'; END IF;
 v_total := greatest(0,v_subtotal-v_discount);
 v_due := greatest(0,v_total-v_paid);

 UPDATE public.invoices SET subtotal=v_subtotal,discount=v_discount,discount_percent=v_pct,extra_discount=v_extra,
   total=v_total,paid=v_paid,due=v_due,
   status=CASE WHEN v_due=0 THEN 'paid' WHEN v_paid>0 THEN 'partial' ELSE 'open' END
 WHERE id=v_invoice_id AND user_id=v_uid;

 RETURN jsonb_build_object('invoice_id',v_invoice_id,'invoice_no',v_invoice_no,'patient_id',v_patient.id,
   'patient_no',v_patient.patient_no,'subtotal',v_subtotal,'discount',v_discount,'discount_percent',v_pct,
   'extra_discount',v_extra,'total',v_total,'paid',v_paid,'due',v_due,'date_of_birth',v_patient.date_of_birth,
   'report_delivery_date',p_report_delivery_date,'report_delivery_time',p_report_delivery_time);
END;
$function$;

CREATE OR REPLACE FUNCTION public.add_selected_invoice_consumables(
 p_invoice_id uuid,p_codes text[],p_paid numeric,p_discount_percent numeric,p_extra_discount numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
 v_uid uuid := auth.uid();
 v_invoice public.invoices%ROWTYPE;
 v_subtotal numeric(12,2);
 v_test_subtotal numeric(12,2);
 v_discount numeric(12,2);
 v_total numeric(12,2);
 v_paid numeric(12,2) := greatest(0,round(coalesce(p_paid,0)));
 v_pct numeric(5,2) := coalesce(p_discount_percent,0);
 v_extra numeric(12,2) := greatest(0,round(coalesce(p_extra_discount,0)));
 v_due numeric(12,2);
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF v_pct<0 OR v_pct>100 OR coalesce(p_extra_discount,0)<0 OR coalesce(p_paid,0)<0 THEN
   RAISE EXCEPTION 'Discount and payment values must be non-negative and percentage must not exceed 100';
 END IF;
 SELECT * INTO v_invoice FROM public.invoices WHERE id=p_invoice_id AND user_id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invoice not found or access denied'; END IF;

 IF coalesce(array_length(p_codes,1),0)>0 THEN
   INSERT INTO public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
   SELECT v_uid,p_invoice_id,NULL,'Syringe','CON-SYRINGE','Consumables','invoice_only','blood',1,5,5
   WHERE 'CON-SYRINGE'=ANY(p_codes)
     AND NOT EXISTS(SELECT 1 FROM public.invoice_items ii WHERE ii.invoice_id=p_invoice_id AND ii.user_id=v_uid AND ii.item_code='CON-SYRINGE' AND ii.category='Consumables');
 END IF;

 SELECT round(coalesce(sum(amount),0)) INTO v_subtotal
 FROM public.invoice_items WHERE invoice_id=p_invoice_id AND user_id=v_uid;
 SELECT round(coalesce(sum(amount),0)) INTO v_test_subtotal
 FROM public.invoice_items WHERE invoice_id=p_invoice_id AND user_id=v_uid AND item_code<>'CON-SYRINGE';
 v_discount := least(v_test_subtotal,round(v_test_subtotal*v_pct/100+v_extra));
 IF v_discount>v_subtotal THEN RAISE EXCEPTION 'Discount cannot exceed invoice subtotal'; END IF;
 v_total := greatest(0,v_subtotal-v_discount);
 IF v_paid>v_total THEN RAISE EXCEPTION 'Paid amount cannot exceed invoice total after consumables'; END IF;
 v_due := greatest(0,v_total-v_paid);

 UPDATE public.invoices SET subtotal=v_subtotal,discount=v_discount,discount_percent=v_pct,extra_discount=v_extra,
   total=v_total,paid=v_paid,due=v_due,
   status=CASE WHEN v_due=0 THEN 'paid' WHEN v_paid>0 THEN 'partial' ELSE 'open' END
 WHERE id=p_invoice_id AND user_id=v_uid;

 RETURN jsonb_build_object('invoice_id',p_invoice_id,'subtotal',v_subtotal,'discount',v_discount,
   'discount_percent',v_pct,'extra_discount',v_extra,'total',v_total,'paid',v_paid,'due',v_due);
END;
$function$;

CREATE OR REPLACE FUNCTION public.collect_invoice_due(
 p_invoice_id uuid,p_amount numeric,p_payment_method text DEFAULT 'cash'::text,
 p_reference text DEFAULT NULL::text,p_notes text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
 v_uid uuid := auth.uid();
 v_invoice public.invoices%ROWTYPE;
 v_payment_id uuid;
 v_amount numeric(12,2) := round(coalesce(p_amount,0));
 v_new_paid numeric(12,2);
 v_new_due numeric(12,2);
 v_method text := lower(coalesce(nullif(trim(p_payment_method),''),'cash'));
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF p_amount IS NULL OR v_amount<=0 THEN RAISE EXCEPTION 'Payment amount must be greater than zero'; END IF;
 IF v_method NOT IN ('cash','mobile_banking','card','bank_transfer','other') THEN RAISE EXCEPTION 'Invalid payment method'; END IF;
 SELECT * INTO v_invoice FROM public.invoices WHERE id=p_invoice_id AND user_id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invoice not found or access denied'; END IF;
 IF coalesce(v_invoice.status,'')='cancelled' THEN RAISE EXCEPTION 'Cannot collect payment for a cancelled invoice'; END IF;
 IF coalesce(v_invoice.due,0)<=0 THEN RAISE EXCEPTION 'This invoice has no outstanding due'; END IF;
 IF v_amount>v_invoice.due THEN RAISE EXCEPTION 'Payment cannot exceed outstanding due'; END IF;

 v_new_paid := round(coalesce(v_invoice.paid,0))+v_amount;
 v_new_due := greatest(0,round(coalesce(v_invoice.due,0))-v_amount);

 INSERT INTO public.invoice_payments(user_id,invoice_id,amount,payment_method,payer_responsibility,reference,notes,received_by)
 VALUES(v_uid,v_invoice.id,v_amount,v_method,
   CASE WHEN v_invoice.payer_responsibility='referrer' THEN 'referrer' ELSE 'patient' END,
   nullif(trim(coalesce(p_reference,'')),''),nullif(trim(coalesce(p_notes,'')),''),v_uid)
 RETURNING id INTO v_payment_id;

 UPDATE public.invoices SET paid=v_new_paid,due=v_new_due,payment_method=v_method,
   status=CASE WHEN v_new_due=0 THEN 'paid' WHEN v_new_paid>0 THEN 'partial' ELSE 'open' END
 WHERE id=v_invoice.id AND user_id=v_uid;

 INSERT INTO public.audit_logs(user_id,action,table_name,record_id,details)
 VALUES(v_uid,'invoice_due_payment_collected','invoices',v_invoice.id::text,
   jsonb_build_object('payment_id',v_payment_id,'invoice_no',v_invoice.invoice_no,'amount',v_amount,
     'payment_method',v_method,'payer_responsibility',coalesce(v_invoice.payer_responsibility,'patient'),'remaining_due',v_new_due));

 RETURN jsonb_build_object('payment_id',v_payment_id,'invoice_id',v_invoice.id,'invoice_no',v_invoice.invoice_no,
   'total',round(coalesce(v_invoice.total,0)),'paid',v_new_paid,'due',v_new_due,
   'status',CASE WHEN v_new_due=0 THEN 'paid' WHEN v_new_paid>0 THEN 'partial' ELSE 'open' END,
   'payer_responsibility',coalesce(v_invoice.payer_responsibility,'patient'));
END;
$function$;

CREATE OR REPLACE FUNCTION public.collect_invoice_due_with_discount(
 p_invoice_id uuid,p_payment_amount numeric,p_discount_amount numeric DEFAULT 0,
 p_discount_reason text DEFAULT NULL::text,p_payment_method text DEFAULT 'cash'::text,
 p_reference text DEFAULT NULL::text,p_notes text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
 v_uid uuid := auth.uid();
 v_invoice public.invoices%ROWTYPE;
 v_payment_id uuid;
 v_discount_id uuid;
 v_payment numeric(12,2) := round(coalesce(p_payment_amount,0));
 v_discount numeric(12,2) := round(coalesce(p_discount_amount,0));
 v_new_paid numeric(12,2);
 v_new_due numeric(12,2);
 v_method text := lower(coalesce(nullif(trim(coalesce(p_payment_method,'')),''),'cash'));
 v_reason text := nullif(trim(coalesce(p_discount_reason,'')),'');
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF NOT public.lab_is_admin() THEN RAISE EXCEPTION 'Only an administrator can apply an extra due discount'; END IF;
 IF p_payment_amount IS NULL OR v_payment<0 THEN RAISE EXCEPTION 'Payment amount cannot be negative'; END IF;
 IF p_discount_amount IS NULL OR v_discount<0 THEN RAISE EXCEPTION 'Discount amount cannot be negative'; END IF;
 IF v_payment=0 AND v_discount=0 THEN RAISE EXCEPTION 'Enter a payment or extra discount'; END IF;
 IF v_method NOT IN ('cash','mobile_banking','card','bank_transfer','other') THEN RAISE EXCEPTION 'Invalid payment method'; END IF;
 IF v_discount>0 AND v_reason IS NULL THEN RAISE EXCEPTION 'Discount reason is required'; END IF;

 SELECT * INTO v_invoice FROM public.invoices WHERE id=p_invoice_id AND user_id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invoice not found or access denied'; END IF;
 IF coalesce(v_invoice.status,'')='cancelled' THEN RAISE EXCEPTION 'Cannot collect payment for a cancelled invoice'; END IF;
 IF coalesce(v_invoice.due,0)<=0 THEN RAISE EXCEPTION 'This invoice has no outstanding due'; END IF;
 IF v_payment+v_discount>v_invoice.due THEN RAISE EXCEPTION 'Payment plus discount cannot exceed outstanding due'; END IF;

 v_new_paid := round(coalesce(v_invoice.paid,0))+v_payment;
 v_new_due := greatest(0,round(coalesce(v_invoice.due,0))-v_payment-v_discount);

 IF v_discount>0 THEN
   INSERT INTO public.invoice_due_discounts(user_id,invoice_id,amount,reason,notes,approved_by)
   VALUES(v_uid,v_invoice.id,v_discount,v_reason,nullif(trim(coalesce(p_notes,'')),''),v_uid)
   RETURNING id INTO v_discount_id;
 END IF;
 IF v_payment>0 THEN
   INSERT INTO public.invoice_payments(user_id,invoice_id,amount,payment_method,payer_responsibility,reference,notes,received_by)
   VALUES(v_uid,v_invoice.id,v_payment,v_method,
     CASE WHEN v_invoice.payer_responsibility='referrer' THEN 'referrer' ELSE 'patient' END,
     nullif(trim(coalesce(p_reference,'')),''),nullif(trim(coalesce(p_notes,'')),''),v_uid)
   RETURNING id INTO v_payment_id;
 END IF;

 UPDATE public.invoices SET paid=v_new_paid,due=v_new_due,
   payment_method=CASE WHEN v_payment>0 THEN v_method ELSE payment_method END,
   status=CASE WHEN v_new_due=0 THEN 'paid' WHEN v_new_paid>0 THEN 'partial' ELSE 'open' END
 WHERE id=v_invoice.id AND user_id=v_uid;

 INSERT INTO public.audit_logs(user_id,action,table_name,record_id,details)
 VALUES(v_uid,'invoice_due_discount_and_payment','invoices',v_invoice.id::text,
   jsonb_build_object('invoice_no',v_invoice.invoice_no,'payment_id',v_payment_id,'payment_amount',v_payment,
     'discount_id',v_discount_id,'discount_amount',v_discount,'discount_reason',v_reason,
     'approved_by',v_uid,'previous_due',v_invoice.due,'remaining_due',v_new_due,
     'payer_responsibility',coalesce(v_invoice.payer_responsibility,'patient')));

 RETURN jsonb_build_object('invoice_id',v_invoice.id,'invoice_no',v_invoice.invoice_no,'payment_id',v_payment_id,
   'discount_id',v_discount_id,'total',round(coalesce(v_invoice.total,0)),'paid',v_new_paid,
   'payment_amount',v_payment,'discount_amount',v_discount,'due',v_new_due,
   'status',CASE WHEN v_new_due=0 THEN 'paid' WHEN v_new_paid>0 THEN 'partial' ELSE 'open' END,
   'payer_responsibility',coalesce(v_invoice.payer_responsibility,'patient'));
END;
$function$;

-- Safety check: no historical invoices are updated by this migration.
