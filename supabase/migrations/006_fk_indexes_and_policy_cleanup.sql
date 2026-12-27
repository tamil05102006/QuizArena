-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 006: Covering FK Indexes + Eliminate Duplicate Permissive Policies
-- ============================================================================

-- 1. Covering indexes for all 19 foreign keys flagged by Supabase Advisor
create index if not exists idx_activity_logs_actor_id on public.activity_logs(actor_id);
create index if not exists idx_answers_question_id on public.answers(question_id);
create index if not exists idx_answers_quiz_id on public.answers(quiz_id);
create index if not exists idx_answers_selected_option_id on public.answers(selected_option_id);
create index if not exists idx_answers_tenant_id on public.answers(tenant_id);
create index if not exists idx_cert_rules_template_id on public.certificate_rules(template_id);
create index if not exists idx_cert_rules_tenant_id on public.certificate_rules(tenant_id);
create index if not exists idx_cert_templates_quiz_id on public.certificate_templates(quiz_id);
create index if not exists idx_feedback_forms_tenant_id on public.feedback_forms(tenant_id);
create index if not exists idx_feedback_responses_participant_id on public.feedback_responses(participant_id);
create index if not exists idx_feedback_responses_tenant_id on public.feedback_responses(tenant_id);
create index if not exists idx_issued_certs_quiz_id on public.issued_certificates(quiz_id);
create index if not exists idx_issued_certs_rule_id on public.issued_certificates(rule_id);
create index if not exists idx_issued_certs_template_id on public.issued_certificates(template_id);
create index if not exists idx_payments_plan_id on public.payments(plan_id);
create index if not exists idx_payments_reviewed_by on public.payments(reviewed_by);
create index if not exists idx_platform_settings_updated_by on public.platform_settings(updated_by);
create index if not exists idx_question_options_tenant_id on public.question_options(tenant_id);
create index if not exists idx_subscriptions_plan_id on public.subscriptions(plan_id);

-- 2. Split FOR ALL owner policies into INSERT/UPDATE/DELETE so SELECT has one policy per role
drop policy if exists "platform_settings_owner_write" on public.platform_settings;
create policy "platform_settings_owner_insert" on public.platform_settings
  for insert to authenticated with check (public.is_owner());
create policy "platform_settings_owner_update" on public.platform_settings
  for update to authenticated using (public.is_owner()) with check (public.is_owner());
create policy "platform_settings_owner_delete" on public.platform_settings
  for delete to authenticated using (public.is_owner());

drop policy if exists "plans_owner_all" on public.subscription_plans;
create policy "plans_owner_insert" on public.subscription_plans
  for insert to authenticated with check (public.is_owner());
create policy "plans_owner_update" on public.subscription_plans
  for update to authenticated using (public.is_owner()) with check (public.is_owner());
create policy "plans_owner_delete" on public.subscription_plans
  for delete to authenticated using (public.is_owner());

drop policy if exists "subscriptions_owner_all" on public.subscriptions;
create policy "subscriptions_owner_insert" on public.subscriptions
  for insert to authenticated with check (public.is_owner());
create policy "subscriptions_owner_update" on public.subscriptions
  for update to authenticated using (public.is_owner()) with check (public.is_owner());
create policy "subscriptions_owner_delete" on public.subscriptions
  for delete to authenticated using (public.is_owner());
