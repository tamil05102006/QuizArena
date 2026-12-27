-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 001: Core Relational Schema (PostgreSQL / Supabase)
-- ============================================================================

create extension if not exists "pgcrypto";
create extension if not exists "citext";

-- ----------------------------------------------------------------------------
-- 1. Owners (Super Admins — separate from tenant admins)
-- ----------------------------------------------------------------------------
create table if not exists public.owners (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  email citext not null unique,
  created_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 2. Platform Settings (Free trial & UPI config — single row)
-- ----------------------------------------------------------------------------
create table if not exists public.platform_settings (
  id smallint primary key default 1 check (id = 1),
  free_trial_enabled boolean not null default true,
  free_trial_days integer not null default 14 check (free_trial_days between 1 and 365),
  free_quiz_limit integer not null default 3 check (free_quiz_limit >= 0),
  free_max_participants integer not null default 100 check (free_max_participants >= 1),
  email_reg_limit integer not null default 1 check (email_reg_limit >= 1),
  phone_reg_limit integer not null default 1 check (phone_reg_limit >= 1),
  upi_id text not null default '',
  upi_phone text not null default '',
  upi_merchant_name text not null default 'QuizArena',
  upi_qr_path text,
  updated_by uuid references public.owners(id) on delete set null,
  updated_at timestamptz not null default now()
);

insert into public.platform_settings (id) values (1) on conflict (id) do nothing;

-- ----------------------------------------------------------------------------
-- 3. Admins (Tenants — strict isolation via tenant_id = id)
-- ----------------------------------------------------------------------------
create table if not exists public.admins (
  id uuid primary key references auth.users(id) on delete cascade,
  tenant_id uuid not null unique default gen_random_uuid(),
  full_name text not null,
  username citext not null unique check (username ~ '^[a-zA-Z0-9_.-]{3,32}$'),
  institution text not null default '',
  email citext not null unique,
  phone text not null unique,
  email_verified boolean not null default false,
  phone_verified boolean not null default false,
  status text not null default 'trial'
    check (status in ('trial', 'active', 'expired', 'suspended', 'blocked')),
  avatar_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_admins_tenant_id on public.admins(tenant_id);
create index if not exists idx_admins_status on public.admins(status);

-- ----------------------------------------------------------------------------
-- 4. Subscription Plans (Weekly / Monthly / Quarterly / Yearly / Custom)
-- ----------------------------------------------------------------------------
create table if not exists public.subscription_plans (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  billing_cycle text not null
    check (billing_cycle in ('weekly', 'monthly', 'quarterly', 'yearly', 'custom')),
  duration_days integer not null check (duration_days > 0),
  price_amount numeric(10,2) not null check (price_amount >= 0),
  currency char(3) not null default 'INR',
  max_quizzes integer not null default 10,          -- -1 = unlimited
  max_participants integer not null default 500,    -- -1 = unlimited
  features jsonb not null default '[]'::jsonb,
  is_active boolean not null default true,
  is_featured boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 5. Subscriptions (Per-tenant active/historical plans)
-- ----------------------------------------------------------------------------
create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  plan_id uuid references public.subscription_plans(id) on delete set null,
  plan_name text not null,
  is_trial boolean not null default false,
  status text not null default 'active'
    check (status in ('active', 'expired', 'cancelled')),
  starts_at timestamptz not null default now(),
  expires_at timestamptz not null,
  max_quizzes integer not null default 3,
  max_participants integer not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (expires_at > starts_at)
);

create index if not exists idx_subscriptions_tenant on public.subscriptions(tenant_id, expires_at desc);

-- ----------------------------------------------------------------------------
-- 6. Payments (Manual UPI proof + Owner approval audit)
-- ----------------------------------------------------------------------------
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  plan_id uuid not null references public.subscription_plans(id) on delete restrict,
  amount numeric(10,2) not null check (amount >= 0),
  currency char(3) not null default 'INR',
  transaction_id text not null unique,
  screenshot_path text,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  owner_note text,
  reviewed_by uuid references public.owners(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_payments_tenant on public.payments(tenant_id, created_at desc);
create index if not exists idx_payments_status on public.payments(status);

-- ----------------------------------------------------------------------------
-- 7. Quizzes (Unique PIN + configurable registration fields)
-- ----------------------------------------------------------------------------
create table if not exists public.quizzes (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  title text not null,
  description text not null default '',
  institution text not null default '',
  pin text not null unique check (pin ~ '^[A-Za-z0-9]{4,12}$'),
  pin_enabled boolean not null default true,
  pin_expires_at timestamptz,
  timer_minutes integer not null default 30 check (timer_minutes between 1 and 360),
  pass_mark_pct numeric(5,2) not null default 60 check (pass_mark_pct between 0 and 100),
  max_score numeric(8,2) not null default 100 check (max_score > 0),
  min_participants integer not null default 1 check (min_participants >= 0),
  max_participants integer not null default 1000 check (max_participants >= 1),
  starts_at timestamptz,
  ends_at timestamptz,
  question_count integer not null default 0,
  randomize_questions boolean not null default false,
  shuffle_options boolean not null default false,
  negative_marking boolean not null default false,
  negative_penalty numeric(5,2) not null default 0.25 check (negative_penalty >= 0),
  max_tab_warnings integer not null default 2 check (max_tab_warnings between 0 and 10),
  require_feedback boolean not null default true,
  registration_fields jsonb not null default '[
    {"key":"full_name","label":"Full Name","type":"text","required":true},
    {"key":"email","label":"Email Address","type":"email","required":true},
    {"key":"phone","label":"Phone Number","type":"tel","required":false},
    {"key":"institution","label":"College / Organization","type":"text","required":true}
  ]'::jsonb,
  status text not null default 'draft'
    check (status in ('draft', 'published', 'archived', 'completed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_quizzes_tenant on public.quizzes(tenant_id, created_at desc);
create index if not exists idx_quizzes_pin on public.quizzes(pin);

-- ----------------------------------------------------------------------------
-- 8. Questions & 9. Options
-- ----------------------------------------------------------------------------
create table if not exists public.questions (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  question_type text not null default 'multiple_choice'
    check (question_type in ('multiple_choice', 'true_false', 'image', 'short_answer')),
  prompt text not null,
  image_url text,
  marks numeric(6,2) not null default 1 check (marks > 0),
  sort_order integer not null default 0,
  explanation text,
  created_at timestamptz not null default now()
);

create index if not exists idx_questions_quiz on public.questions(quiz_id, sort_order);
create index if not exists idx_questions_tenant on public.questions(tenant_id);

create table if not exists public.question_options (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  question_id uuid not null references public.questions(id) on delete cascade,
  label char(1) not null,
  option_text text not null,
  is_correct boolean not null default false,
  sort_order integer not null default 0
);

create index if not exists idx_options_question on public.question_options(question_id, sort_order);

-- ----------------------------------------------------------------------------
-- 10. Participants & 11. Answers & 12. Results
-- ----------------------------------------------------------------------------
create table if not exists public.participants (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  full_name text not null,
  email citext not null,
  phone text,
  institution text,
  registration_data jsonb not null default '{}'::jsonb,
  tab_warnings integer not null default 0,
  started_at timestamptz not null default now(),
  submitted_at timestamptz,
  unique (quiz_id, email)
);

create index if not exists idx_participants_quiz on public.participants(quiz_id);
create index if not exists idx_participants_tenant on public.participants(tenant_id);

create table if not exists public.answers (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  participant_id uuid not null references public.participants(id) on delete cascade,
  question_id uuid not null references public.questions(id) on delete cascade,
  selected_option_id uuid references public.question_options(id) on delete set null,
  text_answer text,
  is_correct boolean,
  marks_awarded numeric(6,2) not null default 0,
  answered_at timestamptz not null default now(),
  unique (participant_id, question_id)
);

create index if not exists idx_answers_participant on public.answers(participant_id);

create table if not exists public.results (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  participant_id uuid not null unique references public.participants(id) on delete cascade,
  total_score numeric(8,2) not null default 0,
  max_possible_score numeric(8,2) not null default 0,
  percentage numeric(5,2) not null default 0,
  correct_count integer not null default 0,
  wrong_count integer not null default 0,
  skipped_count integer not null default 0,
  time_taken_seconds integer not null default 0,
  passed boolean not null default false,
  rank_position integer,
  created_at timestamptz not null default now()
);

create index if not exists idx_results_quiz_rank on public.results(quiz_id, percentage desc, time_taken_seconds asc);
create index if not exists idx_results_tenant on public.results(tenant_id);

-- ----------------------------------------------------------------------------
-- 13. Leaderboard View (Strictly scoped by quiz_id)
-- ----------------------------------------------------------------------------
create or replace view public.leaderboards
with (security_invoker = true) as
select
  r.quiz_id,
  r.tenant_id,
  p.id as participant_id,
  p.full_name,
  p.institution,
  r.total_score,
  r.percentage,
  r.correct_count,
  r.wrong_count,
  r.time_taken_seconds,
  r.passed,
  rank() over (partition by r.quiz_id order by r.percentage desc, r.time_taken_seconds asc) as computed_rank
from public.results r
join public.participants p on p.id = r.participant_id;

-- ----------------------------------------------------------------------------
-- 14. Certificate Templates, 15. Certificate Rules, 16. Issued Certificates
-- ----------------------------------------------------------------------------
create table if not exists public.certificate_templates (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid references public.quizzes(id) on delete cascade,
  name text not null,
  theme_preset text not null default 'purple',
  background_path text,
  logo_path text,
  layout_json jsonb not null default '{}'::jsonb, -- elements, positions, fonts, colors, signatures
  is_default boolean not null default false,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index if not exists idx_cert_templates_tenant on public.certificate_templates(tenant_id);

create table if not exists public.certificate_rules (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  template_id uuid references public.certificate_templates(id) on delete set null,
  rule_name text not null,
  criteria_type text not null check (criteria_type in ('score', 'position', 'participation')),
  min_score_pct numeric(5,2) check (min_score_pct between 0 and 100),
  max_score_pct numeric(5,2) check (max_score_pct between 0 and 100),
  target_position integer check (target_position > 0),
  allow_multiple boolean not null default true,
  is_enabled boolean not null default true,
  priority integer not null default 0,
  created_at timestamptz not null default now(),
  check (
    (criteria_type = 'score' and min_score_pct is not null and max_score_pct is not null and max_score_pct >= min_score_pct)
    or (criteria_type = 'position' and target_position is not null)
    or (criteria_type = 'participation')
  )
);

create index if not exists idx_cert_rules_quiz on public.certificate_rules(quiz_id, is_enabled);

create table if not exists public.issued_certificates (
  id uuid primary key default gen_random_uuid(),
  certificate_code text not null unique, -- e.g. QA-2026-9941
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  participant_id uuid not null references public.participants(id) on delete cascade,
  rule_id uuid references public.certificate_rules(id) on delete set null,
  template_id uuid references public.certificate_templates(id) on delete set null,
  recipient_name text not null,
  competition_title text not null,
  institution text not null default '',
  issuer_name text not null default '',
  award_label text not null,
  score_pct numeric(5,2) not null,
  score_detail text not null,
  rank_position integer,
  template_snapshot jsonb not null default '{}'::jsonb,
  issued_at timestamptz not null default now(),
  unique (participant_id, rule_id)
);

create index if not exists idx_issued_certs_code on public.issued_certificates(certificate_code);
create index if not exists idx_issued_certs_tenant on public.issued_certificates(tenant_id);

-- ----------------------------------------------------------------------------
-- 17. Feedback Forms & 18. Feedback Responses
-- ----------------------------------------------------------------------------
create table if not exists public.feedback_forms (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid not null unique references public.quizzes(id) on delete cascade,
  title text not null default 'Competition Feedback',
  is_required boolean not null default true,
  fields jsonb not null default '[
    {"key":"rating","label":"Overall Experience","type":"rating","required":true},
    {"key":"comment","label":"Comments","type":"long_answer","required":false}
  ]'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists public.feedback_responses (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.admins(tenant_id) on delete cascade,
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  participant_id uuid references public.participants(id) on delete set null,
  respondent_name text,
  rating integer check (rating between 1 and 5),
  answers jsonb not null default '{}'::jsonb,
  submitted_at timestamptz not null default now()
);

create index if not exists idx_feedback_quiz on public.feedback_responses(quiz_id, submitted_at desc);

-- ----------------------------------------------------------------------------
-- 19. Activity Logs (Owner & Admin audit trail)
-- ----------------------------------------------------------------------------
create table if not exists public.activity_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references auth.users(id) on delete set null,
  actor_role text not null check (actor_role in ('owner', 'admin', 'participant', 'system')),
  tenant_id uuid references public.admins(tenant_id) on delete set null,
  action text not null,
  entity_type text not null,
  entity_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_activity_tenant on public.activity_logs(tenant_id, created_at desc);
create index if not exists idx_activity_created on public.activity_logs(created_at desc);

-- ----------------------------------------------------------------------------
-- Updated-at trigger helper
-- ----------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_admins_updated on public.admins;
create trigger trg_admins_updated before update on public.admins for each row execute function public.set_updated_at();
drop trigger if exists trg_quizzes_updated on public.quizzes;
create trigger trg_quizzes_updated before update on public.quizzes for each row execute function public.set_updated_at();
drop trigger if exists trg_plans_updated on public.subscription_plans;
create trigger trg_plans_updated before update on public.subscription_plans for each row execute function public.set_updated_at();
drop trigger if exists trg_subscriptions_updated on public.subscriptions;
create trigger trg_subscriptions_updated before update on public.subscriptions for each row execute function public.set_updated_at();
drop trigger if exists trg_cert_tpl_updated on public.certificate_templates;
create trigger trg_cert_tpl_updated before update on public.certificate_templates for each row execute function public.set_updated_at();
