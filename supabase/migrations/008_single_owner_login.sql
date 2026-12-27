-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 008: Strict Single-Owner Login (Server-Side bcrypt Verification)
-- No credentials or hashes are stored in frontend code or committed here.
-- ============================================================================

-- 1. Enforce mathematically that public.owners can only ever contain ONE row.
alter table public.owners
  add column if not exists is_singleton boolean not null default true;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'owners_single_row_check'
  ) then
    alter table public.owners add constraint owners_single_row_check check (is_singleton = true);
  end if;
  if not exists (
    select 1 from pg_constraint where conname = 'owners_single_row_unique'
  ) then
    alter table public.owners add constraint owners_single_row_unique unique (is_singleton);
  end if;
end $$;

-- 2. Private server-side owner credentials table (single row, no client access).
create table if not exists public.owner_credentials (
  id smallint primary key default 1 check (id = 1),
  owner_id uuid not null unique references public.owners(id) on delete cascade,
  username citext not null unique,
  password_hash text not null,
  failed_attempts integer not null default 0 check (failed_attempts >= 0),
  locked_until timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.owner_credentials enable row level security;
revoke all on table public.owner_credentials from public, anon, authenticated;

-- 3. Server-side login verifier (rate-limited, bcrypt via pgcrypto in extensions).
create or replace function public.verify_owner_login(
  p_username text,
  p_password text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_cred public.owner_credentials%rowtype;
  v_owner public.owners%rowtype;
  v_clean_user text;
begin
  v_clean_user := btrim(coalesce(p_username, ''));

  if v_clean_user = '' or coalesce(p_password, '') = '' then
    return jsonb_build_object('ok', false, 'error', 'Username and password are required.');
  end if;

  select * into v_cred
  from public.owner_credentials
  where id = 1
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'Owner login is not configured.');
  end if;

  if v_cred.locked_until is not null and v_cred.locked_until > now() then
    return jsonb_build_object(
      'ok', false,
      'error', 'Too many failed attempts. Please try again in a few minutes.'
    );
  end if;

  if v_cred.username = v_clean_user::citext
     and extensions.crypt(p_password, v_cred.password_hash) = v_cred.password_hash then
    update public.owner_credentials
    set failed_attempts = 0, locked_until = null, updated_at = now()
    where id = 1;

    select * into v_owner from public.owners where id = v_cred.owner_id;

    return jsonb_build_object(
      'ok', true,
      'owner', jsonb_build_object(
        'id', v_owner.id,
        'fullName', v_owner.full_name,
        'username', v_cred.username::text
      )
    );
  end if;

  update public.owner_credentials
  set failed_attempts = case when failed_attempts + 1 >= 5 then 0 else failed_attempts + 1 end,
      locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' else locked_until end,
      updated_at = now()
  where id = 1;

  return jsonb_build_object('ok', false, 'error', 'Invalid owner username or password.');
end;
$$;

revoke execute on function public.verify_owner_login(text, text) from public;
grant execute on function public.verify_owner_login(text, text) to anon, authenticated;
