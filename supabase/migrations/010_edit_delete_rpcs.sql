-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 010: Full Edit, Remove & Delete RPCs for Owner & Admin Portals
-- ============================================================================

-- Owner: Edit Admin Details
create or replace function public.owner_update_admin(
  p_token text,
  p_admin_id text,
  p_name text,
  p_username text,
  p_institution text,
  p_phone text,
  p_plan text,
  p_status text,
  p_expiry_date text
)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_owner_id uuid;
  v_clean_user text;
  v_exp timestamptz;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true); end if;
  if not exists (select 1 from public.cloud_admins where id = p_admin_id) then
    return jsonb_build_object('ok', false, 'error', 'Admin not found.');
  end if;
  v_clean_user := btrim(coalesce(p_username, ''));
  if length(v_clean_user) >= 3 and exists (select 1 from public.cloud_admins where username = v_clean_user::citext and id <> p_admin_id) then
    return jsonb_build_object('ok', false, 'error', 'Username already in use by another admin.');
  end if;
  begin
    v_exp := case when coalesce(btrim(p_expiry_date), '') <> '' then (btrim(p_expiry_date) || 'T23:59:59Z')::timestamptz else null end;
  exception when others then
    v_exp := null;
  end;
  update public.cloud_admins
  set name = coalesce(nullif(btrim(p_name), ''), name),
      username = case when length(v_clean_user) >= 3 then v_clean_user::citext else username end,
      institution = coalesce(nullif(btrim(p_institution), ''), institution),
      phone = coalesce(nullif(btrim(p_phone), ''), phone),
      plan = coalesce(nullif(btrim(p_plan), ''), plan),
      status = case when p_status in ('Trial','Active','Expired','Suspended') then p_status else status end,
      expiry_date = coalesce(v_exp, expiry_date),
      updated_at = now()
  where id = p_admin_id;
  perform public.log_cloud_activity('Owner', 'Owner', 'Edited admin @' || coalesce(nullif(v_clean_user, ''), p_admin_id));
  perform public.bump_sync_version('admins');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_update_admin(text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.owner_update_admin(text, text, text, text, text, text, text, text, text) to anon, authenticated;

-- Owner: Edit Subscription Plan
create or replace function public.owner_update_plan(
  p_token text,
  p_plan_id uuid,
  p_name text,
  p_price numeric,
  p_days integer,
  p_features text,
  p_cycle text default 'custom',
  p_featured boolean default false
)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true); end if;
  update public.subscription_plans
  set name = coalesce(nullif(btrim(p_name), ''), name),
      price_amount = greatest(0, coalesce(p_price, price_amount)),
      duration_days = greatest(1, coalesce(p_days, duration_days)),
      features = case when p_features is not null then to_jsonb(string_to_array(p_features, '·')) else features end,
      billing_cycle = case when p_cycle in ('weekly','monthly','quarterly','yearly','custom') then p_cycle else billing_cycle end,
      is_featured = coalesce(p_featured, is_featured),
      updated_at = now()
  where id = p_plan_id;
  perform public.log_cloud_activity('Owner', 'Owner', 'Edited subscription plan "' || coalesce(p_name, '') || '"');
  perform public.bump_sync_version('plans');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_update_plan(text, uuid, text, numeric, integer, text, text, boolean) from public;
grant execute on function public.owner_update_plan(text, uuid, text, numeric, integer, text, text, boolean) to anon, authenticated;

-- Owner: Delete Subscription Plan
create or replace function public.owner_delete_plan(p_token text, p_plan_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_owner_id uuid; v_name text;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true); end if;
  delete from public.subscription_plans where id = p_plan_id returning name into v_name;
  perform public.log_cloud_activity('Owner', 'Owner', 'Deleted plan "' || coalesce(v_name, p_plan_id::text) || '"');
  perform public.bump_sync_version('plans');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_delete_plan(text, uuid) from public;
grant execute on function public.owner_delete_plan(text, uuid) to anon, authenticated;

-- Owner: Edit Payment Entry
create or replace function public.owner_update_payment(
  p_token text,
  p_payment_id text,
  p_status text,
  p_amount numeric,
  p_txn_id text
)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true); end if;
  update public.cloud_payments
  set status = case when p_status in ('Pending','Approved','Rejected') then p_status else status end,
      amount = greatest(0, coalesce(p_amount, amount)),
      txn_id = coalesce(nullif(btrim(p_txn_id), ''), txn_id)
  where id = p_payment_id;
  perform public.log_cloud_activity('Owner', 'Owner', 'Edited payment record ' || p_payment_id);
  perform public.bump_sync_version('payments');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_update_payment(text, text, text, numeric, text) from public;
grant execute on function public.owner_update_payment(text, text, text, numeric, text) to anon, authenticated;

-- Owner: Delete Payment Entry
create or replace function public.owner_delete_payment(p_token text, p_payment_id text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true); end if;
  delete from public.cloud_payments where id = p_payment_id;
  perform public.log_cloud_activity('Owner', 'Owner', 'Deleted payment record ' || p_payment_id);
  perform public.bump_sync_version('payments');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_delete_payment(text, text) from public;
grant execute on function public.owner_delete_payment(text, text) to anon, authenticated;

