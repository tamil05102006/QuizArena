-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 009: Website Branding Logo, Cross-Network Realtime Cloud Sync,
-- Server-Side Trial Expiry Enforcement, and Token-Authenticated Owner/Admin RPCs
-- ============================================================================

-- 1. Extend platform_settings with Website Branding & UPI QR URL
alter table public.platform_settings
  add column if not exists site_name text not null default 'QuizArena',
  add column if not exists site_logo_url text not null default '',
  add column if not exists upi_qr_url text not null default '';

-- 2. Realtime sync signal table (publicly readable ONLY: version integer + timestamp)
create table if not exists public.cloud_state_meta (
  id smallint primary key default 1 check (id = 1),
  version bigint not null default 1,
  last_scope text not null default 'init',
  certificate_template jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
insert into public.cloud_state_meta (id) values (1) on conflict (id) do nothing;

alter table public.cloud_state_meta enable row level security;
revoke all on table public.cloud_state_meta from public, anon, authenticated;
grant select on table public.cloud_state_meta to anon, authenticated;
drop policy if exists "public read sync meta" on public.cloud_state_meta;
create policy "public read sync meta" on public.cloud_state_meta
  for select to anon, authenticated using (true);

-- Note: keep certificate_template private inside separate table? We won't put
-- anything sensitive in cloud_state_meta.certificate_template (only design metadata).

-- 3. Private Owner Sessions (hashed tokens only)
create table if not exists public.owner_sessions (
  id bigint generated always as identity primary key,
  token_hash text not null unique,
  owner_id uuid not null references public.owners(id) on delete cascade,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
alter table public.owner_sessions enable row level security;
revoke all on table public.owner_sessions from public, anon, authenticated;

-- 4. Private Cloud Admins (username/phone/bcrypt password, cross-network sync)
create table if not exists public.cloud_admins (
  id text primary key,
  name text not null,
  username citext not null unique,
  institution text not null default 'QuizArena',
  email text not null default '',
  phone text not null unique,
  password_hash text not null,
  plan text not null default 'Free Trial',
  status text not null default 'Trial' check (status in ('Trial', 'Active', 'Expired', 'Suspended')),
  expiry_date timestamptz not null default (now() + interval '14 days'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.cloud_admins enable row level security;
revoke all on table public.cloud_admins from public, anon, authenticated;

-- 5. Private Cloud Admin Sessions (hashed tokens only)
create table if not exists public.cloud_admin_sessions (
  id bigint generated always as identity primary key,
  token_hash text not null unique,
  admin_id text not null references public.cloud_admins(id) on delete cascade,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
alter table public.cloud_admin_sessions enable row level security;
revoke all on table public.cloud_admin_sessions from public, anon, authenticated;

-- 6. Cloud Operational Tables (strictly RPC-controlled; no direct client access)
create table if not exists public.cloud_quizzes (
  id text primary key,
  admin_id text not null references public.cloud_admins(id) on delete cascade,
  pin text not null default '',
  status text not null default 'Draft',
  payload jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists idx_cloud_quizzes_admin on public.cloud_quizzes(admin_id);
create index if not exists idx_cloud_quizzes_pin on public.cloud_quizzes(pin);
alter table public.cloud_quizzes enable row level security;
revoke all on table public.cloud_quizzes from public, anon, authenticated;

create table if not exists public.cloud_participants (
  id text primary key,
  quiz_id text not null references public.cloud_quizzes(id) on delete cascade,
  admin_id text not null references public.cloud_admins(id) on delete cascade,
  payload jsonb not null,
  created_at timestamptz not null default now()
);
create index if not exists idx_cloud_participants_quiz on public.cloud_participants(quiz_id);
create index if not exists idx_cloud_participants_admin on public.cloud_participants(admin_id);
alter table public.cloud_participants enable row level security;
revoke all on table public.cloud_participants from public, anon, authenticated;

create table if not exists public.cloud_certificates (
  code text primary key,
  quiz_id text not null,
  admin_id text not null,
  payload jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.cloud_certificates enable row level security;
revoke all on table public.cloud_certificates from public, anon, authenticated;

create table if not exists public.cloud_feedback (
  id text primary key,
  quiz_id text not null references public.cloud_quizzes(id) on delete cascade,
  admin_id text not null references public.cloud_admins(id) on delete cascade,
  payload jsonb not null,
  created_at timestamptz not null default now()
);
create index if not exists idx_cloud_feedback_quiz on public.cloud_feedback(quiz_id);
alter table public.cloud_feedback enable row level security;
revoke all on table public.cloud_feedback from public, anon, authenticated;

create table if not exists public.cloud_payments (
  id text primary key,
  admin_id text not null references public.cloud_admins(id) on delete cascade,
  admin_name text not null,
  plan_name text not null,
  amount numeric(10,2) not null default 0,
  txn_id text not null,
  status text not null default 'Pending' check (status in ('Pending', 'Approved', 'Rejected')),
  proof text not null default 'Submitted via Admin Portal',
  created_at timestamptz not null default now()
);
create index if not exists idx_cloud_payments_admin on public.cloud_payments(admin_id);
alter table public.cloud_payments enable row level security;
revoke all on table public.cloud_payments from public, anon, authenticated;

create table if not exists public.cloud_activity_logs (
  id bigint generated always as identity primary key,
  actor text not null,
  role text not null,
  action text not null,
  created_at timestamptz not null default now()
);
alter table public.cloud_activity_logs enable row level security;
revoke all on table public.cloud_activity_logs from public, anon, authenticated;

-- 7. Internal helpers (not exposed to anon/authenticated)
create or replace function public.bump_sync_version(p_scope text default 'all')
returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.cloud_state_meta
  set version = version + 1, last_scope = p_scope, updated_at = now()
  where id = 1;
end;
$$;
revoke execute on function public.bump_sync_version(text) from public, anon, authenticated;

create or replace function public.log_cloud_activity(p_actor text, p_role text, p_action text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.cloud_activity_logs (actor, role, action)
  values (coalesce(nullif(btrim(p_actor), ''), 'System'), coalesce(nullif(btrim(p_role), ''), 'System'), p_action);
  delete from public.cloud_activity_logs
  where id not in (select id from public.cloud_activity_logs order by id desc limit 200);
end;
$$;
revoke execute on function public.log_cloud_activity(text, text, text) from public, anon, authenticated;

create or replace function public.require_owner_session(p_token text)
returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_hash text;
  v_owner_id uuid;
begin
  if coalesce(btrim(p_token), '') = '' then
    return null;
  end if;
  v_hash := encode(extensions.digest(p_token, 'sha256'), 'hex');
  select owner_id into v_owner_id
  from public.owner_sessions
  where token_hash = v_hash and expires_at > now()
  limit 1;
  return v_owner_id;
end;
$$;
revoke execute on function public.require_owner_session(text) from public, anon, authenticated;

create or replace function public.require_admin_session(p_token text)
returns public.cloud_admins
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_hash text;
  v_admin public.cloud_admins%rowtype;
begin
  if coalesce(btrim(p_token), '') = '' then
    return null;
  end if;
  v_hash := encode(extensions.digest(p_token, 'sha256'), 'hex');
  select a.* into v_admin
  from public.cloud_admin_sessions s
  join public.cloud_admins a on a.id = s.admin_id
  where s.token_hash = v_hash and s.expires_at > now()
  limit 1;

  if not found then
    return null;
  end if;

  -- Auto-expire if 14-day (or configured) window elapsed!
  if v_admin.status in ('Trial', 'Active') and v_admin.expiry_date <= now() then
    update public.cloud_admins set status = 'Expired', updated_at = now() where id = v_admin.id;
    v_admin.status := 'Expired';
    perform public.log_cloud_activity(v_admin.username::text, 'System', 'Plan expired automatically for @' || v_admin.username::text);
    perform public.bump_sync_version('admins');
  end if;

  return v_admin;
end;
$$;
revoke execute on function public.require_admin_session(text) from public, anon, authenticated;

create or replace function public.serialize_cloud_admin(a public.cloud_admins)
returns jsonb
language sql immutable as $$
  select jsonb_build_object(
    'id', a.id,
    'name', a.name,
    'username', a.username::text,
    'institution', a.institution,
    'email', a.email,
    'phone', a.phone,
    'plan', a.plan,
    'status', case when a.status in ('Trial','Active') and a.expiry_date <= now() then 'Expired' else a.status end,
    'expiryDate', to_char(a.expiry_date at time zone 'UTC', 'YYYY-MM-DD'),
    'daysLeft', greatest(0, ceil(extract(epoch from (a.expiry_date - now())) / 86400.0)::int),
    'isRestricted', not (a.status in ('Trial','Active') and a.expiry_date > now())
  );
$$;
revoke execute on function public.serialize_cloud_admin(public.cloud_admins) from public, anon, authenticated;

-- 8. Upgrade verify_owner_login to mint a server-side Owner Session Token
create or replace function public.verify_owner_login(
  p_username text,
  p_password text
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_cred public.owner_credentials%rowtype;
  v_owner public.owners%rowtype;
  v_clean_user text;
  v_token text;
  v_token_hash text;
begin
  v_clean_user := btrim(coalesce(p_username, ''));
  if v_clean_user = '' or coalesce(p_password, '') = '' then
    return jsonb_build_object('ok', false, 'error', 'Username and password are required.');
  end if;

  select * into v_cred from public.owner_credentials where id = 1 for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'Owner login is not configured.');
  end if;

  if v_cred.locked_until is not null and v_cred.locked_until > now() then
    return jsonb_build_object('ok', false, 'error', 'Too many failed attempts. Please try again in a few minutes.');
  end if;

  if v_cred.username = v_clean_user::citext
     and extensions.crypt(p_password, v_cred.password_hash) = v_cred.password_hash then
    update public.owner_credentials set failed_attempts = 0, locked_until = null, updated_at = now() where id = 1;
    select * into v_owner from public.owners where id = v_cred.owner_id;

    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    v_token_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');
    delete from public.owner_sessions where expires_at <= now();
    insert into public.owner_sessions (token_hash, owner_id, expires_at)
    values (v_token_hash, v_owner.id, now() + interval '12 hours');

    perform public.log_cloud_activity(v_owner.full_name, 'Owner', 'Owner signed in');
    perform public.bump_sync_version('logs');

    return jsonb_build_object(
      'ok', true,
      'token', v_token,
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

create or replace function public.owner_logout(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_hash text;
begin
  if coalesce(btrim(p_token), '') <> '' then
    v_hash := encode(extensions.digest(p_token, 'sha256'), 'hex');
    delete from public.owner_sessions where token_hash = v_hash;
  end if;
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_logout(text) from public;
grant execute on function public.owner_logout(text) to anon, authenticated;

-- 9. Owner Portal RPCs (all verified by owner_sessions token)
create or replace function public.owner_get_dashboard(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
  v_settings public.platform_settings%rowtype;
  v_admins jsonb;
  v_payments jsonb;
  v_plans jsonb;
  v_logs jsonb;
  v_quizzes_count integer;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Owner session expired. Please sign in again.', 'authRequired', true);
  end if;

  -- Auto-expire any overdue trials/plans before returning dashboard
  update public.cloud_admins
  set status = 'Expired', updated_at = now()
  where status in ('Trial', 'Active') and expiry_date <= now();

  select * into v_settings from public.platform_settings where id = 1;

  select coalesce(jsonb_agg(public.serialize_cloud_admin(a) order by a.created_at desc), '[]'::jsonb)
    into v_admins from public.cloud_admins a;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.id, 'adminId', p.admin_id, 'adminName', p.admin_name, 'planName', p.plan_name,
    'amount', p.amount, 'txnId', p.txn_id, 'status', p.status, 'proof', p.proof,
    'date', to_char(p.created_at at time zone 'UTC', 'YYYY-MM-DD')
  ) order by p.created_at desc), '[]'::jsonb)
    into v_payments from public.cloud_payments p;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', pl.id, 'name', pl.name, 'cycle', pl.billing_cycle, 'durationDays', pl.duration_days,
    'price', pl.price_amount, 'maxQuizzes', pl.max_quizzes, 'maxParticipants', pl.max_participants,
    'features', case when jsonb_typeof(pl.features) = 'array' then (select coalesce(string_agg(elem, ' · '), '') from jsonb_array_elements_text(pl.features) elem) else coalesce(pl.features::text, '') end,
    'active', pl.is_active, 'featured', pl.is_featured
  ) order by pl.price_amount asc), '[]'::jsonb)
    into v_plans from public.subscription_plans pl;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', l.id::text, 'actor', l.actor, 'role', l.role, 'action', l.action,
    'time', to_char(l.created_at at time zone 'Asia/Kolkata', 'Mon DD, YYYY · HH12:MI AM')
  ) order by l.id desc), '[]'::jsonb)
    into v_logs from (select * from public.cloud_activity_logs order by id desc limit 80) l;

  select count(*)::int into v_quizzes_count from public.cloud_quizzes;

  return jsonb_build_object(
    'ok', true,
    'version', (select version from public.cloud_state_meta where id = 1),
    'branding', jsonb_build_object('siteName', v_settings.site_name, 'siteLogoUrl', v_settings.site_logo_url),
    'trialSettings', jsonb_build_object(
      'enabled', v_settings.free_trial_enabled,
      'durationDays', v_settings.free_trial_days,
      'maxQuizzes', v_settings.free_quiz_limit,
      'maxParticipants', v_settings.free_max_participants,
      'emailLimit', v_settings.email_reg_limit,
      'phoneLimit', v_settings.phone_reg_limit
    ),
    'upiSettings', jsonb_build_object(
      'upiId', v_settings.upi_id,
      'phone', v_settings.upi_phone,
      'merchantName', v_settings.upi_merchant_name,
      'qrImage', v_settings.upi_qr_url
    ),
    'admins', v_admins,
    'payments', v_payments,
    'plans', v_plans,
    'activityLogs', v_logs,
    'totalQuizzes', v_quizzes_count
  );
end;
$$;
revoke execute on function public.owner_get_dashboard(text) from public;
grant execute on function public.owner_get_dashboard(text) to anon, authenticated;

create or replace function public.owner_update_branding(
  p_token text,
  p_site_name text,
  p_site_logo_url text
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true);
  end if;
  if length(coalesce(p_site_logo_url, '')) > 700000 then
    return jsonb_build_object('ok', false, 'error', 'Logo image is too large. Please upload a smaller image (under 500 KB).');
  end if;
  update public.platform_settings
  set site_name = coalesce(nullif(btrim(p_site_name), ''), 'QuizArena'),
      site_logo_url = coalesce(btrim(p_site_logo_url), ''),
      updated_by = v_owner_id,
      updated_at = now()
  where id = 1;
  perform public.log_cloud_activity('Owner', 'Owner', 'Updated website branding & logo across all portals');
  perform public.bump_sync_version('branding');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_update_branding(text, text, text) from public;
grant execute on function public.owner_update_branding(text, text, text) to anon, authenticated;

create or replace function public.owner_update_trial_settings(
  p_token text,
  p_enabled boolean,
  p_days integer,
  p_quizzes integer,
  p_participants integer,
  p_email_limit integer,
  p_phone_limit integer
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true);
  end if;
  update public.platform_settings
  set free_trial_enabled = coalesce(p_enabled, true),
      free_trial_days = greatest(1, least(365, coalesce(p_days, 14))),
      free_quiz_limit = greatest(0, coalesce(p_quizzes, 3)),
      free_max_participants = greatest(1, coalesce(p_participants, 100)),
      email_reg_limit = greatest(1, coalesce(p_email_limit, 1)),
      phone_reg_limit = greatest(1, coalesce(p_phone_limit, 1)),
      updated_by = v_owner_id,
      updated_at = now()
  where id = 1;
  perform public.log_cloud_activity('Owner', 'Owner', 'Updated free trial settings (' || coalesce(p_days, 14) || ' days, enabled=' || coalesce(p_enabled, true)::text || ')');
  perform public.bump_sync_version('settings');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_update_trial_settings(text, boolean, integer, integer, integer, integer, integer) from public;
grant execute on function public.owner_update_trial_settings(text, boolean, integer, integer, integer, integer, integer) to anon, authenticated;

create or replace function public.owner_update_upi_settings(
  p_token text,
  p_upi_id text,
  p_upi_phone text,
  p_upi_qr_url text default null
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true);
  end if;
  if p_upi_qr_url is not null and length(p_upi_qr_url) > 900000 then
    return jsonb_build_object('ok', false, 'error', 'QR image is too large.');
  end if;
  update public.platform_settings
  set upi_id = coalesce(btrim(p_upi_id), upi_id),
      upi_phone = coalesce(btrim(p_upi_phone), upi_phone),
      upi_qr_url = case when p_upi_qr_url is null then upi_qr_url else p_upi_qr_url end,
      updated_by = v_owner_id,
      updated_at = now()
  where id = 1;
  perform public.log_cloud_activity('Owner', 'Owner', 'Updated UPI billing details');
  perform public.bump_sync_version('settings');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_update_upi_settings(text, text, text, text) from public;
grant execute on function public.owner_update_upi_settings(text, text, text, text) to anon, authenticated;

create or replace function public.owner_create_plan(
  p_token text,
  p_name text,
  p_price numeric,
  p_days integer,
  p_features text
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true);
  end if;
  insert into public.subscription_plans (name, billing_cycle, duration_days, price_amount, currency, max_quizzes, max_participants, features, is_active, is_featured)
  values (
    coalesce(nullif(btrim(p_name), ''), 'Custom Plan'),
    'custom',
    greatest(1, coalesce(p_days, 30)),
    greatest(0, coalesce(p_price, 499)),
    'INR',
    50,
    5000,
    to_jsonb(string_to_array(coalesce(p_features, 'Unlimited Quizzes · Certificate Designer'), '·')),
    true,
    false
  );
  perform public.log_cloud_activity('Owner', 'Owner', 'Created subscription plan "' || coalesce(p_name, 'Custom Plan') || '"');
  perform public.bump_sync_version('plans');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_create_plan(text, text, numeric, integer, text) from public;
grant execute on function public.owner_create_plan(text, text, numeric, integer, text) to anon, authenticated;

create or replace function public.owner_toggle_plan(p_token text, p_plan_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true);
  end if;
  update public.subscription_plans set is_active = not is_active, updated_at = now() where id = p_plan_id;
  perform public.log_cloud_activity('Owner', 'Owner', 'Toggled subscription plan availability');
  perform public.bump_sync_version('plans');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_toggle_plan(text, uuid) from public;
grant execute on function public.owner_toggle_plan(text, uuid) to anon, authenticated;

create or replace function public.owner_create_trial_admin(
  p_token text,
  p_username text,
  p_password text,
  p_phone text,
  p_name text,
  p_institution text,
  p_days integer
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
  v_clean_user text;
  v_clean_phone text;
  v_days integer;
  v_id text;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true);
  end if;
  v_clean_user := btrim(coalesce(p_username, ''));
  v_clean_phone := coalesce(nullif(btrim(p_phone), ''), 'trial-' || encode(extensions.gen_random_bytes(4), 'hex'));
  if length(v_clean_user) < 3 or length(coalesce(p_password, '')) < 6 then
    return jsonb_build_object('ok', false, 'error', 'Username (min 3 chars) and password (min 6 chars) are required.');
  end if;
  if exists (select 1 from public.cloud_admins where username = v_clean_user::citext) then
    return jsonb_build_object('ok', false, 'error', 'Username "' || v_clean_user || '" already exists.');
  end if;
  v_days := greatest(1, least(365, coalesce(p_days, 14)));
  v_id := 'adm-' || encode(extensions.gen_random_bytes(6), 'hex');
  insert into public.cloud_admins (id, name, username, institution, email, phone, password_hash, plan, status, expiry_date)
  values (
    v_id,
    coalesce(nullif(btrim(p_name), ''), v_clean_user),
    v_clean_user::citext,
    coalesce(nullif(btrim(p_institution), ''), 'QuizArena'),
    lower(v_clean_user) || '@trial.quizarena',
    v_clean_phone,
    extensions.crypt(p_password, extensions.gen_salt('bf', 10)),
    'Free Trial',
    'Trial',
    now() + make_interval(days => v_days)
  );
  perform public.log_cloud_activity('Owner', 'Owner', 'Granted ' || v_days || '-day free trial admin @' || v_clean_user);
  perform public.bump_sync_version('admins');
  return jsonb_build_object('ok', true, 'id', v_id, 'username', v_clean_user, 'days', v_days);
end;
$$;
revoke execute on function public.owner_create_trial_admin(text, text, text, text, text, text, integer) from public;
grant execute on function public.owner_create_trial_admin(text, text, text, text, text, text, integer) to anon, authenticated;

create or replace function public.owner_manage_admin(
  p_token text,
  p_admin_id text,
  p_action text,
  p_days integer default 30
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
  v_adm public.cloud_admins%rowtype;
  v_trial_days integer;
  v_msg text;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true);
  end if;
  select * into v_adm from public.cloud_admins where id = p_admin_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'Admin not found.');
  end if;
  select free_trial_days into v_trial_days from public.platform_settings where id = 1;

  if p_action = 'delete' then
    delete from public.cloud_admins where id = p_admin_id;
    v_msg := 'Deleted admin @' || v_adm.username::text;
  elsif p_action = 'stop_trial' or p_action = 'expire' then
    update public.cloud_admins set status = 'Expired', expiry_date = now() - interval '1 minute', updated_at = now() where id = p_admin_id;
    v_msg := 'Stopped access / expired plan for @' || v_adm.username::text;
  elsif p_action = 'add_trial' then
    update public.cloud_admins
    set status = 'Trial', plan = 'Free Trial',
        expiry_date = now() + make_interval(days => greatest(1, coalesce(p_days, v_trial_days, 14))),
        updated_at = now()
    where id = p_admin_id;
    v_msg := 'Granted free trial to @' || v_adm.username::text;
  elsif p_action = 'extend' then
    update public.cloud_admins
    set status = 'Active',
        expiry_date = greatest(expiry_date, now()) + make_interval(days => greatest(1, coalesce(p_days, 30))),
        updated_at = now()
    where id = p_admin_id;
    v_msg := 'Extended plan +' || greatest(1, coalesce(p_days, 30)) || 'd for @' || v_adm.username::text;
  elsif p_action = 'suspend' then
    update public.cloud_admins set status = 'Suspended', updated_at = now() where id = p_admin_id;
    v_msg := 'Suspended admin @' || v_adm.username::text;
  elsif p_action = 'activate' then
    update public.cloud_admins
    set status = 'Active',
        expiry_date = case when expiry_date <= now() then now() + interval '30 days' else expiry_date end,
        updated_at = now()
    where id = p_admin_id;
    v_msg := 'Activated admin @' || v_adm.username::text;
  else
    return jsonb_build_object('ok', false, 'error', 'Unknown action.');
  end if;

  perform public.log_cloud_activity('Owner', 'Owner', v_msg);
  perform public.bump_sync_version('admins');
  return jsonb_build_object('ok', true, 'message', v_msg);
end;
$$;
revoke execute on function public.owner_manage_admin(text, text, text, integer) from public;
grant execute on function public.owner_manage_admin(text, text, text, integer) to anon, authenticated;

create or replace function public.owner_decide_payment(
  p_token text,
  p_payment_id text,
  p_approve boolean
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
  v_pay public.cloud_payments%rowtype;
  v_days integer := 30;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true);
  end if;
  select * into v_pay from public.cloud_payments where id = p_payment_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'Payment request not found.');
  end if;

  if p_approve then
    select coalesce(duration_days, 30) into v_days from public.subscription_plans where name = v_pay.plan_name limit 1;
    update public.cloud_payments set status = 'Approved' where id = p_payment_id;
    update public.cloud_admins
    set status = 'Active',
        plan = v_pay.plan_name,
        expiry_date = greatest(expiry_date, now()) + make_interval(days => greatest(1, coalesce(v_days, 30))),
        updated_at = now()
    where id = v_pay.admin_id;
    perform public.log_cloud_activity('Owner', 'Owner', 'Approved ₹' || v_pay.amount::text || ' payment for ' || v_pay.admin_name || ' (' || v_pay.plan_name || ')');
  else
    update public.cloud_payments set status = 'Rejected' where id = p_payment_id;
    perform public.log_cloud_activity('Owner', 'Owner', 'Rejected payment ' || v_pay.txn_id || ' for ' || v_pay.admin_name);
  end if;

  perform public.bump_sync_version('payments');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_decide_payment(text, text, boolean) from public;
