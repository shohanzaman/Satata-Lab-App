-- Consumables are now selected explicitly by the receptionist on the invoice form.
-- Safe and additive: this only disables automatic insertion; existing invoice items remain unchanged.
begin;
drop trigger if exists trg_invoice_specimen_consumables on public.invoice_items;
commit;
