-- Reagent inventory, test-wise consumption, and biochemistry analyzer metadata.
-- Additive only: no existing patient, invoice, result, or catalog rows are deleted.
-- Apply after 2026-10-12_initial_lab_schema.sql. Group/subgroup migration is recommended.

create extension if not exists pgcrypto;

-- Allow diagnostic departments to be represented in catalog and billed history.
alter table public.test_catalog drop constraint if exists test_catalog_department_check;
alter table public.test_catalog add constraint test_catalog_department_check
  check (department in ('blood','urine','biochemistry','serology','hormone','immunology',
    'microbiology','stool','cytology','histopathology','ultrasound','xray_invoice','ecg_invoice','imaging'));

alter table public.invoice_items drop constraint if exists invoice_items_department_check;
alter table public.invoice_items add constraint invoice_items_department_check
  check (department in ('blood','urine','biochemistry','serology','hormone','immunology',
    'microbiology','stool','cytology','histopathology','ultrasound','xray_invoice','ecg_invoice','imaging'));

alter table public.lab_results add column if not exists machine_name text;

-- Inventory unit is explicit and never inferred from a label.
create table if not exists public.reagents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  name text not null,
  department text not null check (department in ('blood','biochemistry','serology','hormone','other')),
  unit text not null check (unit in ('piece','microliter','drop')),
  low_stock_threshold numeric(14,3) not null default 0 check (low_stock_threshold >= 0),
  active boolean not null default true,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, name)
);

create table if not exists public.reagent_batches (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  reagent_id uuid not null references public.reagents(id) on delete restrict,
  batch_no text not null,
  received_date date not null default current_date,
  expiry_date date,
  quantity_received numeric(14,3) not null check (quantity_received > 0),
  quantity_remaining numeric(14,3) not null check (quantity_remaining >= 0 and quantity_remaining <= quantity_received),
  purchase_cost numeric(14,2) not null default 0 check (purchase_cost >= 0),
  supplier text,
  notes text,
  created_at timestamptz not null default now(),
  unique(user_id, reagent_id, batch_no)
);

create table if not exists public.reagent_test_recipes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  test_id uuid not null references public.test_catalog(id) on delete cascade,
  reagent_id uuid not null references public.reagents(id) on delete restrict,
  quantity_per_test numeric(14,3) not null check (quantity_per_test > 0),
  active boolean not null default true,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, test_id, reagent_id)
);

create table if not exists public.reagent_stock_movements (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id),
  reagent_id uuid not null references public.reagents(id) on delete restrict,
  batch_id uuid references public.reagent_batches(id) on delete restrict,
  movement_type text not null check (movement_type in ('opening','purchase','consumption','adjustment','wastage','reversal')),
  quantity_delta numeric(14,3) not null check (quantity_delta <> 0),
  unit text not null check (unit in ('piece','microliter','drop')),
  reference_table text,
  reference_id text,
  note text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index if not exists idx_reagents_user_active on public.reagents(user_id, active, department);
create index if not exists idx_reagent_batches_fefo on public.reagent_batches(user_id, reagent_id, expiry_date, received_date);
create index if not exists idx_reagent_recipe_test on public.reagent_test_recipes(user_id, test_id, active);
create index if not exists idx_reagent_movements_reagent_date on public.reagent_stock_movements(user_id, reagent_id, created_at desc);
create unique index if not exists idx_reagent_consumption_idempotent on public.reagent_stock_movements(reference_table, reference_id, reagent_id, batch_id, movement_type)
  where movement_type = 'consumption' and reference_table = 'lab_results';

alter table public.reagents enable row level security;
alter table public.reagent_batches enable row level security;
alter table public.reagent_test_recipes enable row level security;
alter table public.reagent_stock_movements enable row level security;

drop policy if exists "reagents_read_own" on public.reagents;
create policy "reagents_read_own" on public.reagents for select to authenticated using (user_id = auth.uid());
drop policy if exists "reagents_admin_write" on public.reagents;
create policy "reagents_admin_write" on public.reagents for all to authenticated using (user_id = auth.uid() and public.lab_is_admin()) with check (user_id = auth.uid() and public.lab_is_admin());

