-- Restore manually selected invoice consumables and connect them to consumable inventory.
-- Additive and idempotent. Does not rewrite existing invoices or stock history.
begin;

-- Manual selection is authoritative; do not auto-add tubes/pots based on department.
drop trigger if exists trg_invoice_specimen_consumables on public.invoice_items;

-- Keep one inventory item per consumable for every existing account.
-- Future accounts/items are created lazily by the stock trigger below.
insert into public.reagents(user_id,name,department,unit,low_stock_threshold,active,notes)
select u.id,x.name,x.department,'piece',5,true,'Consumable stock item; stock is deducted from selected invoices or blood-test result entry.'
from auth.users u
cross join (values
  ('EDTA Tube','blood'),
  ('RED Tube','blood'),
  ('ESR Tube','blood'),
  ('Urine Pot','other'),
  ('Syringe','blood')
) as x(name,department)
on conflict(user_id,name) do update set low_stock_threshold=case when excluded.name='Syringe' then 20 else public.reagents.low_stock_threshold end;

-- A syringe is consumed once when the first result for a billed blood test is entered.
insert into public.reagent_test_recipes(user_id,test_id,reagent_id,quantity_per_test,active,notes)
select tc.user_id,tc.id,rg.id,1,true,'Automatic: one syringe per blood test result entry.'
from public.test_catalog tc
join public.reagents rg on rg.user_id=tc.user_id and rg.name='Syringe' and rg.active
where tc.department='blood' and tc.active
on conflict(user_id,test_id,reagent_id) do update
set quantity_per_test=1,active=true,notes='Automatic: one syringe per blood test result entry.';

create or replace function public.ensure_syringe_recipe_for_blood_test()
returns trigger language plpgsql security definer set search_path=public
as $$
declare v_syringe_id uuid;
begin
  if new.department='blood' and new.active then
    insert into public.reagents(user_id,name,department,unit,low_stock_threshold,active,notes)
    values(new.user_id,'Syringe','blood','piece',20,true,'Consumable stock item; one syringe per blood test result entry.')
    on conflict(user_id,name) do update set active=true,low_stock_threshold=20;
    select id into v_syringe_id from public.reagents where user_id=new.user_id and name='Syringe' and active;
    if v_syringe_id is not null then
      insert into public.reagent_test_recipes(user_id,test_id,reagent_id,quantity_per_test,active,notes)
      values(new.user_id,new.id,v_syringe_id,1,true,'Automatic: one syringe per blood test result entry.')
      on conflict(user_id,test_id,reagent_id) do update
      set quantity_per_test=1,active=true,notes='Automatic: one syringe per blood test result entry.';
    end if;
  elsif new.department is distinct from 'blood' then
    update public.reagent_test_recipes rr set active=false,notes='Disabled automatically because this catalog item is no longer a blood test.'
    from public.reagents rg
    where rr.user_id=new.user_id and rr.test_id=new.id and rr.reagent_id=rg.id and rg.user_id=new.user_id and rg.name='Syringe';
  end if;
  return new;
end $$;

drop trigger if exists trg_ensure_syringe_recipe_for_blood_test on public.test_catalog;
create trigger trg_ensure_syringe_recipe_for_blood_test
after insert or update of department,active on public.test_catalog
for each row execute function public.ensure_syringe_recipe_for_blood_test();

-- Selected tubes/pot consume one piece from the earliest-expiring available batch.
-- If stock is insufficient, available pieces are deducted and the shortage is logged;
-- the inventory screen then shows the item in low-stock status. No batch goes negative.
create or replace function public.sync_invoice_consumable_stock()
returns trigger language plpgsql security definer set search_path=public
as $$
declare
  v_item_id uuid;
  v_uid uuid;
  v_code text;
  v_name text;
  v_department text;
  v_reagent_id uuid;
  v_batch record;
  v_consumption record;
  v_left numeric(14,3);
  v_take numeric(14,3);
  v_needed numeric(14,3);
