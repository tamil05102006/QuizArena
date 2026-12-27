-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 003: Secure Backend RPC Functions
--   • Explicit REVOKE EXECUTE FROM PUBLIC on every function
--   • Server-side Quiz PIN validation (never leaks correct answers)
--   • Server-side scoring, ranking & automatic multi-rule certificate issuance
--   • Public certificate verification (zero PII email/phone leak)
--   • Owner-only transactional payment approval + audit logging
-- ============================================================================

-- 1. Validate Quiz PIN on backend
create or replace function public.validate_quiz_pin(p_pin text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_quiz public.quizzes%rowtype;
  v_questions jsonb;
  v_feedback jsonb;
begin
  select * into v_quiz
  from public.quizzes
  where upper(pin) = upper(trim(p_pin))
    and status = 'published'
    and pin_enabled = true
    and (pin_expires_at is null or pin_expires_at > now())
    and (ends_at is null or ends_at > now())
  limit 1;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'Invalid, disabled, or expired Quiz PIN.');
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', q.id,
      'question_type', q.question_type,
      'prompt', q.prompt,
      'image_url', q.image_url,
      'marks', q.marks,
      'options', (
        select coalesce(jsonb_agg(
          jsonb_build_object('id', o.id, 'label', o.label, 'text', o.option_text)
          order by o.sort_order
        ), '[]'::jsonb)
        from public.question_options o
        where o.question_id = q.id
      )
    ) order by q.sort_order
  ), '[]'::jsonb) into v_questions
  from public.questions q
  where q.quiz_id = v_quiz.id;

  select fields into v_feedback from public.feedback_forms where quiz_id = v_quiz.id;

  return jsonb_build_object(
    'ok', true,
    'quiz', jsonb_build_object(
      'id', v_quiz.id,
      'title', v_quiz.title,
      'description', v_quiz.description,
      'institution', v_quiz.institution,
      'timer_minutes', v_quiz.timer_minutes,
      'pass_mark_pct', v_quiz.pass_mark_pct,
      'negative_marking', v_quiz.negative_marking,
      'max_tab_warnings', v_quiz.max_tab_warnings,
      'require_feedback', v_quiz.require_feedback,
      'registration_fields', v_quiz.registration_fields,
      'feedback_fields', coalesce(v_feedback, '[]'::jsonb)
    ),
    'questions', v_questions
  );
end;
$$;

-- 2. Server-Side Quiz Submission, Grading, Ranking & Auto-Certification
create or replace function public.submit_quiz_attempt(
  p_pin text,
  p_full_name text,
  p_email text,
  p_phone text,
  p_institution text,
  p_registration_data jsonb,
  p_answers jsonb,          -- object mapping question_id -> selected_option_id
  p_time_taken_seconds integer,
  p_tab_warnings integer default 0
)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_quiz public.quizzes%rowtype;
  v_participant_id uuid;
  v_q record;
  v_selected_opt uuid;
  v_is_correct boolean;
  v_marks numeric(6,2);
  v_total_score numeric(8,2) := 0;
  v_max_score numeric(8,2) := 0;
  v_correct integer := 0;
  v_wrong integer := 0;
  v_skipped integer := 0;
  v_pct numeric(5,2) := 0;
  v_passed boolean := false;
  v_rank integer := 1;
  v_review jsonb := '[]'::jsonb;
  v_rule record;
  v_cert_code text;
  v_issued_certs jsonb := '[]'::jsonb;
  v_issuer_name text;
  v_tpl jsonb;