drop policy if exists "reagent_batches_read_own" on public.reagent_batches;
create policy "reagent_batches_read_own" on public.reagent_batches for select to authenticated using (user_id = auth.uid());
drop policy if exists "reagent_batches_admin_write" on public.reagent_batches;
create policy "reagent_batches_admin_write" on public.reagent_batches for all to authenticated using (user_id = auth.uid() and public.lab_is_admin()) with check (user_id = auth.uid() and public.lab_is_admin());

drop policy if exists "reagent_recipes_read_own" on public.reagent_test_recipes;
create policy "reagent_recipes_read_own" on public.reagent_test_recipes for select to authenticated using (user_id = auth.uid());
drop policy if exists "reagent_recipes_admin_write" on public.reagent_test_recipes;
create policy "reagent_recipes_admin_write" on public.reagent_test_recipes for all to authenticated using (user_id = auth.uid() and public.lab_is_admin()) with check (user_id = auth.uid() and public.lab_is_admin());

drop policy if exists "reagent_movements_read_own" on public.reagent_stock_movements;
create policy "reagent_movements_read_own" on public.reagent_stock_movements for select to authenticated using (user_id = auth.uid());
drop policy if exists "reagent_movements_admin_write" on public.reagent_stock_movements;
create policy "reagent_movements_admin_write" on public.reagent_stock_movements for all to authenticated using (user_id = auth.uid() and public.lab_is_admin()) with check (user_id = auth.uid() and public.lab_is_admin());

grant select, insert, update, delete on public.reagents, public.reagent_batches, public.reagent_test_recipes, public.reagent_stock_movements to authenticated;
grant usage, select on sequence public.reagent_stock_movements_id_seq to authenticated;

-- Reject incompatible department/unit combinations. Serology explicitly supports both drops and pieces.
create or replace function public.reagent_unit_matches_department(p_department text, p_unit text)
returns boolean language sql immutable
as $$
  select case p_department
    when 'hormone' then p_unit = 'piece'
    when 'biochemistry' then p_unit = 'microliter'
    when 'serology' then p_unit in ('drop','piece')
    when 'blood' then p_unit = 'piece'
    else true
  end
$$;

create or replace function public.validate_reagent_unit()
returns trigger language plpgsql
as $$
begin
  if not public.reagent_unit_matches_department(new.department, new.unit) then
    raise exception 'Invalid reagent unit for department %. Hormone and Haematology use piece, Biochemistry uses microliter, Serology uses drop or piece.', new.department;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_reagent_unit on public.reagents;
create trigger trg_validate_reagent_unit before insert or update of department, unit on public.reagents
for each row execute function public.validate_reagent_unit();

create or replace function public.validate_reagent_recipe()
returns trigger language plpgsql security definer set search_path = public
as $$
declare v_test_dept text; v_reagent_dept text; v_unit text; v_test_user uuid; v_reagent_user uuid;
begin
  select department, user_id into v_test_dept, v_test_user from public.test_catalog where id = new.test_id;
  select department, unit, user_id into v_reagent_dept, v_unit, v_reagent_user from public.reagents where id = new.reagent_id;
  if v_unit is null then raise exception 'Selected reagent does not exist.'; end if;
  if v_test_dept is null or v_test_user <> new.user_id or v_reagent_user <> new.user_id then
    raise exception 'Test and reagent must belong to the same account.';
  end if;
  if v_reagent_dept <> 'other' and v_test_dept <> v_reagent_dept then
    raise exception 'Test department (%) must match reagent department (%).', v_test_dept, v_reagent_dept;
  end if;
  if not public.reagent_unit_matches_department(v_reagent_dept, v_unit) then
    raise exception 'Reagent unit is not valid for its department.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_reagent_recipe on public.reagent_test_recipes;
create trigger trg_validate_reagent_recipe before insert or update of test_id, reagent_id, user_id on public.reagent_test_recipes
for each row execute function public.validate_reagent_recipe();

-- Consume stock once when a new result is first saved as entered.
-- FEFO batch order is used. If stock is insufficient, result saving fails atomically and no partial deduction remains.
create or replace function public.consume_reagents_for_lab_result()
returns trigger language plpgsql security definer set search_path = public
as $$
declare
  v_item record;
  v_recipe record;
  v_batch record;
  v_needed numeric(14,3);
  v_take numeric(14,3);
  v_remaining numeric(14,3);
