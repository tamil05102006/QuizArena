-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 005: Revoke anon EXECUTE on privileged SECURITY DEFINER RPCs
--                & seed default subscription plan catalog
-- ============================================================================

revoke execute on function public.approve_payment_request(uuid, boolean, text) from anon, public;
revoke execute on function public.is_owner() from anon, public;
revoke execute on function public.current_tenant_id() from anon, public;
revoke execute on function public.has_active_subscription() from anon, public;

grant execute on function public.approve_payment_request(uuid, boolean, text) to authenticated;
grant execute on function public.is_owner() to authenticated;
grant execute on function public.current_tenant_id() to authenticated;
grant execute on function public.has_active_subscription() to authenticated;

insert into public.subscription_plans (name, billing_cycle, duration_days, price_amount, currency, max_quizzes, max_participants, features, is_active, is_featured)
values
  ('Starter Monthly', 'monthly', 30, 499, 'INR', 10, 500, '["10 Quizzes","500 Participants","Smart Bulk Paste"]'::jsonb, true, false),
  ('Institution Pro', 'yearly', 365, 2999, 'INR', -1, 5000, '["Unlimited Quizzes","5,000 Participants","AI Certificate Designer"]'::jsonb, true, true),
  ('Event Pass (14 Days)', 'custom', 14, 199, 'INR', 3, 1000, '["3 Quizzes","1,000 Participants","Fullscreen Leaderboard"]'::jsonb, true, false)
on conflict do nothing;
