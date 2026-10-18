-- Admin approval and one-time PIN gate for newly registered staff.
-- Existing profiles are preserved and remain approved; new profiles default to pending.
begin;

-- Preserve existing profiles on first install only; never auto-approve pending users on reruns.
do $approval_migration$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='user_profiles'
      and column_name='approved'
  ) then
    alter table public.user_profiles add column approved boolean not null default false;
    update public.user_profiles set approved = true;
  end if;
end;
$approval_migration$;

create table if not exists public.lab_user_verification_codes (
  user_id uuid primary key references auth.users(id) on delete cascade,
  code_hash text not null check (code_hash ~ '^[a-f0-9]{64}$'),
  expires_at timestamptz not null,
  used_at timestamptz,
  attempts smallint not null default 0 check (attempts >= 0),
  generated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now()
);

alter table public.lab_user_verification_codes enable row level security;
-- No direct table policies: only the security-definer RPCs below can use this table.

create or replace function public.admin_generate_lab_user_code(
  p_user_id uuid,
  p_code_hash text
) returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
declare
  v_approved boolean;
  v_active boolean;
  v_expires timestamptz := now() + interval '10 minutes';
begin
  if not public.lab_is_admin() then
    raise exception 'Only an administrator can generate verification codes';
  end if;
  if p_user_id is null or p_user_id = auth.uid() then
    raise exception 'Choose a different staff account';
  end if;
  if p_code_hash is null or p_code_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'Invalid code hash';
  end if;

  select approved, active into v_approved, v_active
  from public.user_profiles where id = p_user_id for update;
  if not found then raise exception 'Staff profile not found'; end if;
  if v_approved then raise exception 'This account is already approved'; end if;
  if not v_active then raise exception 'Activate this account before generating a code'; end if;

  insert into public.lab_user_verification_codes
    (user_id, code_hash, expires_at, used_at, attempts, generated_by, updated_at)
  values
    (p_user_id, p_code_hash, v_expires, null, 0, auth.uid(), now())
  on conflict (user_id) do update set
    code_hash = excluded.code_hash,
    expires_at = excluded.expires_at,
    used_at = null,
    attempts = 0,
    generated_by = excluded.generated_by,
    updated_at = now();

  return v_expires;
end;
$$;

create or replace function public.verify_lab_user_code(p_code_hash text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code public.lab_user_verification_codes%rowtype;
  v_approved boolean;
  v_active boolean;
begin
  if auth.uid() is null or p_code_hash is null or p_code_hash !~ '^[a-f0-9]{64}$' then
    return false;
  end if;

  select approved, active into v_approved, v_active
  from public.user_profiles where id = auth.uid() for update;
  if not found or not v_active then return false; end if;
  if v_approved then return true; end if;

  select * into v_code
  from public.lab_user_verification_codes
  where user_id = auth.uid()
  for update;
  if not found or v_code.used_at is not null or v_code.expires_at <= now() or v_code.attempts >= 5 then
    return false;
  end if;

  if v_code.code_hash <> p_code_hash then
    update public.lab_user_verification_codes
      set attempts = attempts + 1, updated_at = now()
      where user_id = auth.uid();
    return false;
  end if;

  update public.lab_user_verification_codes
    set used_at = now(), updated_at = now()
    where user_id = auth.uid() and used_at is null;

  update public.user_profiles
    set approved = true, updated_at = now()
    where id = auth.uid() and active = true;

  return found;
end;
$$;

revoke all on function public.admin_generate_lab_user_code(uuid, text) from public;
revoke all on function public.verify_lab_user_code(text) from public;
grant execute on function public.admin_generate_lab_user_code(uuid, text) to authenticated;
grant execute on function public.verify_lab_user_code(text) to authenticated;

-- Pending users cannot pass permission checks at the database boundary.
create or replace function public.lab_has_permission(p_permission text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_role text;
  v_active boolean;
  v_approved boolean;
  v_override jsonb;
  v_permissions jsonb;
begin
  if auth.uid() is null or nullif(trim(p_permission),'') is null then return false; end if;
  select coalesce(custom_role,role::text), active, approved, permissions_override
    into v_role, v_active, v_approved, v_override
  from public.user_profiles where id = auth.uid();
  if not found or not v_active or not v_approved then return false; end if;
  if v_role = 'admin' then return true; end if;
  if v_override is not null then
    return coalesce((v_override->>p_permission)::boolean, false);
  end if;
  select permissions into v_permissions
  from public.lab_role_templates where role_key = v_role;
  return coalesce((v_permissions->>p_permission)::boolean, false);
exception when invalid_text_representation then
  return false;
end;
$$;
grant execute on function public.lab_has_permission(text) to authenticated;

commit;
