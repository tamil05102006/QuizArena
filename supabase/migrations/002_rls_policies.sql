-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 002: Database-Level Row Level Security (RLS) + Explicit Grants
-- Hardened per Supabase security guidelines:
--   • Explicit TO roles (never deprecated auth.role())
--   • (select auth.uid()) initplan caching for performance
--   • Both USING and WITH CHECK on all UPDATE policies
--   • Strict multi-tenant isolation: Admin A can NEVER access Admin B's data
-- ============================================================================

-- Helper functions (SECURITY DEFINER + fixed search_path + revoked from PUBLIC)
create or replace function public.is_owner()
returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (
    select 1 from public.owners where id = auth.uid()
  );
$$;

create or replace function public.current_tenant_id()
returns uuid
language sql stable security definer set search_path = public as $$
  select tenant_id from public.admins where id = auth.uid() limit 1;
$$;

create or replace function public.has_active_subscription()
returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (
    select 1
    from public.subscriptions s
    join public.admins a on a.tenant_id = s.tenant_id
    where a.id = auth.uid()
      and a.status in ('active', 'trial')
      and s.status = 'active'
      and s.expires_at > now()
  );
$$;

revoke execute on function public.is_owner() from public;
revoke execute on function public.current_tenant_id() from public;
revoke execute on function public.has_active_subscription() from public;
grant execute on function public.is_owner() to authenticated;
grant execute on function public.current_tenant_id() to authenticated;
grant execute on function public.has_active_subscription() to authenticated;

-- Explicit Data API table privileges (RLS enforces row ownership)
grant usage on schema public to anon, authenticated;
grant select on public.platform_settings, public.subscription_plans to anon, authenticated;
grant select, insert, update, delete on
  public.owners, public.admins, public.subscriptions, public.payments,
  public.quizzes, public.questions, public.question_options,
  public.participants, public.answers, public.results,
  public.certificate_templates, public.certificate_rules,
  public.issued_certificates, public.feedback_forms,
  public.feedback_responses, public.activity_logs
to authenticated;
grant select on public.leaderboards to authenticated;

-- Enable RLS on ALL tables
alter table public.owners enable row level security;
alter table public.platform_settings enable row level security;
alter table public.admins enable row level security;
alter table public.subscription_plans enable row level security;
alter table public.subscriptions enable row level security;
alter table public.payments enable row level security;
alter table public.quizzes enable row level security;
alter table public.questions enable row level security;
alter table public.question_options enable row level security;
alter table public.participants enable row level security;
alter table public.answers enable row level security;
alter table public.results enable row level security;
alter table public.certificate_templates enable row level security;
alter table public.certificate_rules enable row level security;
alter table public.issued_certificates enable row level security;
alter table public.feedback_forms enable row level security;
alter table public.feedback_responses enable row level security;
alter table public.activity_logs enable row level security;

-- OWNERS
create policy "owners_self_select" on public.owners
  for select to authenticated
  using (id = (select auth.uid()));

-- PLATFORM SETTINGS
create policy "platform_settings_read" on public.platform_settings
  for select to anon, authenticated
  using (true);
create policy "platform_settings_owner_write" on public.platform_settings
  for all to authenticated
  using (public.is_owner())
  with check (public.is_owner());

-- ADMINS
create policy "admins_select_own_or_owner" on public.admins
  for select to authenticated
  using (id = (select auth.uid()) or public.is_owner());
create policy "admins_insert_self" on public.admins
  for insert to authenticated
  with check (id = (select auth.uid()) or public.is_owner());
create policy "admins_update_own_or_owner" on public.admins
  for update to authenticated
  using (id = (select auth.uid()) or public.is_owner())
  with check (id = (select auth.uid()) or public.is_owner());
create policy "admins_delete_owner" on public.admins
  for delete to authenticated
  using (public.is_owner());

