-- Satata Lab: invoice-level payment history and controlled due collection.
-- Additive migration: preserves all existing invoices and invoice items.
begin;

create table if not exists public.invoice_payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  invoice_id uuid not null references public.invoices(id) on delete restrict,
  amount numeric(12,2) not null check (amount > 0),
  payment_method text not null default 'cash',
  payer_responsibility text not null check (payer_responsibility in ('patient','referrer')),
  reference text,
  notes text,
  received_at timestamptz not null default now(),
  received_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index if not exists idx_invoice_payments_user_invoice_date
  on public.invoice_payments(user_id, invoice_id, received_at desc);
create index if not exists idx_invoice_payments_user_date
  on public.invoice_payments(user_id, received_at desc);

-- Preserve a visible baseline history for amounts already recorded as paid on existing invoices.
-- This does not change invoice totals and will not duplicate rows on re-run.
insert into public.invoice_payments(
  user_id, invoice_id, amount, payment_method, payer_responsibility,
  reference, notes, received_at, received_by
)
select i.user_id, i.id, i.paid, coalesce(nullif(i.payment_method, ''), 'cash'),
       case when i.payer_responsibility = 'referrer' then 'referrer' else 'patient' end,
       null, 'Opening recorded payment (migrated from invoice total)', i.created_at, i.user_id
from public.invoices i
where coalesce(i.paid, 0) > 0
  and not exists (
    select 1 from public.invoice_payments p
    where p.invoice_id = i.id and p.user_id = i.user_id
  );

alter table public.invoice_payments enable row level security;
drop policy if exists invoice_payments_select_own on public.invoice_payments;
create policy invoice_payments_select_own on public.invoice_payments
  for select to authenticated using (user_id = auth.uid());
grant select on public.invoice_payments to authenticated;
-- Inserts/updates are performed only by the SECURITY DEFINER RPC below.

create or replace function public.collect_invoice_due(
  p_invoice_id uuid,
  p_amount numeric,
  p_payment_method text default 'cash',
  p_reference text default null,
  p_notes text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_invoice public.invoices%rowtype;
  v_payment_id uuid;
  v_new_paid numeric(12,2);
  v_new_due numeric(12,2);
  v_method text := lower(coalesce(nullif(trim(p_payment_method), ''), 'cash'));
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Payment amount must be greater than zero'; end if;
  if v_method not in ('cash','mobile_banking','card','bank_transfer','other') then
    raise exception 'Invalid payment method';
  end if;

  select * into v_invoice
    from public.invoices
   where id = p_invoice_id and user_id = v_uid
   for update;
  if not found then raise exception 'Invoice not found or access denied'; end if;
  if coalesce(v_invoice.status, '') = 'cancelled' then raise exception 'Cannot collect payment for a cancelled invoice'; end if;
  if coalesce(v_invoice.due, 0) <= 0 then raise exception 'This invoice has no outstanding due'; end if;
  if p_amount > v_invoice.due then raise exception 'Payment cannot exceed outstanding due'; end if;

  v_new_paid := coalesce(v_invoice.paid, 0) + p_amount;
  v_new_due := greatest(0, coalesce(v_invoice.due, 0) - p_amount);

  insert into public.invoice_payments(
    user_id, invoice_id, amount, payment_method, payer_responsibility,
    reference, notes, received_by
  ) values (
    v_uid, v_invoice.id, p_amount, v_method,
    case when v_invoice.payer_responsibility = 'referrer' then 'referrer' else 'patient' end,
    nullif(trim(coalesce(p_reference, '')), ''),
    nullif(trim(coalesce(p_notes, '')), ''),
    v_uid
  ) returning id into v_payment_id;

  update public.invoices
     set paid = v_new_paid,
         due = v_new_due,
         payment_method = v_method,
         status = case when v_new_due = 0 then 'paid' when v_new_paid > 0 then 'partial' else 'open' end
   where id = v_invoice.id and user_id = v_uid;

  insert into public.audit_logs(user_id, action, table_name, record_id, details)
  values (v_uid, 'invoice_due_payment_collected', 'invoices', v_invoice.id::text,
    jsonb_build_object(
      'payment_id', v_payment_id,
      'invoice_no', v_invoice.invoice_no,
      'amount', p_amount,
      'payment_method', v_method,
      'payer_responsibility', coalesce(v_invoice.payer_responsibility, 'patient'),
      'remaining_due', v_new_due
    ));

  return jsonb_build_object(
    'payment_id', v_payment_id,
    'invoice_id', v_invoice.id,
    'invoice_no', v_invoice.invoice_no,
    'total', v_invoice.total,
    'paid', v_new_paid,
    'due', v_new_due,
    'status', case when v_new_due = 0 then 'paid' when v_new_paid > 0 then 'partial' else 'open' end,
    'payer_responsibility', coalesce(v_invoice.payer_responsibility, 'patient')
  );
end;
$$;

revoke all on function public.collect_invoice_due(uuid,numeric,text,text,text) from public, anon;
grant execute on function public.collect_invoice_due(uuid,numeric,text,text,text) to authenticated;

commit;
