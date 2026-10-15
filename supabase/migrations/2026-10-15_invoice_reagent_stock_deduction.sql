-- Invoice-driven reagent stock consumption with reversible, auditable movements.
-- New invoices deduct configured recipes immediately. Updating/deleting an invoice item reverses
-- its previous deductions before applying the new quantity/test. Existing invoice rows are not backfilled.
begin;

create table if not exists public.reagent_invoice_consumptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  invoice_item_id uuid not null,
  reagent_id uuid not null references public.reagents(id) on delete restrict,
  batch_id uuid references public.reagent_batches(id) on delete restrict,
  quantity numeric(14,3) not null check (quantity > 0),
  unit text not null check (unit in ('piece','microliter','drop')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  reversed_at timestamptz,
  reversal_note text
);
create index if not exists idx_reagent_invoice_consumptions_item
  on public.reagent_invoice_consumptions(user_id, invoice_item_id, active);
create unique index if not exists idx_reagent_invoice_consumptions_active_batch
  on public.reagent_invoice_consumptions(user_id, invoice_item_id, reagent_id, batch_id)
  where active = true;

alter table public.reagent_invoice_consumptions enable row level security;
drop policy if exists reagent_invoice_consumptions_read_own on public.reagent_invoice_consumptions;
create policy reagent_invoice_consumptions_read_own on public.reagent_invoice_consumptions
  for select to authenticated using (user_id = auth.uid());
drop policy if exists reagent_invoice_consumptions_admin_write on public.reagent_invoice_consumptions;
create policy reagent_invoice_consumptions_admin_write on public.reagent_invoice_consumptions
  for all to authenticated using (user_id = auth.uid() and public.lab_is_admin())
  with check (user_id = auth.uid() and public.lab_is_admin());

create or replace function public.sync_invoice_item_reagent_stock()
returns trigger language plpgsql security definer set search_path=public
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
     and old.service_type is not distinct from new.service_type then return new; end if;

  -- Reverse any earlier invoice-item consumption first. Restock the exact batches originally used.
  for v_recipe in
    select c.id,c.reagent_id,c.batch_id,c.quantity,c.unit,r.name as reagent_name
    from public.reagent_invoice_consumptions c
    join public.reagents r on r.id=c.reagent_id
    where c.user_id=v_uid and c.invoice_item_id=v_item_id and c.active
    for update of c
  loop
    if v_recipe.batch_id is not null then
      update public.reagent_batches
        set quantity_remaining=least(quantity_received,quantity_remaining+v_recipe.quantity)
        where id=v_recipe.batch_id and user_id=v_uid;
    end if;
    insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
    values(v_uid,v_recipe.reagent_id,v_recipe.batch_id,'reversal',v_recipe.quantity,v_recipe.unit,
      'invoice_items',v_item_id::text,'Reversed invoice-item reagent consumption ('||tg_op||').',auth.uid());
    update public.reagent_invoice_consumptions
      set active=false,reversed_at=now(),reversal_note='Invoice item '||lower(tg_op)
      where id=v_recipe.id;
  end loop;

  if tg_op='DELETE' then return old; end if;
  v_test_id:=new.test_id;
  v_quantity:=new.quantity;
  v_service_type:=new.service_type;
  if v_service_type<>'lab_test' or v_test_id is null or v_quantity is null or v_quantity<=0 then return new; end if;

  for v_recipe in
    select rr.reagent_id,rr.quantity_per_test,rg.name as reagent_name,rg.unit
    from public.reagent_test_recipes rr
    join public.reagents rg on rg.id=rr.reagent_id
    where rr.user_id=v_uid and rr.test_id=v_test_id and rr.active and rg.active
    order by rr.id
  loop
    v_need:=v_recipe.quantity_per_test*v_quantity;
    v_left:=v_need;
    for v_batch in
      select b.id,b.quantity_remaining
      from public.reagent_batches b
      where b.user_id=v_uid and b.reagent_id=v_recipe.reagent_id and b.quantity_remaining>0
        and (b.expiry_date is null or b.expiry_date>=current_date)
      order by b.expiry_date nulls last,b.received_date,b.created_at
      for update
    loop
      exit when v_left<=0;
      v_take:=least(v_batch.quantity_remaining,v_left);
      update public.reagent_batches set quantity_remaining=quantity_remaining-v_take where id=v_batch.id;
      insert into public.reagent_invoice_consumptions(user_id,invoice_item_id,reagent_id,batch_id,quantity,unit)
      values(v_uid,v_item_id,v_recipe.reagent_id,v_batch.id,v_take,v_recipe.unit);
      insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
      values(v_uid,v_recipe.reagent_id,v_batch.id,'consumption',-v_take,v_recipe.unit,'invoice_items',v_item_id::text,
        'Invoice-time reagent deduction for test item.',auth.uid());
      v_left:=v_left-v_take;
    end loop;
    if v_left>0 then
      raise exception 'LOW STOCK: reagent "%" needs % more unit(s). Purchase stock or correct the test recipe before saving this invoice.',v_recipe.reagent_name,v_left;
    end if;
  end loop;
  return new;
end $$;

-- Prevent result-save triggers from charging the same invoice item a second time.
drop trigger if exists trg_consume_reagents_on_result_insert on public.lab_results;
drop trigger if exists trg_consume_reagents_on_report_value_insert on public.lab_report_values;

drop trigger if exists trg_invoice_item_reagent_stock on public.invoice_items;
create trigger trg_invoice_item_reagent_stock
after insert or update or delete on public.invoice_items
for each row execute function public.sync_invoice_item_reagent_stock();

comment on table public.reagent_invoice_consumptions is
  'Per-invoice-item reagent deductions; active rows are reversed automatically when invoice items change or are deleted.';
commit;
