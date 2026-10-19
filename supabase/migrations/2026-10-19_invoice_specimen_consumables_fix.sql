-- Invoice-level specimen consumables:
-- * Syringe: once per invoice containing a blood-department item OR RBS.
-- * EDTA Tube: once per invoice containing CBC (including invoice_only CBC catalog items).
-- * Urine Pot: once per invoice containing Urine R/E.
-- Pure urine invoices do not consume a syringe. No historical invoices are backfilled.
begin;

create or replace function public.sync_invoice_syringe_stock()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  v_item_id uuid;
  v_invoice_id uuid;
  v_uid uuid;
  v_reagent record;
  v_need numeric(14,3);
  v_active numeric(14,3);
  v_anchor_id uuid;
  v_batch record;
  v_consumption record;
  v_left numeric(14,3);
  v_take numeric(14,3);
  v_item_match text;
begin
  v_item_id := case when tg_op='DELETE' then old.id else new.id end;
  v_invoice_id := case when tg_op='DELETE' then old.invoice_id else new.invoice_id end;
  v_uid := case when tg_op='DELETE' then old.user_id else new.user_id end;

  -- Reconcile each automatic specimen consumable independently and only when
  -- the current active total does not match the invoice's required quantity.
  for v_reagent in
    select r.id as reagent_id, r.name, r.unit
    from public.reagents r
    where r.user_id=v_uid and r.active
      and lower(trim(r.name)) in ('syringe','edta tube','urine pot')
  loop
    v_need := case
      when lower(trim(v_reagent.name))='syringe' and exists (
        select 1 from public.invoice_items ii
        where ii.invoice_id=v_invoice_id and ii.user_id=v_uid and coalesce(ii.quantity,0)>0
          and (
            lower(trim(coalesce(ii.department,'')))='blood'
            or lower(trim(coalesce(ii.item_name,''))) ~ '(^|[^a-z])rbs([^a-z]|$)'
            or lower(trim(coalesce(ii.item_code,'')))='rbs'
          )
      ) then 1
      when lower(trim(v_reagent.name))='edta tube' and exists (
        select 1 from public.invoice_items ii
        where ii.invoice_id=v_invoice_id and ii.user_id=v_uid and coalesce(ii.quantity,0)>0
          and (
            lower(trim(coalesce(ii.item_name,''))) like '%cbc%'
            or lower(trim(coalesce(ii.item_name,''))) like '%complete blood count%'
            or lower(trim(coalesce(ii.item_code,''))) in ('cbc','01','001')
          )
      ) then 1
      when lower(trim(v_reagent.name))='urine pot' and exists (
        select 1 from public.invoice_items ii
        where ii.invoice_id=v_invoice_id and ii.user_id=v_uid and coalesce(ii.quantity,0)>0
          and (
            lower(trim(coalesce(ii.item_name,''))) like '%urine r/e%'
            or lower(trim(coalesce(ii.item_name,''))) like '%urine re%'
            or lower(trim(coalesce(ii.item_name,''))) like '%urine routine%'
            or lower(trim(coalesce(ii.item_name,''))) like '%urine examination%'
            or lower(trim(coalesce(ii.item_code,''))) in ('urine-re','urine-r/e')
          )
      ) then 1
      else 0
    end;

    select coalesce(sum(c.quantity),0) into v_active
    from public.reagent_invoice_consumptions c
    join public.invoice_items ii on ii.id=c.invoice_item_id
    where c.user_id=v_uid and c.reagent_id=v_reagent.reagent_id and c.active
      and ii.invoice_id=v_invoice_id and ii.user_id=v_uid;

    if v_active=v_need then
      continue;
    end if;

    -- Reverse only this reagent's active invoice-scoped deductions.
    for v_consumption in
      select c.id,c.reagent_id,c.batch_id,c.quantity,c.unit,c.invoice_item_id
      from public.reagent_invoice_consumptions c
      join public.invoice_items ii on ii.id=c.invoice_item_id
      where c.user_id=v_uid and c.reagent_id=v_reagent.reagent_id and c.active
        and ii.invoice_id=v_invoice_id and ii.user_id=v_uid
      for update of c
    loop
      if v_consumption.batch_id is not null then
        update public.reagent_batches
        set quantity_remaining=least(quantity_received,quantity_remaining+v_consumption.quantity)
        where id=v_consumption.batch_id and user_id=v_uid;
      end if;
      insert into public.reagent_stock_movements(
        user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,
        reference_table,reference_id,note,created_by
      ) values(v_uid,v_consumption.reagent_id,v_consumption.batch_id,'reversal',
        v_consumption.quantity,v_consumption.unit,'invoice_items',
        v_consumption.invoice_item_id::text,
        'Reversed automatic invoice specimen consumable during reconciliation.',auth.uid());
      update public.reagent_invoice_consumptions
      set active=false,reversed_at=now(),
          reversal_note='Invoice-level specimen consumable reconciled.'
      where id=v_consumption.id;
    end loop;

    if v_need=0 then
      continue;
    end if;

    -- Anchor each consumable to a relevant invoice line for auditability.
    select ii.id into v_anchor_id
    from public.invoice_items ii
    where ii.invoice_id=v_invoice_id and ii.user_id=v_uid and coalesce(ii.quantity,0)>0
      and case
        when lower(trim(v_reagent.name))='syringe' then
          lower(trim(coalesce(ii.department,'')))='blood'
          or lower(trim(coalesce(ii.item_name,''))) ~ '(^|[^a-z])rbs([^a-z]|$)'
          or lower(trim(coalesce(ii.item_code,'')))='rbs'
        when lower(trim(v_reagent.name))='edta tube' then
          lower(trim(coalesce(ii.item_name,''))) like '%cbc%'
          or lower(trim(coalesce(ii.item_name,''))) like '%complete blood count%'
          or lower(trim(coalesce(ii.item_code,''))) in ('cbc','01','001')
        when lower(trim(v_reagent.name))='urine pot' then
          lower(trim(coalesce(ii.item_name,''))) like '%urine r/e%'
          or lower(trim(coalesce(ii.item_name,''))) like '%urine re%'
          or lower(trim(coalesce(ii.item_name,''))) like '%urine routine%'
          or lower(trim(coalesce(ii.item_name,''))) like '%urine examination%'
          or lower(trim(coalesce(ii.item_code,''))) in ('urine-re','urine-r/e')
        else false
      end
    order by ii.created_at,ii.id
    limit 1;

    if v_anchor_id is null then
      continue;
    end if;

    v_left:=1;
    for v_batch in
      select b.id,b.quantity_remaining
      from public.reagent_batches b
      where b.user_id=v_uid and b.reagent_id=v_reagent.reagent_id
        and b.quantity_remaining>0
        and (b.expiry_date is null or b.expiry_date>=current_date)
      order by b.expiry_date nulls last,b.received_date,b.created_at
      for update
    loop
      exit when v_left<=0;
      v_take:=least(v_batch.quantity_remaining,v_left);
      update public.reagent_batches
      set quantity_remaining=quantity_remaining-v_take
      where id=v_batch.id;
      insert into public.reagent_invoice_consumptions(
        user_id,invoice_item_id,reagent_id,batch_id,quantity,unit
      ) values(v_uid,v_anchor_id,v_reagent.reagent_id,v_batch.id,v_take,v_reagent.unit);
      insert into public.reagent_stock_movements(
        user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,
        reference_table,reference_id,note,created_by
      ) values(v_uid,v_reagent.reagent_id,v_batch.id,'consumption',-v_take,
        v_reagent.unit,'invoice_items',v_anchor_id::text,
        'Automatic invoice-level specimen consumable: '||v_reagent.name||' (one per invoice).',auth.uid());
      v_left:=v_left-v_take;
    end loop;

    if v_left>0 then
      insert into public.reagent_invoice_consumptions(
        user_id,invoice_item_id,reagent_id,batch_id,quantity,unit
      ) values(v_uid,v_anchor_id,v_reagent.reagent_id,null,v_left,v_reagent.unit);
      insert into public.reagent_stock_movements(
        user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,
        reference_table,reference_id,note,created_by
      ) values(v_uid,v_reagent.reagent_id,null,'consumption',-v_left,
        v_reagent.unit,'invoice_items',v_anchor_id::text,
        'LOW STOCK: shortage of '||v_left||' unit(s) for automatic invoice-level '||v_reagent.name||'.',auth.uid());
    end if;
  end loop;

  return case when tg_op='DELETE' then old else new end;
end;
$$;

drop trigger if exists trg_invoice_syringe_stock on public.invoice_items;
create trigger trg_invoice_syringe_stock
after insert or update or delete on public.invoice_items
for each row execute function public.sync_invoice_syringe_stock();

comment on function public.sync_invoice_syringe_stock() is
  'Invoice-level consumables: one Syringe per blood test/RBS invoice, one EDTA Tube per CBC invoice, and one Urine Pot per Urine R/E invoice; urine-only does not use a syringe.';

commit;