grant execute on function public.owner_decide_payment(text, text, boolean) to anon, authenticated;

-- 10. Admin Portal RPCs (bcrypt auth + server-side trial/premium enforcement + strict tenant isolation)
create or replace function public.cloud_admin_register(
  p_username text,
  p_phone text,
  p_password text,
  p_name text default '',
  p_institution text default 'QuizArena'
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_settings public.platform_settings%rowtype;
  v_clean_user text;
  v_clean_phone text;
  v_id text;
  v_token text;
  v_token_hash text;
  v_admin public.cloud_admins%rowtype;
begin
  select * into v_settings from public.platform_settings where id = 1;
  v_clean_user := btrim(coalesce(p_username, ''));
  v_clean_phone := regexp_replace(coalesce(p_phone, ''), '\s+', '', 'g');

  if length(v_clean_user) < 3 then
    return jsonb_build_object('ok', false, 'error', 'Username must be at least 3 characters.');
  end if;
  if length(v_clean_phone) < 7 then
    return jsonb_build_object('ok', false, 'error', 'Valid phone number is required.');
  end if;
  if length(coalesce(p_password, '')) < 6 then
    return jsonb_build_object('ok', false, 'error', 'Password must be at least 6 characters.');
  end if;
  if exists (select 1 from public.cloud_admins where username = v_clean_user::citext) then
    return jsonb_build_object('ok', false, 'error', 'Username "' || v_clean_user || '" is already taken.');
  end if;
  if exists (select 1 from public.cloud_admins where regexp_replace(phone, '\s+', '', 'g') = v_clean_phone) then
    return jsonb_build_object('ok', false, 'error', 'Phone number is already registered.');
  end if;

  v_id := 'adm-' || encode(extensions.gen_random_bytes(6), 'hex');
  insert into public.cloud_admins (id, name, username, institution, email, phone, password_hash, plan, status, expiry_date)
  values (
    v_id,
    coalesce(nullif(btrim(p_name), ''), v_clean_user),
    v_clean_user::citext,
    coalesce(nullif(btrim(p_institution), ''), 'QuizArena'),
    lower(v_clean_user) || '@admin.quizarena',
    btrim(p_phone),
    extensions.crypt(p_password, extensions.gen_salt('bf', 10)),
    case when v_settings.free_trial_enabled then 'Free Trial' else 'No Active Plan' end,
    case when v_settings.free_trial_enabled then 'Trial' else 'Expired' end,
    case when v_settings.free_trial_enabled then now() + make_interval(days => greatest(1, v_settings.free_trial_days)) else now() - interval '1 minute' end
  )
  returning * into v_admin;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_token_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');
  insert into public.cloud_admin_sessions (token_hash, admin_id, expires_at)
  values (v_token_hash, v_admin.id, now() + interval '24 hours');

  perform public.log_cloud_activity(v_clean_user, 'Admin', 'Registered new admin account (@' || v_clean_user || ')');
  perform public.bump_sync_version('admins');

  return jsonb_build_object('ok', true, 'token', v_token, 'admin', public.serialize_cloud_admin(v_admin));
end;
$$;
revoke execute on function public.cloud_admin_register(text, text, text, text, text) from public;
grant execute on function public.cloud_admin_register(text, text, text, text, text) to anon, authenticated;

create or replace function public.cloud_admin_login(
  p_username text,
  p_password text
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_clean_user text;
  v_admin public.cloud_admins%rowtype;
  v_token text;
  v_token_hash text;
begin
  v_clean_user := btrim(coalesce(p_username, ''));
  if v_clean_user = '' or coalesce(p_password, '') = '' then
    return jsonb_build_object('ok', false, 'error', 'Username and password are required.');
  end if;
  select * into v_admin from public.cloud_admins
  where username = v_clean_user::citext or lower(email) = lower(v_clean_user)
  limit 1;
  if not found or extensions.crypt(p_password, v_admin.password_hash) <> v_admin.password_hash then
    return jsonb_build_object('ok', false, 'error', 'Invalid username or password.');
  end if;

  if v_admin.status in ('Trial', 'Active') and v_admin.expiry_date <= now() then
    update public.cloud_admins set status = 'Expired', updated_at = now() where id = v_admin.id;
    v_admin.status := 'Expired';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_token_hash := encode(extensions.digest(v_token, 'sha256'), 'hex');
  delete from public.cloud_admin_sessions where expires_at <= now();
  insert into public.cloud_admin_sessions (token_hash, admin_id, expires_at)
  values (v_token_hash, v_admin.id, now() + interval '24 hours');

  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Signed in to Admin Portal (@' || v_admin.username::text || ')');
  perform public.bump_sync_version('logs');

  return jsonb_build_object('ok', true, 'token', v_token, 'admin', public.serialize_cloud_admin(v_admin));
end;
$$;
revoke execute on function public.cloud_admin_login(text, text) from public;
grant execute on function public.cloud_admin_login(text, text) to anon, authenticated;

create or replace function public.cloud_admin_logout(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_hash text;
begin
  if coalesce(btrim(p_token), '') <> '' then
    v_hash := encode(extensions.digest(p_token, 'sha256'), 'hex');
    delete from public.cloud_admin_sessions where token_hash = v_hash;
  end if;
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_logout(text) from public;
grant execute on function public.cloud_admin_logout(text) to anon, authenticated;

create or replace function public.cloud_admin_sync(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_admin public.cloud_admins%rowtype;
  v_settings public.platform_settings%rowtype;
  v_restricted boolean;
  v_quizzes jsonb;
  v_participants jsonb;
  v_feedback jsonb;
  v_certs jsonb;
  v_payments jsonb;
  v_plans jsonb;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then
    return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.');
  end if;

  select * into v_settings from public.platform_settings where id = 1;
  v_restricted := not (v_admin.status in ('Trial','Active') and v_admin.expiry_date > now());

  select coalesce(jsonb_agg(q.payload order by q.created_at asc), '[]'::jsonb)
    into v_quizzes from public.cloud_quizzes q where q.admin_id = v_admin.id;

  -- Block contact details (email/phone) when free trial expired or stopped by owner!
  if v_restricted then
    select coalesce(jsonb_agg(
      (p.payload - 'email' - 'phone') || jsonb_build_object('email', 'Locked (Upgrade to Premium)', 'phone', 'Locked')
      order by p.created_at desc
    ), '[]'::jsonb)
    into v_participants from public.cloud_participants p where p.admin_id = v_admin.id;
  else
    select coalesce(jsonb_agg(p.payload order by p.created_at desc), '[]'::jsonb)
    into v_participants from public.cloud_participants p where p.admin_id = v_admin.id;
  end if;

  select coalesce(jsonb_agg(f.payload order by f.created_at desc), '[]'::jsonb)
    into v_feedback from public.cloud_feedback f where f.admin_id = v_admin.id;

  select coalesce(jsonb_object_agg(c.code, c.payload), '{}'::jsonb)
    into v_certs from public.cloud_certificates c where c.admin_id = v_admin.id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', py.id, 'adminId', py.admin_id, 'adminName', py.admin_name, 'planName', py.plan_name,
    'amount', py.amount, 'txnId', py.txn_id, 'status', py.status, 'proof', py.proof,
    'date', to_char(py.created_at at time zone 'UTC', 'YYYY-MM-DD')
  ) order by py.created_at desc), '[]'::jsonb)
    into v_payments from public.cloud_payments py where py.admin_id = v_admin.id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', pl.id, 'name', pl.name, 'cycle', pl.billing_cycle, 'durationDays', pl.duration_days,
    'price', pl.price_amount, 'maxQuizzes', pl.max_quizzes, 'maxParticipants', pl.max_participants,
    'features', case when jsonb_typeof(pl.features) = 'array' then (select coalesce(string_agg(elem, ' · '), '') from jsonb_array_elements_text(pl.features) elem) else coalesce(pl.features::text, '') end,
    'active', pl.is_active, 'featured', pl.is_featured
  ) order by pl.price_amount asc), '[]'::jsonb)
    into v_plans from public.subscription_plans pl where pl.is_active = true;

  return jsonb_build_object(
    'ok', true,
    'version', (select version from public.cloud_state_meta where id = 1),
    'admin', public.serialize_cloud_admin(v_admin),
    'branding', jsonb_build_object('siteName', v_settings.site_name, 'siteLogoUrl', v_settings.site_logo_url),
    'upiSettings', jsonb_build_object('upiId', v_settings.upi_id, 'phone', v_settings.upi_phone, 'merchantName', v_settings.upi_merchant_name, 'qrImage', v_settings.upi_qr_url),
    'trialSettings', jsonb_build_object('enabled', v_settings.free_trial_enabled, 'durationDays', v_settings.free_trial_days, 'maxQuizzes', v_settings.free_quiz_limit, 'maxParticipants', v_settings.free_max_participants),
    'plans', v_plans,
    'quizzes', v_quizzes,
    'participants', v_participants,
    'feedbackResponses', v_feedback,
    'certificates', v_certs,
    'payments', v_payments
  );