begin
  select * into v_quiz
  from public.quizzes
  where upper(pin) = upper(trim(p_pin))
    and status = 'published'
    and pin_enabled = true
    and (pin_expires_at is null or pin_expires_at > now())
  limit 1;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'Invalid or expired Quiz PIN.');
  end if;

  select full_name into v_issuer_name from public.admins where tenant_id = v_quiz.tenant_id;

  insert into public.participants (
    tenant_id, quiz_id, full_name, email, phone, institution,
    registration_data, tab_warnings, submitted_at
  ) values (
    v_quiz.tenant_id, v_quiz.id, trim(p_full_name), lower(trim(p_email)),
    p_phone, p_institution, coalesce(p_registration_data, '{}'::jsonb),
    greatest(0, coalesce(p_tab_warnings, 0)), now()
  )
  on conflict (quiz_id, email) do update
    set full_name = excluded.full_name,
        phone = excluded.phone,
        institution = excluded.institution,
        tab_warnings = excluded.tab_warnings,
        submitted_at = now()
  returning id into v_participant_id;

  delete from public.answers where participant_id = v_participant_id;

  for v_q in
    select q.id, q.prompt, q.marks,
           (select id from public.question_options where question_id = q.id and is_correct = true limit 1) as correct_opt_id,
           (select option_text from public.question_options where question_id = q.id and is_correct = true limit 1) as correct_text
    from public.questions q
    where q.quiz_id = v_quiz.id
    order by q.sort_order
  loop
    v_max_score := v_max_score + v_q.marks;
    v_selected_opt := nullif(p_answers ->> v_q.id::text, '')::uuid;

    if v_selected_opt is null then
      v_skipped := v_skipped + 1;
      v_is_correct := null;
      v_marks := 0;
    elsif v_selected_opt = v_q.correct_opt_id then
      v_correct := v_correct + 1;
      v_is_correct := true;
      v_marks := v_q.marks;
    else
      v_wrong := v_wrong + 1;
      v_is_correct := false;
      v_marks := case when v_quiz.negative_marking then -v_quiz.negative_penalty else 0 end;
    end if;

    v_total_score := greatest(0, v_total_score + v_marks);

    insert into public.answers (
      tenant_id, quiz_id, participant_id, question_id,
      selected_option_id, is_correct, marks_awarded
    ) values (
      v_quiz.tenant_id, v_quiz.id, v_participant_id, v_q.id,
      v_selected_opt, v_is_correct, v_marks
    );

    v_review := v_review || jsonb_build_object(
      'question_id', v_q.id,
      'prompt', v_q.prompt,
      'selected_option_id', v_selected_opt,
      'correct_option_id', v_q.correct_opt_id,
      'correct_text', v_q.correct_text,
      'is_correct', v_is_correct
    );
  end loop;

  if v_max_score > 0 then
    v_pct := round((v_total_score / v_max_score) * 100, 2);
  end if;
  v_passed := v_pct >= v_quiz.pass_mark_pct;

  insert into public.results (
    tenant_id, quiz_id, participant_id, total_score, max_possible_score,
    percentage, correct_count, wrong_count, skipped_count,
    time_taken_seconds, passed
  ) values (
    v_quiz.tenant_id, v_quiz.id, v_participant_id, v_total_score, v_max_score,
    v_pct, v_correct, v_wrong, v_skipped,
    greatest(1, coalesce(p_time_taken_seconds, 1)), v_passed
  )
  on conflict (participant_id) do update
    set total_score = excluded.total_score,
        percentage = excluded.percentage,
        correct_count = excluded.correct_count,
        wrong_count = excluded.wrong_count,
        skipped_count = excluded.skipped_count,
        time_taken_seconds = excluded.time_taken_seconds,
        passed = excluded.passed;

  select count(*) + 1 into v_rank
  from public.results r
  where r.quiz_id = v_quiz.id
    and r.participant_id <> v_participant_id
    and (r.percentage > v_pct or (r.percentage = v_pct and r.time_taken_seconds < greatest(1, p_time_taken_seconds)));

  update public.results set rank_position = v_rank where participant_id = v_participant_id;

  -- Issue certificates automatically per matching rule (UNIQUE prevents duplicates)
  for v_rule in
    select cr.*, ct.layout_json, ct.theme_preset
    from public.certificate_rules cr
    left join public.certificate_templates ct on ct.id = cr.template_id
    where cr.quiz_id = v_quiz.id and cr.is_enabled = true
    order by cr.priority desc, cr.created_at asc
  loop
    if (v_rule.criteria_type = 'score' and v_pct >= v_rule.min_score_pct and v_pct <= v_rule.max_score_pct)
       or (v_rule.criteria_type = 'position' and v_rank = v_rule.target_position)
       or (v_rule.criteria_type = 'participation') then
      v_cert_code := 'QA-' || to_char(now(), 'YYYY') || '-' || upper(substring(replace(gen_random_uuid()::text, '-', ''), 1, 6));
      v_tpl := jsonb_build_object('theme', coalesce(v_rule.theme_preset, 'purple'), 'layout', coalesce(v_rule.layout_json, '{}'::jsonb));

      insert into public.issued_certificates (
        certificate_code, tenant_id, quiz_id, participant_id, rule_id, template_id,
        recipient_name, competition_title, institution, issuer_name,
        award_label, score_pct, score_detail, rank_position, template_snapshot
      ) values (
        v_cert_code, v_quiz.tenant_id, v_quiz.id, v_participant_id, v_rule.id, v_rule.template_id,
        trim(p_full_name), v_quiz.title, coalesce(p_institution, v_quiz.institution), coalesce(v_issuer_name, v_quiz.institution),
        v_rule.rule_name, v_pct, v_correct || '/' || (v_correct + v_wrong + v_skipped), v_rank, v_tpl
      )
      on conflict (participant_id, rule_id) do nothing;

      v_issued_certs := v_issued_certs || jsonb_build_object('certificate_code', v_cert_code, 'award_label', v_rule.rule_name);
      exit when not v_rule.allow_multiple;
    end if;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'participant_id', v_participant_id,
    'total_score', v_total_score,
    'max_score', v_max_score,
    'percentage', v_pct,
    'correct', v_correct,
    'wrong', v_wrong,
    'skipped', v_skipped,
    'passed', v_passed,
    'rank', v_rank,
    'review', v_review,
    'certificates', v_issued_certs
  );
