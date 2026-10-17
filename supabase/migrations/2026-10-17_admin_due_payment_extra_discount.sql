-- Admin-only extra discount while collecting an existing invoice due.
-- Additive migration: preserves all existing invoice, payment and patient records.
begin;

create table if not exists public.invoice_due_discounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id),
  invoice_id uuid not null references public.invoices(id) on delete restrict,
  amount numeric(12,2) not null check (amount > 0),
  reason text not null check (length(trim(reason)) > 0),
  notes text,
  approved_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create index if not exists idx_invoice_due_discounts_user_invoice_date
  on public.invoice_due_discounts(user_id, invoice_id, created_at desc);

alter table public.invoice_due_discounts enable row level security;
drop policy if exists invoice_due_discounts_select_own on public.invoice_due_discounts;
create policy invoice_due_discounts_select_own
  on public.invoice_due_discounts for select to authenticated
  using (user_id = auth.uid());
grant select on public.invoice_due_discounts to authenticated;

create or replace function public.collect_invoice_due_with_discount(
  p_invoice_id uuid,
  p_payment_amount numeric,
  p_discount_amount numeric default 0,
  p_discount_reason text default null,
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
  v_discount_id uuid;
  v_payment numeric(12,2) := round(coalesce(p_payment_amount,0),2);
  v_discount numeric(12,2) := round(coalesce(p_discount_amount,0),2);
  v_new_paid numeric(12,2);
  v_new_due numeric(12,2);
  v_method text := lower(coalesce(nullif(trim(p_payment_method), ''), 'cash'));
  v_reason text := nullif(trim(coalesce(p_discount_reason,'')),'');
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if not public.lab_is_admin() then raise exception 'Only an administrator can apply an extra due discount'; end if;
  if p_payment_amount is null or v_payment < 0 then raise exception 'Payment amount cannot be negative'; end if;
  if p_discount_amount is null or v_discount < 0 then raise exception 'Discount amount cannot be negative'; end if;
  if v_payment = 0 and v_discount = 0 then raise exception 'Enter a payment or extra discount'; end if;
  if v_method not in ('cash','mobile_banking','card','bank_transfer','other') then raise exception 'Invalid payment method'; end if;
  if v_discount > 0 and v_reason is null then raise exception 'Discount reason is required'; end if;

  select * into v_invoice
    from public.invoices
   where id = p_invoice_id and user_id = v_uid
   for update;
  if not found then raise exception 'Invoice not found or access denied'; end if;
  if coalesce(v_invoice.status,'') = 'cancelled' then raise exception 'Cannot collect payment for a cancelled invoice'; end if;
  if coalesce(v_invoice.due,0) <= 0 then raise exception 'This invoice has no outstanding due'; end if;
  if v_payment + v_discount > v_invoice.due then raise exception 'Payment plus discount cannot exceed outstanding due'; end if;

  v_new_paid := coalesce(v_invoice.paid,0) + v_payment;
  v_new_due := greatest(0,coalesce(v_invoice.due,0)-v_payment-v_discount);

  if v_discount > 0 then
    insert into public.invoice_due_discounts(user_id,invoice_id,amount,reason,notes,approved_by)
    values(v_uid,v_invoice.id,v_discount,v_reason,nullif(trim(coalesce(p_notes,'')),''),v_uid)
    returning id into v_discount_id;
  end if;

  if v_payment > 0 then
    insert into public.invoice_payments(user_id,invoice_id,amount,payment_method,payer_responsibility,reference,notes,received_by)
    values(v_uid,v_invoice.id,v_payment,v_method,
      case when v_invoice.payer_responsibility='referrer' then 'referrer' else 'patient' end,
      nullif(trim(coalesce(p_reference,'')),''),nullif(trim(coalesce(p_notes,'')),''),v_uid)
    returning id into v_payment_id;
  end if;

  update public.invoices
     set paid = v_new_paid,
         due = v_new_due,
         payment_method = case when v_payment > 0 then v_method else payment_method end,
         status = case when v_new_due=0 then 'paid' when v_new_paid>0 then 'partial' else 'open' end
   where id=v_invoice.id and user_id=v_uid;

  insert into public.audit_logs(user_id,action,table_name,record_id,details)
  values(v_uid,'invoice_due_discount_and_payment','invoices',v_invoice.id::text,
    jsonb_build_object('invoice_no',v_invoice.invoice_no,'payment_id',v_payment_id,
      'payment_amount',v_payment,'discount_id',v_discount_id,'discount_amount',v_discount,
      'discount_reason',v_reason,'approved_by',v_uid,'previous_due',v_invoice.due,
      'remaining_due',v_new_due,'payer_responsibility',coalesce(v_invoice.payer_responsibility,'patient')));

  return jsonb_build_object('invoice_id',v_invoice.id,'invoice_no',v_invoice.invoice_no,
    'payment_id',v_payment_id,'discount_id',v_discount_id,'total',v_invoice.total,
    'paid',v_new_paid,'payment_amount',v_payment,'discount_amount',v_discount,
    'due',v_new_due,'status',case when v_new_due=0 then 'paid' when v_new_paid>0 then 'partial' else 'open' end,
    'payer_responsibility',coalesce(v_invoice.payer_responsibility,'patient'));
end;
$$;

revoke all on function public.collect_invoice_due_with_discount(uuid,numeric,numeric,text,text,text,text) from public, anon;
grant execute on function public.collect_invoice_due_with_discount(uuid,numeric,numeric,text,text,text,text) to authenticated;

commit;
