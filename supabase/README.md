# QuizArena — Supabase Backend Setup

This directory contains production-ready PostgreSQL migrations implementing full **multi-tenant SaaS isolation (RLS)**, **Owner billing workflows**, **server-side Quiz PIN validation**, **verifiable certificates**, and **tenant-scoped Storage buckets**.

## Migrations (run in order)
1. `migrations/001_initial_schema.sql` — 19 tables/views (`owners`, `platform_settings`, `admins`, `subscription_plans`, `subscriptions`, `payments`, `quizzes`, `questions`, `question_options`, `participants`, `answers`, `results`, `leaderboards`, `certificate_templates`, `certificate_rules`, `issued_certificates`, `feedback_forms`, `feedback_responses`, `activity_logs`) with constraints, unique keys, indexes, and `updated_at` triggers.
2. `migrations/002_rls_policies.sql` — Database-level Row Level Security on every table (`is_owner()`, `current_tenant_id()`, `has_active_subscription()`).
3. `migrations/003_rpc_functions.sql` — `SECURITY DEFINER` RPCs: `validate_quiz_pin`, `verify_certificate`, and `approve_payment_request`.
4. `migrations/004_storage_buckets.sql` — Storage buckets (`payment-proofs`, `certificate-templates`, `certificate-assets`, `question-images`, `platform-assets`) with folder-prefix tenant isolation.

## Quick Setup
1. Create a Supabase project and enable Email + Phone (OTP) auth providers.
2. Push migrations using Supabase CLI (`supabase db push`) or run each SQL file in the Supabase SQL Editor.
3. Insert your Owner user's `auth.users.id` into `public.owners`. Never embed Owner credentials or `service_role` keys in frontend code.
4. Copy `.env.example` to `.env.local` and fill in `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`.

> **Status note**: These migrations have been authored and syntax-reviewed statically, but **not yet executed** against a live Supabase instance because no Supabase project credentials or Node/CLI tools are connected in this workspace.