begin
  if tg_op <> 'INSERT' or new.status not in ('entered','verified','released') then return new; end if;

  select ii.id, ii.user_id, ii.test_id, ii.quantity, ii.department, ii.service_type
    into v_item from public.invoice_items ii where ii.id = new.invoice_item_id;
  if not found or v_item.user_id <> new.user_id then
    raise exception 'Result item was not found for this account.';
  end if;
  if v_item.service_type <> 'lab_test' or v_item.test_id is null then return new; end if;

  for v_recipe in
    select r.id, r.reagent_id, r.quantity_per_test, rg.name as reagent_name, rg.unit
    from public.reagent_test_recipes r
    join public.reagents rg on rg.id = r.reagent_id
    where r.user_id = new.user_id and r.test_id = v_item.test_id and r.active and rg.active
    order by r.id
  loop
    v_needed := v_recipe.quantity_per_test * v_item.quantity;
    v_remaining := v_needed;
    for v_batch in
      select b.id, b.quantity_remaining
      from public.reagent_batches b
      where b.user_id = new.user_id and b.reagent_id = v_recipe.reagent_id
        and b.quantity_remaining > 0 and (b.expiry_date is null or b.expiry_date >= current_date)
      order by b.expiry_date nulls last, b.received_date, b.created_at
      for update
    loop
      exit when v_remaining <= 0;
      v_take := least(v_batch.quantity_remaining, v_remaining);
      update public.reagent_batches set quantity_remaining = quantity_remaining - v_take where id = v_batch.id;
      insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
      values(new.user_id,v_recipe.reagent_id,v_batch.id,'consumption',-v_take,v_recipe.unit,'lab_results',new.id::text,
        'Auto-consumption for invoice item '||v_item.id::text,coalesce(new.entered_by,auth.uid()));
      v_remaining := v_remaining - v_take;
    end loop;
    if v_remaining > 0 then
      raise exception 'Insufficient non-expired stock for reagent "%". Needed %, available %.', v_recipe.reagent_name, v_needed, v_needed-v_remaining;
    end if;
  end loop;
  return new;
end;
$$;

drop trigger if exists trg_consume_reagents_on_result_insert on public.lab_results;
create trigger trg_consume_reagents_on_result_insert after insert on public.lab_results
for each row execute function public.consume_reagents_for_lab_result();

-- Atomic stock receipt: the batch and its audit-ledger movement commit together.
create or replace function public.receive_reagent_batch(
  p_reagent_id uuid,
  p_batch_no text,
  p_received_date date,
  p_expiry_date date,
  p_quantity numeric,
  p_purchase_cost numeric default 0,
  p_supplier text default null,
  p_notes text default null
)
returns uuid language plpgsql security definer set search_path = public
as $$
declare v_uid uuid := auth.uid(); v_unit text; v_batch_id uuid;
begin
  if v_uid is null or not public.lab_is_admin() then raise exception 'Admin permission required.'; end if;
  select unit into v_unit from public.reagents where id = p_reagent_id and user_id = v_uid and active = true;
  if v_unit is null then raise exception 'Select an active reagent owned by this account.'; end if;
  if nullif(trim(p_batch_no), '') is null or p_quantity is null or p_quantity <= 0 then
    raise exception 'Batch number and a positive quantity are required.';
  end if;
  insert into public.reagent_batches(user_id,reagent_id,batch_no,received_date,expiry_date,quantity_received,quantity_remaining,purchase_cost,supplier,notes)
  values(v_uid,p_reagent_id,trim(p_batch_no),coalesce(p_received_date,current_date),p_expiry_date,p_quantity,p_quantity,coalesce(p_purchase_cost,0),nullif(trim(p_supplier),''),nullif(trim(p_notes),''))
  returning id into v_batch_id;
  insert into public.reagent_stock_movements(user_id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_by)
  values(v_uid,p_reagent_id,v_batch_id,'purchase',p_quantity,v_unit,'reagent_batches',v_batch_id::text,'Stock receipt',v_uid);
  return v_batch_id;
end;
$$;
grant execute on function public.receive_reagent_batch(uuid,text,date,date,numeric,numeric,text,text) to authenticated;

comment on column public.lab_results.machine_name is 'Analyzer/instrument name recorded with the biochemical result.';
comment on table public.reagents is 'Reagent master; supported units are piece, microliter, and drop.';
comment on table public.reagent_test_recipes is 'Test-wise reagent usage. Stock is deducted when a new lab result is first saved.';
