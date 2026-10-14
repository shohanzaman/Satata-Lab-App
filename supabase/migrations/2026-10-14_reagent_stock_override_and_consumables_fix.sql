-- Satata Lab stock controls v2: explicit stock override, dated outside/additional usage,
-- and robust invoice consumables. Additive/idempotent; preserves existing records.
begin;

alter table public.lab_results add column if not exists stock_override boolean not null default false;

create table if not exists public.reagent_additional_usage (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  usage_date date not null default current_date,
  test_name text not null,
  patient_or_reference text,
  reagent_id uuid not null references public.reagents(id) on delete restrict,
  quantity numeric(14,3) not null check (quantity > 0),
  unit text not null check (unit in ('piece','microliter','drop')),
  stock_override boolean not null default false,
  notes text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id)
);
alter table public.reagent_additional_usage enable row level security;
drop policy if exists reagent_additional_usage_read_own on public.reagent_additional_usage;
create policy reagent_additional_usage_read_own on public.reagent_additional_usage for select to authenticated using(user_id=auth.uid());
drop policy if exists reagent_additional_usage_admin_write on public.reagent_additional_usage;
create policy reagent_additional_usage_admin_write on public.reagent_additional_usage for all to authenticated using(user_id=auth.uid() and public.lab_is_admin()) with check(user_id=auth.uid() and public.lab_is_admin());
create index if not exists idx_reagent_additional_usage_date on public.reagent_additional_usage(user_id,usage_date desc);

-- Replace prior result trigger so stock shortage can be explicitly acknowledged.
-- When acknowledged, available stock is deducted and the deficit is recorded in the movement ledger
-- without making any batch quantity negative.
create or replace function public.consume_reagents_for_lab_result()
returns trigger language plpgsql security definer set search_path=public
as $$
declare
  v_item record; v_recipe record; v_batch record;
  v_needed numeric(14,3); v_take numeric(14,3); v_remaining numeric(14,3);
begin
  if tg_op <> 'INSERT' or new.status not in ('entered','verified','released') then return new; end if;
  select ii.id,ii.user_id,ii.test_id,ii.quantity,ii.department,ii.service_type
    into v_item from public.invoice_items ii where ii.id=new.invoice_item_id;
  if not found or v_item.user_id<>new.user_id then raise exception 'Result item was not found for this account.'; end if;
  if v_item.service_type<>'lab_test' or v_item.test_id is null then return new; end if;
  for v_recipe in
    select r.reagent_id,r.quantity_per_test,rg.name as reagent_name,rg.unit
    from public.reagent_test_recipes r join public.reagents rg on rg.id=r.reagent_id
    where r.user_id=new.user_id and r.test_id=v_item.test_id and r.active and rg.active
    order by r.id
  loop
    v_needed:=v_recipe.quantity_per_test*v_item.quantity;v_remaining:=v_needed;
    for v_batch in
      select b.id,b.quantity_remaining from public.reagent_batches b
      where b.user_id=new.user_id and b.reagent_id=v_recipe.reagent_id and b.quantity_remaining>0
        and (b.expiry_date is null or b.expiry_date>=current_date)
      order by b.expiry_date nulls last,b.received_date,b.created_at for update
    loop
      exit when v_remaining<=0;
      v_take:=least(v_batch.quantity_remaining,v_remaining);
      update public.reagent_batches set quantity_remaining=quantity_remaining-v_take where id=v_batch.id;
      insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
      values(new.user_id,v_recipe.reagent_id,v_batch.id,'consumption',-v_take,v_recipe.unit,'lab_results',new.id::text,
        'Auto-consumption for invoice item '||v_item.id::text,coalesce(new.entered_by,auth.uid()));
      v_remaining:=v_remaining-v_take;
    end loop;
    if v_remaining>0 then
      if not coalesce(new.stock_override,false) then
        raise exception 'LOW STOCK: reagent "%" needs % more unit(s). Check "Sure to add" to save this result without sufficient stock.',v_recipe.reagent_name,v_remaining;
      end if;
      insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
      values(new.user_id,v_recipe.reagent_id,null,'consumption',-v_remaining,v_recipe.unit,'lab_results',new.id::text,
        'Acknowledged stock shortage for result; deficit not deducted from a batch.',coalesce(new.entered_by,auth.uid()));
    end if;
  end loop;
  return new;
