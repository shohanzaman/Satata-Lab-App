-- Satata Lab reagent expiry alert metadata. Additive and safe for existing batches.
begin;
alter table public.reagent_batches
  add column if not exists expiry_alert_days integer not null default 30;
alter table public.reagent_batches
  drop constraint if exists reagent_batches_expiry_alert_days_check;
alter table public.reagent_batches
  add constraint reagent_batches_expiry_alert_days_check
  check (expiry_alert_days between 0 and 365);
create index if not exists idx_reagent_batches_expiry_alert
  on public.reagent_batches (user_id, expiry_date)
  where quantity_remaining > 0 and expiry_date is not null;
comment on column public.reagent_batches.expiry_alert_days is
  'Days before expiry to alert; default 30 days.';
commit;