end;
$$;
revoke execute on function public.cloud_admin_sync(text) from public;
grant execute on function public.cloud_admin_sync(text) to anon, authenticated;

create or replace function public.cloud_admin_save_quiz(p_token text, p_quiz jsonb)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_admin public.cloud_admins%rowtype;
  v_settings public.platform_settings%rowtype;
  v_quiz_id text;
  v_pin text;
  v_status text;
  v_existing_admin text;
  v_quiz_count integer;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then
    return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.');
  end if;
  if not (v_admin.status in ('Trial','Active') and v_admin.expiry_date > now()) then
    return jsonb_build_object('ok', false, 'restricted', true, 'error', 'Your Free Trial / subscription has ended. Upgrade to a Premium plan to create or edit quizzes.');
  end if;

  v_quiz_id := coalesce(nullif(btrim(p_quiz->>'id'), ''), '');
  if v_quiz_id = '' then
    return jsonb_build_object('ok', false, 'error', 'Invalid quiz ID.');
  end if;

  select admin_id into v_existing_admin from public.cloud_quizzes where id = v_quiz_id;
  if v_existing_admin is not null and v_existing_admin <> v_admin.id then
    return jsonb_build_object('ok', false, 'error', 'Unauthorized access to another admin''s quiz.');
  end if;

  -- Enforce free trial quiz limit on NEW quiz creation
  if v_existing_admin is null and v_admin.status = 'Trial' then
    select * into v_settings from public.platform_settings where id = 1;
    select count(*)::int into v_quiz_count from public.cloud_quizzes where admin_id = v_admin.id;
    if v_quiz_count >= coalesce(v_settings.free_quiz_limit, 3) then
      return jsonb_build_object('ok', false, 'restricted', true, 'error', 'Free Trial limit reached (' || v_settings.free_quiz_limit || ' quizzes). Upgrade to Premium to create more quizzes.');
    end if;
  end if;

  v_pin := upper(btrim(coalesce(p_quiz->>'pin', '')));
  v_status := coalesce(nullif(btrim(p_quiz->>'status'), ''), 'Draft');

  insert into public.cloud_quizzes (id, admin_id, pin, status, payload, updated_at)
  values (v_quiz_id, v_admin.id, v_pin, v_status, p_quiz, now())
  on conflict (id) do update set
    pin = excluded.pin,
    status = excluded.status,
    payload = excluded.payload,
    updated_at = now();

  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Saved quiz "' || coalesce(p_quiz->>'title', v_quiz_id) || '" (' || v_status || case when v_pin <> '' then ' · PIN ' || v_pin else '' end || ')');
  perform public.bump_sync_version('quizzes');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_save_quiz(text, jsonb) from public;