begin
  v_item_id:=case when tg_op='DELETE' then old.id else new.id end;
  v_uid:=case when tg_op='DELETE' then old.user_id else new.user_id end;

  if tg_op='UPDATE'
     and old.category is not distinct from new.category
     and old.item_code is not distinct from new.item_code
     and old.quantity is not distinct from new.quantity then
    return new;
  end if;

  -- Reverse earlier deductions if the invoice item is deleted or changed.
  for v_consumption in
    select c.id,c.reagent_id,c.batch_id,c.quantity,c.unit
    from public.reagent_invoice_consumptions c
    where c.user_id=v_uid and c.invoice_item_id=v_item_id and c.active
    for update
  loop
    if v_consumption.batch_id is not null then
      update public.reagent_batches
      set quantity_remaining=least(quantity_received,quantity_remaining+v_consumption.quantity)
      where id=v_consumption.batch_id and user_id=v_uid;
    end if;
    insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
    values(v_uid,v_consumption.reagent_id,v_consumption.batch_id,'reversal',v_consumption.quantity,v_consumption.unit,
      'invoice_items',v_item_id::text,'Reversed invoice consumable deduction.',auth.uid());
    update public.reagent_invoice_consumptions set active=false,reversed_at=now(),reversal_note='Invoice consumable item changed or deleted.'
    where id=v_consumption.id;
  end loop;

  if tg_op='DELETE' then return old; end if;
  if coalesce(new.category,'')<>'Consumables' then return new; end if;

  v_code:=coalesce(new.item_code,'');
  v_name:=case v_code
    when 'CON-EDTA' then 'EDTA Tube'
    when 'CON-RED' then 'RED Tube'
    when 'CON-ESR' then 'ESR Tube'
    when 'CON-URINE-POT' then 'Urine Pot'
    else null end;
  if v_name is null then return new; end if;
  v_department:=case when v_code='CON-URINE-POT' then 'other' else 'blood' end;

  insert into public.reagents(user_id,name,department,unit,low_stock_threshold,active,notes)
  values(v_uid,v_name,v_department,'piece',5,true,'Consumable stock item; deducted when selected on an invoice.')
  on conflict(user_id,name) do update set active=true;
  select id into v_reagent_id from public.reagents where user_id=v_uid and name=v_name and active;
  if v_reagent_id is null then raise exception 'Inventory item "%" is not available.',v_name; end if;

  v_needed:=greatest(1,coalesce(new.quantity,1));
  v_left:=v_needed;
  for v_batch in
    select b.id,b.quantity_remaining
    from public.reagent_batches b
    where b.user_id=v_uid and b.reagent_id=v_reagent_id and b.quantity_remaining>0
      and (b.expiry_date is null or b.expiry_date>=current_date)
    order by b.expiry_date nulls last,b.received_date,b.created_at
    for update
  loop
    exit when v_left<=0;
    v_take:=least(v_batch.quantity_remaining,v_left);
    update public.reagent_batches set quantity_remaining=quantity_remaining-v_take where id=v_batch.id;
    insert into public.reagent_invoice_consumptions(user_id,invoice_item_id,reagent_id,batch_id,quantity,unit)
    values(v_uid,v_item_id,v_reagent_id,v_batch.id,v_take,'piece');
    insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
    values(v_uid,v_reagent_id,v_batch.id,'consumption',-v_take,'piece','invoice_items',v_item_id::text,
      'Consumable selected on invoice: '||v_name,auth.uid());
    v_left:=v_left-v_take;
  end loop;

  if v_left>0 then
    insert into public.reagent_invoice_consumptions(user_id,invoice_item_id,reagent_id,batch_id,quantity,unit)
    values(v_uid,v_item_id,v_reagent_id,null,v_left,'piece');
    insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
    values(v_uid,v_reagent_id,null,'consumption',-v_left,'piece','invoice_items',v_item_id::text,
      'LOW STOCK: shortage of '||v_left||' piece(s) for '||v_name||'; no batch was taken below zero.',auth.uid());
  end if;
  return new;
end $$;

drop trigger if exists trg_invoice_consumable_stock on public.invoice_items;
create trigger trg_invoice_consumable_stock
after insert or update or delete on public.invoice_items
for each row execute function public.sync_invoice_consumable_stock();

-- Discount is calculated on tests only; selected consumables are not discounted.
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
  select * into v_invoice from public.invoices where id=p_invoice_id and user_id=v_uid for update;
  if not found then raise exception 'Invoice not found or access denied'; end if;

  if coalesce(array_length(p_codes,1),0)>0 then
    insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
    select v_uid,p_invoice_id,null,x.item_name,x.item_code,'Consumables','invoice_only',x.department,1,x.rate,x.rate
    from (values
      ('CON-EDTA','EDTA Tube','blood',10::numeric),
      ('CON-RED','RED Tube','blood',5::numeric),
      ('CON-ESR','ESR Tube','blood',10::numeric),
      ('CON-URINE-POT','Urine Pot','urine',10::numeric)
    ) as x(item_code,item_name,department,rate)
    where x.item_code=any(p_codes)
      and not exists(select 1 from public.invoice_items ii where ii.invoice_id=p_invoice_id and ii.user_id=v_uid and ii.item_code=x.item_code and ii.category='Consumables');
  end if;

  select coalesce(sum(amount),0) into v_subtotal
  from public.invoice_items where invoice_id=p_invoice_id and user_id=v_uid;
  select coalesce(sum(amount),0) into v_discount_base
  from public.invoice_items where invoice_id=p_invoice_id and user_id=v_uid and coalesce(category,'')<>'Consumables';

  v_discount:=least(v_discount_base,round((v_discount_base*v_pct/100+v_extra)::numeric,2));
  v_total:=greatest(0,v_subtotal-v_discount);
  v_paid:=greatest(0,coalesce(p_paid,v_invoice.paid,0));
  if v_paid>v_total then raise exception 'Paid amount cannot exceed invoice total after consumables'; end if;
  v_due:=greatest(0,v_total-v_paid);

  update public.invoices
  set subtotal=v_subtotal,discount=v_discount,discount_percent=v_pct,extra_discount=v_extra,
      total=v_total,paid=v_paid,due=v_due,
      status=case when v_due=0 then 'paid' when v_paid>0 then 'partial' else 'open' end
  where id=p_invoice_id and user_id=v_uid;

  return jsonb_build_object('invoice_id',p_invoice_id,'subtotal',v_subtotal,'discount',v_discount,
    'discount_percent',v_pct,'extra_discount',v_extra,'total',v_total,'paid',v_paid,'due',v_due);
end;
$$;
revoke all on function public.add_selected_invoice_consumables(uuid,text[],numeric,numeric,numeric) from public,anon;
grant execute on function public.add_selected_invoice_consumables(uuid,text[],numeric,numeric,numeric) to authenticated;

commit;
