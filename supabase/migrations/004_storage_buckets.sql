-- ============================================================================
-- QuizArena Multi-Tenant SaaS Platform
-- Migration 004: Supabase Storage Buckets & Tenant-Isolated Policies
-- Includes INSERT + SELECT + UPDATE so upsert works safely.
-- Convention: tenant files are stored under "<tenant_id>/<filename>"
-- ============================================================================

insert into storage.buckets (id, name, public) values
  ('payment-proofs', 'payment-proofs', false),
  ('certificate-templates', 'certificate-templates', false),
  ('certificate-assets', 'certificate-assets', true),
  ('question-images', 'question-images', true),
  ('platform-assets', 'platform-assets', true)
on conflict (id) do nothing;

-- Payment proofs (private: owning tenant & Owner)
create policy "payment_proofs_select" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'payment-proofs'
    and ((storage.foldername(name))[1] = public.current_tenant_id()::text or public.is_owner())
  );
create policy "payment_proofs_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'payment-proofs'
    and (storage.foldername(name))[1] = public.current_tenant_id()::text
  );
create policy "payment_proofs_update" on storage.objects
  for update to authenticated
  using (bucket_id = 'payment-proofs' and (storage.foldername(name))[1] = public.current_tenant_id()::text)
  with check (bucket_id = 'payment-proofs' and (storage.foldername(name))[1] = public.current_tenant_id()::text);

-- Certificate templates (private: tenant isolation + upsert support)
create policy "cert_templates_storage_select" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'certificate-templates'
    and ((storage.foldername(name))[1] = public.current_tenant_id()::text or public.is_owner())
  );
create policy "cert_templates_storage_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'certificate-templates'
    and (storage.foldername(name))[1] = public.current_tenant_id()::text
  );
create policy "cert_templates_storage_update" on storage.objects
  for update to authenticated
  using (bucket_id = 'certificate-templates' and (storage.foldername(name))[1] = public.current_tenant_id()::text)
  with check (bucket_id = 'certificate-templates' and (storage.foldername(name))[1] = public.current_tenant_id()::text);
create policy "cert_templates_storage_delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'certificate-templates' and (storage.foldername(name))[1] = public.current_tenant_id()::text);

-- Certificate assets (logos, signatures — public read, tenant write)
create policy "cert_assets_public_read" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'certificate-assets');
create policy "cert_assets_tenant_insert" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'certificate-assets' and (storage.foldername(name))[1] = public.current_tenant_id()::text);
create policy "cert_assets_tenant_update" on storage.objects
  for update to authenticated
  using (bucket_id = 'certificate-assets' and (storage.foldername(name))[1] = public.current_tenant_id()::text)
  with check (bucket_id = 'certificate-assets' and (storage.foldername(name))[1] = public.current_tenant_id()::text);

-- Question images (public read, tenant-isolated write)
create policy "question_images_public_read" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'question-images');
create policy "question_images_tenant_insert" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'question-images' and (storage.foldername(name))[1] = public.current_tenant_id()::text);
create policy "question_images_tenant_update" on storage.objects
  for update to authenticated
  using (bucket_id = 'question-images' and (storage.foldername(name))[1] = public.current_tenant_id()::text)
  with check (bucket_id = 'question-images' and (storage.foldername(name))[1] = public.current_tenant_id()::text);

-- Platform assets (UPI QR — public read, Owner-only write)
create policy "platform_assets_public_read" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'platform-assets');
create policy "platform_assets_owner_write" on storage.objects
  for all to authenticated
  using (bucket_id = 'platform-assets' and public.is_owner())
  with check (bucket_id = 'platform-assets' and public.is_owner());