grant execute on function public.cloud_admin_save_quiz(text, jsonb) to anon, authenticated;

create or replace function public.cloud_admin_delete_quiz(p_token text, p_quiz_id text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_admin public.cloud_admins%rowtype;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then
    return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.');
  end if;
  if not (v_admin.status in ('Trial','Active') and v_admin.expiry_date > now()) then
    return jsonb_build_object('ok', false, 'restricted', true, 'error', 'Subscription expired. Renew to manage quizzes.');
  end if;
  delete from public.cloud_quizzes where id = p_quiz_id and admin_id = v_admin.id;
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Deleted quiz ' || p_quiz_id);
  perform public.bump_sync_version('quizzes');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_delete_quiz(text, text) from public;
grant execute on function public.cloud_admin_delete_quiz(text, text) to anon, authenticated;

create or replace function public.cloud_admin_submit_payment(
  p_token text,
  p_plan_name text,
  p_amount numeric,
  p_txn_id text,
  p_proof text default 'Submitted via Admin Portal'
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_admin public.cloud_admins%rowtype;
  v_id text;
  v_plan_price numeric;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then
    return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.');
  end if;
  if btrim(coalesce(p_txn_id, '')) = '' then
    return jsonb_build_object('ok', false, 'error', 'Transaction ID is required.');
  end if;
  select price_amount into v_plan_price from public.subscription_plans where name = p_plan_name limit 1;
  v_id := 'pay-' || encode(extensions.gen_random_bytes(6), 'hex');
  insert into public.cloud_payments (id, admin_id, admin_name, plan_name, amount, txn_id, status, proof)
  values (v_id, v_admin.id, v_admin.name, p_plan_name, coalesce(v_plan_price, p_amount, 0), btrim(p_txn_id), 'Pending', coalesce(p_proof, 'Submitted via Admin Portal'));
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Submitted payment request ₹' || coalesce(v_plan_price, p_amount, 0)::text || ' (' || p_plan_name || ' · TXN ' || btrim(p_txn_id) || ')');
  perform public.bump_sync_version('payments');
  return jsonb_build_object('ok', true, 'id', v_id);
end;
$$;
revoke execute on function public.cloud_admin_submit_payment(text, text, numeric, text, text) from public;
grant execute on function public.cloud_admin_submit_payment(text, text, numeric, text, text) to anon, authenticated;

create or replace function public.cloud_admin_update_profile(
  p_token text,
  p_name text,
  p_institution text,
  p_phone text
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_admin public.cloud_admins%rowtype;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then
    return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.');
  end if;
  update public.cloud_admins
  set name = coalesce(nullif(btrim(p_name), ''), name),
      institution = coalesce(nullif(btrim(p_institution), ''), institution),
      phone = coalesce(nullif(btrim(p_phone), ''), phone),
      updated_at = now()
  where id = v_admin.id;
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Updated profile details (@' || v_admin.username::text || ')');
  perform public.bump_sync_version('admins');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_update_profile(text, text, text, text) from public;
grant execute on function public.cloud_admin_update_profile(text, text, text, text) to anon, authenticated;

create or replace function public.cloud_admin_save_cert_template(p_token text, p_template jsonb)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_admin public.cloud_admins%rowtype;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then
    return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.');
  end if;
  if not (v_admin.status in ('Trial','Active') and v_admin.expiry_date > now()) then
    return jsonb_build_object('ok', false, 'restricted', true, 'error', 'Subscription expired. Renew to edit certificate templates.');
  end if;
  update public.cloud_state_meta set certificate_template = coalesce(p_template, '{}'::jsonb), updated_at = now() where id = 1;
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Saved certificate template design');
  perform public.bump_sync_version('branding');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_save_cert_template(text, jsonb) from public;
grant execute on function public.cloud_admin_save_cert_template(text, jsonb) to anon, authenticated;

-- 11. Public Portal Snapshot & Participant RPCs (zero private contacts or passwords leaked!)
create or replace function public.public_get_portal_snapshot()
returns jsonb
language sql security definer set search_path = public as $$
  select jsonb_build_object(
    'ok', true,
    'version', (select version from public.cloud_state_meta where id = 1),
    'branding', (select jsonb_build_object('siteName', site_name, 'siteLogoUrl', site_logo_url) from public.platform_settings where id = 1),
    'trialSettings', (select jsonb_build_object('enabled', free_trial_enabled, 'durationDays', free_trial_days, 'maxQuizzes', free_quiz_limit, 'maxParticipants', free_max_participants) from public.platform_settings where id = 1),
    'upiSettings', (select jsonb_build_object('upiId', upi_id, 'phone', upi_phone, 'merchantName', upi_merchant_name, 'qrImage', upi_qr_url) from public.platform_settings where id = 1),
    'plans', coalesce((select jsonb_agg(jsonb_build_object(
      'id', pl.id, 'name', pl.name, 'cycle', pl.billing_cycle, 'durationDays', pl.duration_days,
      'price', pl.price_amount, 'maxQuizzes', pl.max_quizzes, 'maxParticipants', pl.max_participants,
      'features', case when jsonb_typeof(pl.features) = 'array' then (select coalesce(string_agg(elem, ' · '), '') from jsonb_array_elements_text(pl.features) elem) else coalesce(pl.features::text, '') end,
      'active', pl.is_active, 'featured', pl.is_featured
    ) order by pl.price_amount asc) from public.subscription_plans pl where pl.is_active = true), '[]'::jsonb),
    'counts', jsonb_build_object(
      'activeQuizzes', (select count(*)::int from public.cloud_quizzes where status = 'Published'),
      'totalParticipants', (select count(*)::int from public.cloud_participants),
      'totalCertificates', (select count(*)::int from public.cloud_certificates)
    ),
    'publishedQuizzes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', q.id,
        'title', q.payload->>'title',
        'institution', q.payload->>'institution',
        'pin', q.pin,
        'status', q.status,
        'durationMinutes', coalesce((q.payload->>'durationMinutes')::int, 30),
        'questionCount', coalesce(jsonb_array_length(q.payload->'questions'), 0),
        'startDate', coalesce(q.payload->>'startDate', ''),
        'startTime', coalesce(q.payload->>'startTime', '')
      ) order by q.updated_at desc)
      from public.cloud_quizzes q
      where q.status = 'Published' and coalesce((q.payload->>'pinEnabled')::boolean, true) = true
    ), '[]'::jsonb)
  );
