-- Expand reagent inventory categories to match the laboratory's real stock types.
-- Additive only: preserves reagent records, batches, invoices, and movement history.
begin;

alter table public.reagents
  add column if not exists main_group text not null default 'liquid';

alter table public.reagents
  drop constraint if exists reagents_main_group_check;

alter table public.reagents
  add constraint reagents_main_group_check
  check (main_group in ('liquid','kits','devices','strips','blood','urine','other'));

update public.reagents
set main_group = case
  when lower(trim(name)) in ('syringe','edta tube','red tube','esr tube') then 'blood'
  when lower(trim(name)) = 'urine pot' then 'urine'
  when lower(trim(name)) like '%strip%' or lower(trim(name)) like '%hbsag%'
       or lower(trim(name)) like '%pregnancy%' or lower(trim(name)) like '%vdrl%'
       or lower(trim(name)) like '%syphilis%' then 'strips'
  when lower(trim(name)) like '%kit%' or lower(trim(name)) like '%dengue%'
       or lower(trim(name)) like '%hiv%' or lower(trim(name)) like '%hcv%'
       or lower(trim(name)) like '%h. pylori%' then 'devices'
  when lower(trim(name)) like '%hormone%' then 'kits'
  when lower(trim(name)) in ('glucose','creatinine','uric acid','blood group','total cholesterol','tg','hdl','bilirubin','sgpt','sgot','widal reagent','aso','crp','ra','haemoglobin','cbc reagent','calcium')
       then 'liquid'
  when main_group in ('blood','urine','devices','strips','kits','liquid','other') then main_group
  else 'liquid'
end;

create or replace function public.normalize_reagent_main_group()
returns trigger
language plpgsql
set search_path=public
as $$
begin
  if lower(trim(new.name)) in ('syringe','edta tube','red tube','esr tube') then
    new.main_group := 'blood';
  elsif lower(trim(new.name)) = 'urine pot' then
    new.main_group := 'urine';
  elsif lower(trim(new.name)) like '%strip%'
     or lower(trim(new.name)) like '%hbsag%'
     or lower(trim(new.name)) like '%pregnancy%'
     or lower(trim(new.name)) like '%vdrl%'
     or lower(trim(new.name)) like '%syphilis%' then
    new.main_group := 'strips';
  elsif lower(trim(new.name)) like '%hormone%kit%'
     or lower(trim(new.name)) like '%tsh kit%'
     or lower(trim(new.name)) like '%ft4 kit%'
     or lower(trim(new.name)) like '%ft3 kit%' then
    new.main_group := 'kits';
  elsif lower(trim(new.name)) like '%dengue%'
     or lower(trim(new.name)) like '%hiv%'
     or lower(trim(new.name)) like '%hcv%'
     or lower(trim(new.name)) like '%h. pylori%' then
    new.main_group := 'devices';
  elsif new.main_group is null or new.main_group not in ('liquid','kits','devices','strips','blood','urine','other') then
    new.main_group := 'liquid';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_normalize_reagent_main_group on public.reagents;
create trigger trg_normalize_reagent_main_group
before insert or update of name, main_group on public.reagents
for each row execute function public.normalize_reagent_main_group();

comment on column public.reagents.main_group is
  'Lab inventory group: liquid, kits, devices, strips, blood consumables, urine consumables, or other.';

commit;
