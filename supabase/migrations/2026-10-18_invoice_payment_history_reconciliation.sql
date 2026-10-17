-- Reconcile invoice paid totals with payment history and keep future receipts in sync.
-- Additive only: never deletes or changes invoice totals, invoice items, or due discounts.
begin;

-- Backfill only the positive difference between invoice.paid and recorded receipts.
-- This captures initial payments omitted by the invoice-creation RPCs without duplicating
-- any receipts already present in invoice_payments.
with payment_totals as (
  select user_id, invoice_id, coalesce(sum(amount), 0)::numeric(12,2) as recorded_amount
  from public.invoice_payments
  group by user_id, invoice_id
)
insert into public.invoice_payments (
  user_id, invoice_id, amount, payment_method, payer_responsibility,
  reference, notes, received_at, received_by
)
select
  i.user_id,
  i.id,
  round((coalesce(i.paid, 0) - coalesce(pt.recorded_amount, 0))::numeric, 2),
  coalesce(nullif(i.payment_method, ''), 'cash'),
  case when i.payer_responsibility = 'referrer' then 'referrer' else 'patient' end,
  null,
  'Opening recorded payment (reconciled from invoice paid less recorded receipts)',
  i.created_at,
  i.user_id
from public.invoices i
left join payment_totals pt
  on pt.user_id = i.user_id and pt.invoice_id = i.id
where round((coalesce(i.paid, 0) - coalesce(pt.recorded_amount, 0))::numeric, 2) > 0.01;

-- Maintain payment history for initial invoice payments and post-invoice paid adjustments
-- (including the optional consumables flow). Due-collection RPCs insert their payment
-- row before updating invoices.paid, so the trigger sees no extra gap and does not duplicate it.
create or replace function public.sync_invoice_payment_history()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recorded numeric(12,2);
  v_gap numeric(12,2);
begin
  if auth.uid() is not null and auth.uid() is distinct from new.user_id then
    raise exception 'Invoice owner mismatch while synchronizing payment history';
  end if;

  -- When payer responsibility is set after invoice creation, keep the opening payment
  -- assigned to the same payer. Later due-collection receipts remain unchanged.
  if tg_op = 'UPDATE'
     and new.payer_responsibility is distinct from old.payer_responsibility then
    update public.invoice_payments
       set payer_responsibility =
         case when new.payer_responsibility = 'referrer' then 'referrer' else 'patient' end
     where user_id = new.user_id
       and invoice_id = new.id
       and (
         notes = 'Initial payment recorded at invoice creation'
         or notes like 'Opening recorded payment%'
       );
  end if;

  select coalesce(sum(p.amount), 0)::numeric(12,2)
    into v_recorded
    from public.invoice_payments p
   where p.user_id = new.user_id
     and p.invoice_id = new.id;

  v_gap := round((coalesce(new.paid, 0) - coalesce(v_recorded, 0))::numeric, 2);

  if v_gap > 0.01 then
    insert into public.invoice_payments (
      user_id, invoice_id, amount, payment_method, payer_responsibility,
      reference, notes, received_at, received_by
    ) values (
      new.user_id,
      new.id,
      v_gap,
      coalesce(nullif(new.payment_method, ''), 'cash'),
      case when new.payer_responsibility = 'referrer' then 'referrer' else 'patient' end,
      null,
      case
        when tg_op = 'INSERT' then 'Initial payment recorded at invoice creation'
        else 'Opening recorded payment (reconciled from invoice paid less recorded receipts)'
      end,
      case when tg_op = 'INSERT' then coalesce(new.created_at, now()) else now() end,
      auth.uid()
    );
  end if;

  return new;
end;
$$;

drop trigger if exists trg_sync_invoice_payment_history on public.invoices;
create trigger trg_sync_invoice_payment_history
after insert or update of paid, payer_responsibility
on public.invoices
for each row
execute function public.sync_invoice_payment_history();

revoke all on function public.sync_invoice_payment_history() from public, anon, authenticated;

commit;
