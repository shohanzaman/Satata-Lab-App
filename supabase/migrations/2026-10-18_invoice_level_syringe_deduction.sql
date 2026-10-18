-- Enforce exactly one Syringe per invoice containing any billable blood-category lab test.
-- Safe to run once as a new migration. Does not delete invoices or stock history.
begin;

-- Syringe is invoice-scoped, not test/parameter-scoped. Disable old per-test recipes.
update public.reagent_test_recipes rr
set active=false,
    notes='Disabled: Syringe is consumed once per invoice, not once per test.'
from public.reagents r
where r.id=rr.reagent_id
  and r.user_id=rr.user_id
  and lower(trim(r.name))='syringe'
  and rr.active;

-- Keep the catalog trigger from recreating per-test Syringe recipes for new/edited blood tests.
create or replace function public.ensure_syringe_recipe_for_blood_test()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
begin
  if new.department='blood' and new.active then
    insert into public.reagents(user_id,name,department,unit,low_stock_threshold,active,notes)
    values(new.user_id,'Syringe','blood','piece',20,true,
      'Consumable stock item; one syringe per invoice containing a blood-category test.')
    on conflict(user_id,name) do update
      set active=true, low_stock_threshold=20,
          notes='Consumable stock item; one syringe per invoice containing a blood-category test.';

    update public.reagent_test_recipes rr
    set active=false,
        notes='Disabled: Syringe is consumed once per invoice, not once per test.'
    from public.reagents r
    where rr.user_id=new.user_id
      and rr.test_id=new.id
      and rr.reagent_id=r.id
      and r.user_id=new.user_id
      and lower(trim(r.name))='syringe';
  elsif new.department is distinct from 'blood' then
    update public.reagent_test_recipes rr
    set active=false,
        notes='Disabled: Syringe is consumed once per invoice, not once per test.'
    from public.reagents r
    where rr.user_id=new.user_id
      and rr.test_id=new.id
      and rr.reagent_id=r.id
      and r.user_id=new.user_id
      and lower(trim(r.name))='syringe';
  end if;
  return new;
end;
$$;

-- Replace invoice-item recipe deduction so Syringe can never be deducted per test line.
create or replace function public.sync_invoice_item_reagent_stock()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  v_item_id uuid;
  v_uid uuid;
  v_test_id uuid;
  v_quantity numeric;
  v_service_type text;
  v_recipe record;
  v_batch record;
  v_need numeric(14,3);
  v_take numeric(14,3);
  v_left numeric(14,3);