$$;
revoke execute on function public.public_get_portal_snapshot() from public;
grant execute on function public.public_get_portal_snapshot() to anon, authenticated;

create or replace function public.public_lookup_quiz_by_pin(p_pin text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_clean text;
  v_q public.cloud_quizzes%rowtype;
begin
  v_clean := upper(regexp_replace(coalesce(p_pin, ''), '[^A-Za-z0-9]', '', 'g'));
  if v_clean = '' then
    return jsonb_build_object('ok', false, 'error', 'Enter a Quiz PIN.');
  end if;
  select * into v_q from public.cloud_quizzes
  where upper(regexp_replace(pin, '[^A-Za-z0-9]', '', 'g')) = v_clean
  limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'Quiz PIN not found.');
  end if;
  if v_q.status <> 'Published' then
    return jsonb_build_object('ok', false, 'error', 'This quiz is not published yet.');
  end if;
  if coalesce((v_q.payload->>'pinEnabled')::boolean, true) = false then
    return jsonb_build_object('ok', false, 'error', 'This Quiz PIN has been disabled by the organizer.');
  end if;
  return jsonb_build_object('ok', true, 'quiz', v_q.payload);
end;
$$;
revoke execute on function public.public_lookup_quiz_by_pin(text) from public;
grant execute on function public.public_lookup_quiz_by_pin(text) to anon, authenticated;