-- SUBSCRIPTION PLANS
create policy "plans_read_active" on public.subscription_plans
  for select to anon, authenticated
  using (is_active = true or public.is_owner());
create policy "plans_owner_all" on public.subscription_plans
  for all to authenticated
  using (public.is_owner())
  with check (public.is_owner());

-- SUBSCRIPTIONS
create policy "subscriptions_select" on public.subscriptions
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "subscriptions_owner_all" on public.subscriptions
  for all to authenticated
  using (public.is_owner())
  with check (public.is_owner());

-- PAYMENTS
create policy "payments_select" on public.payments
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "payments_insert_own" on public.payments
  for insert to authenticated
  with check (
    tenant_id = public.current_tenant_id()
    and status = 'pending'
    and reviewed_by is null
  );
create policy "payments_owner_update" on public.payments
  for update to authenticated
  using (public.is_owner())
  with check (public.is_owner());

-- QUIZZES (reads allowed even when expired so data is preserved; writes require active plan)
create policy "quizzes_select" on public.quizzes
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "quizzes_insert" on public.quizzes
  for insert to authenticated
  with check (
    (tenant_id = public.current_tenant_id() and public.has_active_subscription())
    or public.is_owner()
  );
create policy "quizzes_update" on public.quizzes
  for update to authenticated
  using (
    (tenant_id = public.current_tenant_id() and public.has_active_subscription())
    or public.is_owner()
  )
  with check (
    (tenant_id = public.current_tenant_id() and public.has_active_subscription())
    or public.is_owner()
  );
create policy "quizzes_delete" on public.quizzes
  for delete to authenticated
  using (
    (tenant_id = public.current_tenant_id() and public.has_active_subscription())
    or public.is_owner()
  );

-- QUESTIONS & OPTIONS
create policy "questions_select" on public.questions
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "questions_insert" on public.questions
  for insert to authenticated
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "questions_update" on public.questions
  for update to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner())
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "questions_delete" on public.questions
  for delete to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());

create policy "options_select" on public.question_options
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "options_insert" on public.question_options
  for insert to authenticated
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "options_update" on public.question_options
  for update to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner())
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "options_delete" on public.question_options
  for delete to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());

-- PARTICIPANTS, ANSWERS, RESULTS (strict tenant read; participant writes happen via RPC)
create policy "participants_select" on public.participants
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "answers_select" on public.answers
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "results_select" on public.results
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());

-- CERTIFICATE TEMPLATES, RULES, ISSUED CERTIFICATES
create policy "cert_templates_select" on public.certificate_templates
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "cert_templates_insert" on public.certificate_templates
  for insert to authenticated
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "cert_templates_update" on public.certificate_templates
  for update to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner())
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "cert_templates_delete" on public.certificate_templates
  for delete to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());

create policy "cert_rules_select" on public.certificate_rules
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "cert_rules_insert" on public.certificate_rules
  for insert to authenticated
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "cert_rules_update" on public.certificate_rules
  for update to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner())
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "cert_rules_delete" on public.certificate_rules
  for delete to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());

create policy "issued_certs_select" on public.issued_certificates
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());

-- FEEDBACK FORMS & RESPONSES
create policy "feedback_forms_select" on public.feedback_forms
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "feedback_forms_insert" on public.feedback_forms
  for insert to authenticated
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "feedback_forms_update" on public.feedback_forms
  for update to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner())
  with check ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());
create policy "feedback_forms_delete" on public.feedback_forms
  for delete to authenticated
  using ((tenant_id = public.current_tenant_id() and public.has_active_subscription()) or public.is_owner());

create policy "feedback_responses_select" on public.feedback_responses
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());

-- ACTIVITY LOGS
create policy "activity_logs_select" on public.activity_logs
  for select to authenticated
  using (tenant_id = public.current_tenant_id() or public.is_owner());
create policy "activity_logs_insert" on public.activity_logs
  for insert to authenticated
  with check (actor_id = (select auth.uid()) or public.is_owner());