begin
  v_item_id := case when tg_op='DELETE' then old.id else new.id end;
  v_uid := case when tg_op='DELETE' then old.user_id else new.user_id end;

  if tg_op='UPDATE' and old.test_id is not distinct from new.test_id
     and old.quantity is not distinct from new.quantity
     and old.service_type is not distinct from new.service_type then
    return new;
  end if;

  -- Reverse previous non-Syringe recipe consumptions only.
  for v_recipe in
    select c.id,c.reagent_id,c.batch_id,c.quantity,c.unit
    from public.reagent_invoice_consumptions c
    join public.reagents r on r.id=c.reagent_id
    where c.user_id=v_uid
      and c.invoice_item_id=v_item_id
      and c.active
      and lower(trim(r.name))<>'syringe'
    for update of c
  loop
    if v_recipe.batch_id is not null then
      update public.reagent_batches
      set quantity_remaining=least(quantity_received,quantity_remaining+v_recipe.quantity)
      where id=v_recipe.batch_id and user_id=v_uid;
    end if;
    insert into public.reagent_stock_movements(
      user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,
      reference_table,reference_id,note,created_by
    )
    values(v_uid,v_recipe.reagent_id,v_recipe.batch_id,'reversal',v_recipe.quantity,
      v_recipe.unit,'invoice_items',v_item_id::text,
      'Reversed invoice-item reagent consumption ('||tg_op||').',auth.uid());
    update public.reagent_invoice_consumptions
    set active=false,reversed_at=now(),reversal_note='Invoice item '||lower(tg_op)
    where id=v_recipe.id;
  end loop;

  if tg_op='DELETE' then return old; end if;

  v_test_id:=new.test_id;
  v_quantity:=new.quantity;
  v_service_type:=new.service_type;
  if v_service_type<>'lab_test' or v_test_id is null
     or v_quantity is null or v_quantity<=0 then
    return new;
  end if;

  for v_recipe in
    select rr.reagent_id,rr.quantity_per_test,rg.name as reagent_name,rg.unit
    from public.reagent_test_recipes rr
    join public.reagents rg on rg.id=rr.reagent_id
    where rr.user_id=v_uid
      and rr.test_id=v_test_id
      and rr.active
      and rg.active
      and lower(trim(rg.name))<>'syringe'
    order by rr.id
  loop
    v_need:=v_recipe.quantity_per_test*v_quantity;
    v_left:=v_need;
    for v_batch in
      select b.id,b.quantity_remaining
      from public.reagent_batches b
      where b.user_id=v_uid
        and b.reagent_id=v_recipe.reagent_id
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
      ) values(v_uid,v_item_id,v_recipe.reagent_id,v_batch.id,v_take,v_recipe.unit);
      insert into public.reagent_stock_movements(
        user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,
        reference_table,reference_id,note,created_by
      ) values(v_uid,v_recipe.reagent_id,v_batch.id,'consumption',-v_take,v_recipe.unit,
        'invoice_items',v_item_id::text,'Invoice-time reagent deduction for test item.',auth.uid());
      v_left:=v_left-v_take;
    end loop;
    if v_left>0 then
      raise exception 'LOW STOCK: reagent "%" needs % more unit(s). Purchase stock or correct the test recipe before saving this invoice.',
        v_recipe.reagent_name,v_left;
    end if;
  end loop;
  return new;
end;
$$;

-- One invoice-level Syringe sync. Uses a billed blood test item as the auditable anchor.
-- If stock is short, available pieces are deducted and the shortage is logged without
-- taking a batch below zero, matching the manual consumables inventory behavior.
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
  v_reagent_id uuid;
  v_anchor_id uuid;
  v_batch record;
  v_consumption record;
  v_left numeric(14,3);
  v_take numeric(14,3);
  v_has_blood boolean;
  v_anchor_still_valid boolean;
  v_has_active_syringe boolean;
