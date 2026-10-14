-- Atomic, date-stamped additional/outside test reagent usage.
begin;
create or replace function public.record_reagent_additional_usage(
 p_usage_date date,
 p_test_name text,
 p_patient_or_reference text,
 p_reagent_id uuid,
 p_quantity numeric,
 p_stock_override boolean default false,
 p_notes text default null
) returns uuid language plpgsql security definer set search_path=public
as $$
declare
 v_uid uuid:=auth.uid();v_unit text;v_name text;v_id uuid;v_batch record;v_take numeric(14,3);v_remaining numeric(14,3);
begin
 if v_uid is null or not public.lab_is_admin() then raise exception 'Admin permission required.';end if;
 if nullif(trim(p_test_name),'') is null or p_quantity is null or p_quantity<=0 then raise exception 'Test name and positive quantity are required.';end if;
 select unit,name into v_unit,v_name from public.reagents where id=p_reagent_id and user_id=v_uid and active=true;
 if v_unit is null then raise exception 'Select an active reagent.';end if;
 v_remaining:=p_quantity;
 -- Lock stock rows and consume FEFO.
 for v_batch in select id,quantity_remaining from public.reagent_batches
  where user_id=v_uid and reagent_id=p_reagent_id and quantity_remaining>0 and (expiry_date is null or expiry_date>=coalesce(p_usage_date,current_date))
  order by expiry_date nulls last,received_date,created_at for update
 loop
  exit when v_remaining<=0;
  v_take:=least(v_batch.quantity_remaining,v_remaining);
  update public.reagent_batches set quantity_remaining=quantity_remaining-v_take where id=v_batch.id;
  v_remaining:=v_remaining-v_take;
 end loop;
 if v_remaining>0 and not coalesce(p_stock_override,false) then
  raise exception 'LOW STOCK: % needs % more unit(s). Tick Sure to add to confirm.',v_name,v_remaining;
 end if;
 insert into public.reagent_additional_usage(user_id,usage_date,test_name,patient_or_reference,reagent_id,quantity,unit,stock_override,notes,created_by)
 values(v_uid,coalesce(p_usage_date,current_date),trim(p_test_name),nullif(trim(p_patient_or_reference),''),p_reagent_id,p_quantity,v_unit,coalesce(p_stock_override,false),nullif(trim(p_notes),''),v_uid)
 returning id into v_id;
 -- Actual batch consumption is logged as positive deductions. Deficit is tracked separately without negative batch balances.
 for v_batch in select id,quantity_remaining from public.reagent_batches
  where user_id=v_uid and reagent_id=p_reagent_id and (expiry_date is null or expiry_date>=coalesce(p_usage_date,current_date))
  order by expiry_date nulls last,received_date,created_at
 loop
  null;
 end loop;
 insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
 select v_uid,p_reagent_id,b.id,'consumption',-(b.quantity_before-b.quantity_remaining),v_unit,'reagent_additional_usage',v_id::text,
  'Additional/outside test: '||trim(p_test_name),v_uid
 from (select id,quantity_remaining,quantity_remaining as quantity_before from public.reagent_batches where false) b;
 -- Movement ledger: store the full used quantity; batch_id null means aggregate/manual usage record.
 insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
 values(v_uid,p_reagent_id,null,'consumption',-p_quantity,v_unit,'reagent_additional_usage',v_id::text,
  'Additional/outside test: '||trim(p_test_name)||case when v_remaining>0 then ' (acknowledged stock shortage: '||v_remaining||')' else '' end,v_uid);
 return v_id;
end $$;
grant execute on function public.record_reagent_additional_usage(date,text,text,uuid,numeric,boolean,text) to authenticated;
commit;
