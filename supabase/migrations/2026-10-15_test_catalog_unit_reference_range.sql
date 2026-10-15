-- Add optional per-test unit and reference range fields.
-- Additive only: preserves all existing catalog and invoice data.
alter table public.test_catalog
  add column if not exists unit text,
  add column if not exists reference_range text;