begin
  v_item_id:=case when tg_op='DELETE' then old.id else new.id end;
  v_invoice_id:=case when tg_op='DELETE' then old.invoice_id else new.invoice_id end;
  v_uid:=case when tg_op='DELETE' then old.user_id else new.user_id end;

  -- Does the invoice still contain a billable Blood-category lab test?
  select exists(
    select 1
    from public.invoice_items ii
    where ii.invoice_id=v_invoice_id
      and ii.user_id=v_uid
      and ii.service_type='lab_test'
      and ii.department='blood'
      and ii.quantity>0
  ) into v_has_blood;

  -- Preserve a correctly normalized single deduction. Legacy invoices may have
  -- several per-test Syringe rows; reconcile those instead of leaving duplicates active.
  select coalesce(sum(c.quantity),0)=1
         and count(distinct c.invoice_item_id)=1
  into v_has_active_syringe
  from public.reagent_invoice_consumptions c
  join public.reagents r on r.id=c.reagent_id and r.user_id=c.user_id
  join public.invoice_items ii on ii.id=c.invoice_item_id and ii.invoice_id=v_invoice_id
  where c.user_id=v_uid
    and c.active
    and lower(trim(r.name))='syringe'
    and ii.service_type='lab_test'
    and ii.department='blood';

  if v_has_blood and v_has_active_syringe then
    return case when tg_op='DELETE' then old else new end;
  end if;

  -- Reverse active Syringe rows anchored to any item still in this invoice, plus
  -- the row currently being deleted (which is no longer visible in invoice_items).
  for v_consumption in
    select c.id,c.reagent_id,c.batch_id,c.quantity,c.unit,c.invoice_item_id
    from public.reagent_invoice_consumptions c
    join public.reagents r on r.id=c.reagent_id and r.user_id=c.user_id
    where c.user_id=v_uid
      and c.active
      and lower(trim(r.name))='syringe'
      and (
        c.invoice_item_id=v_item_id
        or exists(
          select 1 from public.invoice_items ii
          where ii.id=c.invoice_item_id and ii.invoice_id=v_invoice_id and ii.user_id=v_uid
        )
      )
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
      v_consumption.invoice_item_id::text,'Reversed invoice-level Syringe deduction during reconciliation.',auth.uid());
    update public.reagent_invoice_consumptions
    set active=false,reversed_at=now(),
        reversal_note='Invoice-level Syringe deduction reconciled after invoice item change.'
    where id=v_consumption.id;
  end loop;

  if not v_has_blood then
    return case when tg_op='DELETE' then old else new end;
  end if;

  select id into v_reagent_id
  from public.reagents
  where user_id=v_uid and lower(trim(name))='syringe' and active
  order by created_at nulls first
  limit 1;

  if v_reagent_id is null then
    insert into public.reagents(user_id,name,department,unit,low_stock_threshold,active,notes)
    values(v_uid,'Syringe','blood','piece',20,true,
      'Consumable stock item; one syringe per invoice containing a blood-category test.')
    on conflict(user_id,name) do update set active=true
    returning id into v_reagent_id;
  end if;

  select ii.id into v_anchor_id
  from public.invoice_items ii
  where ii.invoice_id=v_invoice_id
    and ii.user_id=v_uid
    and ii.service_type='lab_test'
    and ii.department='blood'
    and ii.quantity>0
  order by ii.created_at,ii.id
  limit 1;

  if v_anchor_id is null then
    return case when tg_op='DELETE' then old else new end;
  end if;

  v_left:=1;
  for v_batch in
    select b.id,b.quantity_remaining
    from public.reagent_batches b
    where b.user_id=v_uid
      and b.reagent_id=v_reagent_id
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
    ) values(v_uid,v_anchor_id,v_reagent_id,v_batch.id,v_take,'piece');
    insert into public.reagent_stock_movements(
      user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,
      reference_table,reference_id,note,created_by
    ) values(v_uid,v_reagent_id,v_batch.id,'consumption',-v_take,'piece',
      'invoice_items',v_anchor_id::text,'Invoice-level Syringe: one piece per invoice with a blood test.',auth.uid());
    v_left:=v_left-v_take;
  end loop;

  if v_left>0 then
    insert into public.reagent_invoice_consumptions(
      user_id,invoice_item_id,reagent_id,batch_id,quantity,unit
    ) values(v_uid,v_anchor_id,v_reagent_id,null,v_left,'piece');
    insert into public.reagent_stock_movements(
      user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,
      reference_table,reference_id,note,created_by
    ) values(v_uid,v_reagent_id,null,'consumption',-v_left,'piece',
      'invoice_items',v_anchor_id::text,
      'LOW STOCK: Syringe shortage of '||v_left||' piece(s); no batch was taken below zero.',auth.uid());
  end if;

  return case when tg_op='DELETE' then old else new end;
end;
$$;

drop trigger if exists trg_invoice_syringe_stock on public.invoice_items;
create trigger trg_invoice_syringe_stock
after insert or update or delete on public.invoice_items
for each row execute function public.sync_invoice_syringe_stock();

comment on function public.sync_invoice_syringe_stock() is
  'Consumes exactly one Syringe per invoice containing at least one billable blood-category lab test; manual consumables remain separate.';

commit;
