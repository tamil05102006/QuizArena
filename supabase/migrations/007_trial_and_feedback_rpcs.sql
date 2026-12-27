-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 007: Idempotent Free-Trial Provisioning & Feedback Submit RPCs
-- ============================================================================

create or replace function public.provision_admin_trial(
  p_full_name text,
  p_username text,
  p_institution text,
  p_phone text
)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_email text;
  v_tenant_id uuid;
  v_settings public.platform_settings%rowtype;
  v_expires timestamptz;
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;

  select email into v_email from auth.users where id = v_uid;
  select * into v_settings from public.platform_settings where id = 1;

  -- Upsert admin profile safely (idempotent)
  insert into public.admins (id, full_name, username, institution, email, phone, status)
  values (
    v_uid,
    trim(p_full_name),
    lower(trim(p_username)),
    coalesce(trim(p_institution), ''),
    lower(trim(v_email)),
    trim(p_phone),
    case when v_settings.free_trial_enabled then 'trial' else 'expired' end
  )
  on conflict (id) do update
    set full_name = excluded.full_name,
        institution = excluded.institution
  returning tenant_id into v_tenant_id;

  -- Grant initial free trial ONLY if this tenant has never had a subscription before
  if v_settings.free_trial_enabled and not exists (
    select 1 from public.subscriptions where tenant_id = v_tenant_id
  ) then
    v_expires := now() + make_interval(days => v_settings.free_trial_days);
    insert into public.subscriptions (
      tenant_id, plan_name, is_trial, status, starts_at, expires_at,
      max_quizzes, max_participants
    ) values (
      v_tenant_id, 'Free Trial', true, 'active', now(), v_expires,
      v_settings.free_quiz_limit, v_settings.free_max_participants
    );

    insert into public.activity_logs (actor_id, actor_role, tenant_id, action, entity_type, entity_id)
    values (v_uid, 'admin', v_tenant_id, 'admin_registered_trial', 'admin', v_uid::text);
  end if;

  return jsonb_build_object(
    'ok', true,
    'tenant_id', v_tenant_id,
    'trial_days', v_settings.free_trial_days,
    'max_quizzes', v_settings.free_quiz_limit,
    'max_participants', v_settings.free_max_participants
  );
end;
$$;

create or replace function public.submit_feedback_response(
  p_pin text,
  p_participant_id uuid,
  p_respondent_name text,
  p_rating integer,
  p_answers jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_quiz public.quizzes%rowtype;
begin
  select * into v_quiz
  from public.quizzes
  where upper(pin) = upper(trim(p_pin)) and status = 'published'
  limit 1;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'Quiz not found.');
  end if;

  insert into public.feedback_responses (
    tenant_id, quiz_id, participant_id, respondent_name, rating, answers
  ) values (
    v_quiz.tenant_id, v_quiz.id, p_participant_id,
    coalesce(nullif(trim(p_respondent_name), ''), 'Participant'),
    greatest(1, least(5, coalesce(p_rating, 5))),
    coalesce(p_answers, '{}'::jsonb)
  );

  return jsonb_build_object('ok', true);
end;
$$;

revoke execute on function public.provision_admin_trial(text, text, text, text) from anon, public;
grant execute on function public.provision_admin_trial(text, text, text, text) to authenticated;

revoke execute on function public.submit_feedback_response(text, uuid, text, integer, jsonb) from public;
grant execute on function public.submit_feedback_response(text, uuid, text, integer, jsonb) to anon, authenticated;
