-- Add invoice payer responsibility and a narrowly scoped RPC for reception users.
-- Additive and repeatable; existing invoices default to patient responsibility.
alter table public.invoices
  add column if not exists payer_responsibility text not null default 'patient'
  check (payer_responsibility in ('patient','referrer'));

create or replace function public.set_invoice_payer_responsibility(
  p_invoice_id uuid,
  p_payer_responsibility text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;
  if p_payer_responsibility not in ('patient','referrer') then
    raise exception 'Invalid payer responsibility';
  end if;
  update public.invoices
     set payer_responsibility = p_payer_responsibility
   where id = p_invoice_id
     and user_id = v_uid;
  if not found then
    raise exception 'Invoice not found or access denied';
  end if;
end;
$$;

revoke all on function public.set_invoice_payer_responsibility(uuid,text) from public;
grant execute on function public.set_invoice_payer_responsibility(uuid,text) to authenticated;
