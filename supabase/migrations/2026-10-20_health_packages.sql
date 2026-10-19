-- Health Packages: additive migration. Safe for existing data; does not modify invoices or catalog rows.
create table if not exists public.health_packages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null,
  code text,
  package_price numeric(12,2) not null default 0 check (package_price >= 0),
  active boolean not null default true,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, code)
);
create table if not exists public.health_package_tests (
  id uuid primary key default gen_random_uuid(),
  package_id uuid not null references public.health_packages(id) on delete cascade,
  test_id uuid not null references public.test_catalog(id) on delete restrict,
  quantity integer not null default 1 check (quantity between 1 and 99),
  catalog_price_snapshot numeric(12,2) not null default 0,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  unique (package_id, test_id)
);
create index if not exists health_packages_user_active_idx on public.health_packages(user_id, active);
create index if not exists health_package_tests_package_idx on public.health_package_tests(package_id, sort_order);
alter table public.health_packages enable row level security;
alter table public.health_package_tests enable row level security;
drop policy if exists health_packages_select_own on public.health_packages;
create policy health_packages_select_own on public.health_packages for select to authenticated using (user_id = auth.uid() or active = true);
drop policy if exists health_packages_insert_own on public.health_packages;
create policy health_packages_insert_own on public.health_packages for insert to authenticated with check (user_id = auth.uid());
drop policy if exists health_packages_update_own on public.health_packages;
create policy health_packages_update_own on public.health_packages for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists health_packages_delete_own on public.health_packages;
create policy health_packages_delete_own on public.health_packages for delete to authenticated using (user_id = auth.uid());
drop policy if exists health_package_tests_select_own on public.health_package_tests;
create policy health_package_tests_select_own on public.health_package_tests for select to authenticated using (exists (select 1 from public.health_packages p where p.id = package_id and (p.user_id = auth.uid() or p.active = true)));
drop policy if exists health_package_tests_insert_own on public.health_package_tests;
create policy health_package_tests_insert_own on public.health_package_tests for insert to authenticated with check (exists (select 1 from public.health_packages p where p.id = package_id and p.user_id = auth.uid()));
drop policy if exists health_package_tests_update_own on public.health_package_tests;
create policy health_package_tests_update_own on public.health_package_tests for update to authenticated using (exists (select 1 from public.health_packages p where p.id = package_id and p.user_id = auth.uid())) with check (exists (select 1 from public.health_packages p where p.id = package_id and p.user_id = auth.uid()));
drop policy if exists health_package_tests_delete_own on public.health_package_tests;
create policy health_package_tests_delete_own on public.health_package_tests for delete to authenticated using (exists (select 1 from public.health_packages p where p.id = package_id and p.user_id = auth.uid()));