end $$;

-- Make the invoice consumable trigger robust across test code/name casing and common department labels.
create or replace function public.add_invoice_specimen_consumables()
returns trigger language plpgsql security definer set search_path=public
as $$
declare
 v_cbc boolean:=false; v_biochem boolean:=false; v_serum boolean:=false; v_urine boolean:=false;
 v_existing_cbc boolean:=false; v_existing_biochem boolean:=false; v_existing_serum boolean:=false; v_existing_urine boolean:=false;
begin
 if coalesce(new.category,'')='Consumables' or new.test_id is null then return new; end if;
 select
  coalesce(bool_or((lower(coalesce(tc.name,new.item_name)) like '%cbc%' or upper(coalesce(tc.code,new.item_code,'')) like '%CBC%')
    and lower(coalesce(tc.department,'')) in ('blood','haematology','hematology')),false),
  coalesce(bool_or(lower(coalesce(tc.department,''))='biochemistry'),false),
  coalesce(bool_or(lower(coalesce(tc.department,'')) in ('serology','hormone','immunology')
    or lower(coalesce(tc.specimen,'')) like '%serum%'),false),
  coalesce(bool_or(lower(coalesce(tc.department,''))='urine'),false)
 into v_cbc,v_biochem,v_serum,v_urine
 from public.test_catalog tc where tc.id=new.test_id and tc.user_id=new.user_id;

 select
  coalesce(bool_or((lower(item_name) like '%cbc%' or upper(coalesce(item_code,'')) like '%CBC%')
    and lower(coalesce(department,'')) in ('blood','haematology','hematology')),false),
  coalesce(bool_or(lower(coalesce(department,''))='biochemistry'),false),
  coalesce(bool_or(lower(coalesce(department,'')) in ('serology','hormone','immunology')),false),
  coalesce(bool_or(lower(coalesce(department,''))='urine'),false)
 into v_existing_cbc,v_existing_biochem,v_existing_serum,v_existing_urine
 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id
   and id<>new.id and coalesce(category,'')<>'Consumables';

 v_cbc:=v_cbc or v_existing_cbc;v_biochem:=v_biochem or v_existing_biochem;
 v_serum:=v_serum or v_existing_serum;v_urine:=v_urine or v_existing_urine;

 if v_cbc then
  if not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and item_code='CON-EDTA') then
   insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
   values(new.user_id,new.invoice_id,null,'EDTA Tube','CON-EDTA','Consumables','invoice_only','blood',1,10,10);
  end if;
  if not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and item_code='CON-ESR') then
   insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
   values(new.user_id,new.invoice_id,null,'ESR Tube','CON-ESR','Consumables','invoice_only','blood',1,10,10);
  end if;
 end if;
 if (v_biochem or v_serum) and not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and item_code='CON-RED') then
  insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
  values(new.user_id,new.invoice_id,null,'RED Tube','CON-RED','Consumables','invoice_only','blood',1,5,5);
 end if;
 if (v_cbc or v_biochem or v_serum) and not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and item_code='CON-SYRINGE') then
  insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
  values(new.user_id,new.invoice_id,null,'Syringe','CON-SYRINGE','Consumables','invoice_only','blood',1,5,5);
 end if;
 if v_urine and not exists(select 1 from public.invoice_items where invoice_id=new.invoice_id and user_id=new.user_id and item_code='CON-URINE-POT') then
  insert into public.invoice_items(user_id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount)
  values(new.user_id,new.invoice_id,null,'Urine Pot','CON-URINE-POT','Consumables','invoice_only','urine',1,10,10);
 end if;
 return new;
end $$;
drop trigger if exists trg_invoice_specimen_consumables on public.invoice_items;
create trigger trg_invoice_specimen_consumables after insert on public.invoice_items
for each row execute function public.add_invoice_specimen_consumables();

commit;