end;
$$;

-- 3. Public Certificate Verification (zero private participant email/phone leak)
create or replace function public.verify_certificate(p_code text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_cert public.issued_certificates%rowtype;
begin
  select * into v_cert
  from public.issued_certificates
  where upper(certificate_code) = upper(trim(p_code))
  limit 1;

  if not found then
    return jsonb_build_object('found', false);
  end if;

  return jsonb_build_object(
    'found', true,
    'certificate_code', v_cert.certificate_code,
    'recipient_name', v_cert.recipient_name,
    'competition_title', v_cert.competition_title,
    'institution', v_cert.institution,
    'issuer_name', v_cert.issuer_name,
    'award_label', v_cert.award_label,
    'score_pct', v_cert.score_pct,
    'score_detail', v_cert.score_detail,
    'rank_position', v_cert.rank_position,
    'template_snapshot', v_cert.template_snapshot,
    'issued_at', v_cert.issued_at
  );
end;
$$;

-- 4. Owner-Only Transactional Payment Approval / Rejection
create or replace function public.approve_payment_request(
  p_payment_id uuid,
  p_approve boolean,
  p_note text default null
)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_pay public.payments%rowtype;
  v_plan public.subscription_plans%rowtype;
  v_expires timestamptz;
begin
  if auth.uid() is null or not public.is_owner() then
    raise exception 'Unauthorized: Owner access required';
  end if;

  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found or v_pay.status <> 'pending' then
    return jsonb_build_object('ok', false, 'error', 'Payment not found or already reviewed.');
  end if;

  update public.payments
  set status = case when p_approve then 'approved' else 'rejected' end,
      owner_note = p_note,
      reviewed_by = auth.uid(),
      reviewed_at = now()
  where id = p_payment_id;

  if p_approve then
    select * into v_plan from public.subscription_plans where id = v_pay.plan_id;
    v_expires := now() + make_interval(days => v_plan.duration_days);

    update public.subscriptions
    set status = 'expired'
    where tenant_id = v_pay.tenant_id and status = 'active';

    insert into public.subscriptions (
      tenant_id, plan_id, plan_name, is_trial, status, starts_at, expires_at,
      max_quizzes, max_participants
    ) values (
      v_pay.tenant_id, v_plan.id, v_plan.name, false, 'active', now(), v_expires,
      v_plan.max_quizzes, v_plan.max_participants
    );

    update public.admins set status = 'active' where tenant_id = v_pay.tenant_id;
  end if;

  insert into public.activity_logs (actor_id, actor_role, tenant_id, action, entity_type, entity_id, metadata)
  values (
    auth.uid(), 'owner', v_pay.tenant_id,
    case when p_approve then 'payment_approved' else 'payment_rejected' end,
    'payment', p_payment_id::text,
    jsonb_build_object('amount', v_pay.amount, 'txn', v_pay.transaction_id)
  );

  return jsonb_build_object('ok', true, 'status', case when p_approve then 'approved' else 'rejected' end);
end;
$$;

-- Strict RPC execution grants (revoke PUBLIC default!)
revoke execute on function public.validate_quiz_pin(text) from public;
revoke execute on function public.submit_quiz_attempt(text, text, text, text, text, jsonb, jsonb, integer, integer) from public;
revoke execute on function public.verify_certificate(text) from public;
revoke execute on function public.approve_payment_request(uuid, boolean, text) from public;

grant execute on function public.validate_quiz_pin(text) to anon, authenticated;
grant execute on function public.submit_quiz_attempt(text, text, text, text, text, jsonb, jsonb, integer, integer) to anon, authenticated;
grant execute on function public.verify_certificate(text) to anon, authenticated;
grant execute on function public.approve_payment_request(uuid, boolean, text) to authenticated;
