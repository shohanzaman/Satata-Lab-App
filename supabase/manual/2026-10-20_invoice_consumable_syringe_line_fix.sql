-- Satata Lab App: ensure automatically selected Syringe is saved as an invoice line.
-- Apply this SQL manually to the intended Supabase project after reviewing it.
-- This only replaces the existing RPC function; it does not change stock triggers or existing records.
-- Idempotent for invoice lines: each selected consumable code is inserted at most once per invoice.

begin;

create or replace function public.add_selected_invoice_consumables(
  p_invoice_id uuid,
  p_codes text[],
  p_paid numeric,
  p_discount_percent numeric,
  p_extra_discount numeric
) returns jsonb
language plpgsql security definer set search_path=public
as $$
declare
  v_uid uuid:=auth.uid();
  v_invoice public.invoices%rowtype;
  v_subtotal numeric(12,2);
  v_discount_base numeric(12,2);
  v_discount numeric(12,2);
  v_total numeric(12,2);
  v_paid numeric(12,2);
  v_pct numeric(5,2):=coalesce(p_discount_percent,0);
  v_extra numeric(12,2):=coalesce(p_extra_discount,0);
  v_due numeric(12,2);
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if v_pct<0 or v_pct>100 or v_extra<0 or coalesce(p_paid,0)<0 then
    raise exception 'Discount and payment values must be non-negative and percentage must not exceed 100';
  end if;

  select * into v_invoice
  from public.invoices
  where id=p_invoice_id and user_id=v_uid
  for update;
  if not found then raise exception 'Invoice not found or access denied'; end if;

  if coalesce(array_length(p_codes,1),0)>0 then
    insert into public.invoice_items(
      user_id,invoice_id,test_id,item_name,item_code,category,service_type,
      department,quantity,rate,amount
    )
    select v_uid,p_invoice_id,null,x.item_name,x.item_code,'Consumables',
           'invoice_only',x.department,1,x.rate,x.rate
    from (values
      ('CON-EDTA','EDTA Tube','blood',10::numeric),
      ('CON-RED','RED Tube','blood',5::numeric),
      ('CON-ESR','ESR Tube','blood',10::numeric),
      ('CON-SYRINGE','Syringe','blood',5::numeric),
      ('CON-URINE-POT','Urine Pot','urine',10::numeric)
    ) as x(item_code,item_name,department,rate)
    where x.item_code=any(p_codes)
      and not exists(
        select 1 from public.invoice_items ii
        where ii.invoice_id=p_invoice_id
          and ii.user_id=v_uid
          and ii.item_code=x.item_code
          and ii.category='Consumables'
      );
  end if;

  select coalesce(sum(amount),0) into v_subtotal
  from public.invoice_items
  where invoice_id=p_invoice_id and user_id=v_uid;

  select coalesce(sum(amount),0) into v_discount_base
  from public.invoice_items
  where invoice_id=p_invoice_id and user_id=v_uid
    and coalesce(category,'')<>'Consumables';

  -- Existing business rule: discount applies to tests/services, not consumables.
  v_discount:=least(v_discount_base,round((v_discount_base*v_pct/100+v_extra)::numeric,2));
  v_total:=greatest(0,v_subtotal-v_discount);
  v_paid:=greatest(0,coalesce(p_paid,v_invoice.paid,0));
  if v_paid>v_total then
    raise exception 'Paid amount cannot exceed invoice total after consumables';
  end if;
  v_due:=greatest(0,v_total-v_paid);

  update public.invoices
  set subtotal=v_subtotal,discount=v_discount,discount_percent=v_pct,
      extra_discount=v_extra,total=v_total,paid=v_paid,due=v_due,
      status=case when v_due=0 then 'paid' when v_paid>0 then 'partial' else 'open' end
  where id=p_invoice_id and user_id=v_uid;

  return jsonb_build_object(
    'invoice_id',p_invoice_id,'subtotal',v_subtotal,'discount',v_discount,
    'discount_percent',v_pct,'extra_discount',v_extra,'total',v_total,
    'paid',v_paid,'due',v_due
  );
end;
$$;

revoke all on function public.add_selected_invoice_consumables(uuid,text[],numeric,numeric,numeric) from public,anon;
grant execute on function public.add_selected_invoice_consumables(uuid,text[],numeric,numeric,numeric) to authenticated;

commit;