-- Owner: Delete Single Activity Log / Clear All Logs
create or replace function public.owner_delete_log(p_token text, p_log_id bigint)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true); end if;
  delete from public.cloud_activity_logs where id = p_log_id;
  perform public.bump_sync_version('logs');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_delete_log(text, bigint) from public;
grant execute on function public.owner_delete_log(text, bigint) to anon, authenticated;

create or replace function public.owner_clear_logs(p_token text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true); end if;
  delete from public.cloud_activity_logs;
  perform public.bump_sync_version('logs');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_clear_logs(text) from public;
grant execute on function public.owner_clear_logs(text) to anon, authenticated;

-- Owner: Clear/Remove UPI Settings
create or replace function public.owner_clear_upi(p_token text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_owner_id uuid;
begin
  v_owner_id := public.require_owner_session(p_token);
  if v_owner_id is null then return jsonb_build_object('ok', false, 'error', 'Unauthorized', 'authRequired', true); end if;
  update public.platform_settings set upi_id = '', upi_phone = '', upi_qr_url = '', updated_by = v_owner_id, updated_at = now() where id = 1;
  perform public.log_cloud_activity('Owner', 'Owner', 'Removed UPI billing details & QR code');
  perform public.bump_sync_version('settings');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.owner_clear_upi(text) from public;
grant execute on function public.owner_clear_upi(text) to anon, authenticated;

-- Admin: Edit / Delete Participant (tenant-isolated + active subscription enforced)
create or replace function public.cloud_admin_update_participant(
  p_token text,
  p_participant_id text,
  p_name text,
  p_institution text,
  p_email text,
  p_phone text
)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_admin public.cloud_admins%rowtype;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.'); end if;
  if not (v_admin.status in ('Trial','Active') and v_admin.expiry_date > now()) then
    return jsonb_build_object('ok', false, 'restricted', true, 'error', 'Upgrade to Premium to edit participant details.');
  end if;
  update public.cloud_participants
  set payload = payload || jsonb_build_object(
    'name', coalesce(nullif(btrim(p_name), ''), payload->>'name'),
    'institution', coalesce(btrim(p_institution), payload->>'institution'),
    'email', coalesce(btrim(p_email), payload->>'email'),
    'phone', coalesce(btrim(p_phone), payload->>'phone')
  )
  where id = p_participant_id and admin_id = v_admin.id;
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Edited participant ' || coalesce(p_name, p_participant_id));
  perform public.bump_sync_version('attempts');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_update_participant(text, text, text, text, text, text) from public;
grant execute on function public.cloud_admin_update_participant(text, text, text, text, text, text) to anon, authenticated;

create or replace function public.cloud_admin_delete_participant(p_token text, p_participant_id text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_admin public.cloud_admins%rowtype;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.'); end if;
  if not (v_admin.status in ('Trial','Active') and v_admin.expiry_date > now()) then
    return jsonb_build_object('ok', false, 'restricted', true, 'error', 'Upgrade to Premium to remove participants.');
  end if;
  delete from public.cloud_participants where id = p_participant_id and admin_id = v_admin.id;
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Removed participant ' || p_participant_id);
  perform public.bump_sync_version('attempts');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_delete_participant(text, text) from public;
grant execute on function public.cloud_admin_delete_participant(text, text) to anon, authenticated;

-- Admin: Delete Feedback Response
create or replace function public.cloud_admin_delete_feedback(p_token text, p_feedback_id text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_admin public.cloud_admins%rowtype;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.'); end if;
  delete from public.cloud_feedback where id = p_feedback_id and admin_id = v_admin.id;
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Deleted feedback response');
  perform public.bump_sync_version('attempts');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_delete_feedback(text, text) from public;
grant execute on function public.cloud_admin_delete_feedback(text, text) to anon, authenticated;

-- Admin: Edit / Delete own Pending Payment Request
create or replace function public.cloud_admin_update_payment(p_token text, p_payment_id text, p_txn_id text, p_plan_name text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_admin public.cloud_admins%rowtype; v_plan_price numeric;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.'); end if;
  select price_amount into v_plan_price from public.subscription_plans where name = p_plan_name limit 1;
  update public.cloud_payments
  set txn_id = coalesce(nullif(btrim(p_txn_id), ''), txn_id),
      plan_name = coalesce(nullif(btrim(p_plan_name), ''), plan_name),
      amount = coalesce(v_plan_price, amount)
  where id = p_payment_id and admin_id = v_admin.id and status = 'Pending';
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Edited pending payment request');
  perform public.bump_sync_version('payments');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_update_payment(text, text, text, text) from public;
grant execute on function public.cloud_admin_update_payment(text, text, text, text) to anon, authenticated;

create or replace function public.cloud_admin_delete_payment(p_token text, p_payment_id text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_admin public.cloud_admins%rowtype;
begin
  v_admin := public.require_admin_session(p_token);
  if v_admin.id is null then return jsonb_build_object('ok', false, 'authRequired', true, 'error', 'Please sign in again.'); end if;
  delete from public.cloud_payments where id = p_payment_id and admin_id = v_admin.id and status = 'Pending';
  perform public.log_cloud_activity(v_admin.username::text, 'Admin', 'Cancelled pending payment request');
  perform public.bump_sync_version('payments');
  return jsonb_build_object('ok', true);
end;
$$;
revoke execute on function public.cloud_admin_delete_payment(text, text) from public;
grant execute on function public.cloud_admin_delete_payment(text, text) to anon, authenticated;