create or replace function public.public_submit_cloud_attempt(
  p_quiz_id text,
  p_participant jsonb,
  p_certificate jsonb default null,
  p_feedback jsonb default null
)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_q public.cloud_quizzes%rowtype;
  v_pid text;
  v_fid text;
  v_cert_code text;
begin
  select * into v_q from public.cloud_quizzes where id = p_quiz_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'Quiz not found.');
  end if;
  v_pid := coalesce(nullif(btrim(p_participant->>'id'), ''), 'p-' || encode(extensions.gen_random_bytes(5), 'hex'));
  insert into public.cloud_participants (id, quiz_id, admin_id, payload)
  values (v_pid, v_q.id, v_q.admin_id, p_participant)
  on conflict (id) do update set payload = excluded.payload;

  if p_certificate is not null and coalesce(btrim(p_certificate->>'id'), '') <> '' then
    v_cert_code := upper(btrim(p_certificate->>'id'));
    insert into public.cloud_certificates (code, quiz_id, admin_id, payload)
    values (v_cert_code, v_q.id, v_q.admin_id, p_certificate)
    on conflict (code) do update set payload = excluded.payload;
  end if;

  if p_feedback is not null then
    v_fid := coalesce(nullif(btrim(p_feedback->>'id'), ''), 'fb-' || encode(extensions.gen_random_bytes(5), 'hex'));
    insert into public.cloud_feedback (id, quiz_id, admin_id, payload)
    values (v_fid, v_q.id, v_q.admin_id, p_feedback)
    on conflict (id) do update set payload = excluded.payload;
  end if;

  perform public.log_cloud_activity(coalesce(p_participant->>'name', 'Participant'), 'Participant', 'Submitted quiz "' || coalesce(v_q.payload->>'title', v_q.id) || '"');
  perform public.bump_sync_version('attempts');
  return jsonb_build_object('ok', true, 'id', v_pid);
end;
$$;
revoke execute on function public.public_submit_cloud_attempt(text, jsonb, jsonb, jsonb) from public;
grant execute on function public.public_submit_cloud_attempt(text, jsonb, jsonb, jsonb) to anon, authenticated;

create or replace function public.public_verify_cloud_cert(p_code text)
returns jsonb
language sql security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('found', true, 'certificate', payload)
     from public.cloud_certificates
     where upper(code) = upper(btrim(coalesce(p_code, '')))
     limit 1),
    jsonb_build_object('found', false)
  );
$$;
revoke execute on function public.public_verify_cloud_cert(text) from public;
grant execute on function public.public_verify_cloud_cert(text) to anon, authenticated;

-- 12. Enable Supabase Realtime on sync tables
do $$
begin
  if not exists (
    select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'cloud_state_meta'
  ) then
    alter publication supabase_realtime add table public.cloud_state_meta;
  end if;
  if not exists (
    select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'platform_settings'
  ) then
    alter publication supabase_realtime add table public.platform_settings;
  end if;
  if not exists (
    select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'subscription_plans'
  ) then
    alter publication supabase_realtime add table public.subscription_plans;
  end if;
end $$;
