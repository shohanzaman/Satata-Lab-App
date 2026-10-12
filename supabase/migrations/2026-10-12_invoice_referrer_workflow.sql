-- Additive payer-responsibility support for invoice and referrer statements.
alter table public.invoices add column if not exists payer_responsibility text not null default 'patient'
  check (payer_responsibility in ('patient','referrer'));
create index if not exists idx_invoices_referrer_statement on public.invoices(user_id,payer_responsibility,created_at desc);

create or replace function public.set_invoice_payer_responsibility(p_invoice_id uuid,p_payer_responsibility text)
returns boolean
language plpgsql
security definer
set search_path=public
as $$
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if p_payer_responsibility not in ('patient','referrer') then raise exception 'Invalid payment responsibility'; end if;
 update public.invoices
   set payer_responsibility=p_payer_responsibility
   where id=p_invoice_id and user_id=auth.uid();
 if not found then raise exception 'Invoice not found or access denied'; end if;
 return true;
end $$;
revoke all on function public.set_invoice_payer_responsibility(uuid,text) from public, anon;
grant execute on function public.set_invoice_payer_responsibility(uuid,text) to authenticated;
