-- Permit approved invoice creators to read shared catalog rows used by invoice RPC.
drop policy if exists catalog_select_own on public.test_catalog;
create policy catalog_select_own
on public.test_catalog
for select
to authenticated
using (
  public.lab_is_approved()
  and (
    public.lab_has_permission('catalog.view')
    or public.lab_has_permission('invoice.create')
  )
);

-- Shared-clinic fix: create a NEW invoice for an approved shared-clinic patient.
-- New invoice/items remain owned by auth.uid(); prior records are untouched.
-- This function never updates/deletes the patient, prior invoices, invoice items, or reports.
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
SECURITY INVOKER
SET search_path TO 'public'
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

  SELECT COALESCE(SUM(amount),0) INTO v_subtotal
    FROM public.invoice_items WHERE invoice_id=v_invoice_id AND user_id=v_uid;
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
