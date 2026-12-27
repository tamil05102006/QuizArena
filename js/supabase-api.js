/**
 * QuizArena Live Supabase API Client
 * Wraps Supabase Auth, REST tables (RLS-enforced), Storage buckets, and RPCs.
 * Falls back cleanly to demo mode when signed out or offline.
 */
(function () {
  function getClient() {
    return typeof window.createQuizArenaSupabase === 'function'
      ? window.createQuizArenaSupabase()
      : null;
  }

  function renderStatusBadge(containerSelector) {
    const target = document.querySelector(containerSelector);
    if (!target) return;
    const sb = getClient();
    const badge = document.createElement('span');
    badge.id = 'qa-backend-badge';
    badge.className = 'no-print inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-label-sm font-label border border-light-outline-variant dark:border-dark-outline-variant bg-light-surface-container dark:bg-dark-surface-container whitespace-nowrap';
    badge.innerHTML = `<span class="w-2 h-2 rounded-full ${sb ? 'bg-success' : 'bg-warning'}"></span><span>${sb ? 'Supabase Live' : 'Demo Store'}</span>`;
    target.prepend(badge);
  }

  async function getSession() {
    const sb = getClient();
    if (!sb) return null;
    const { data, error } = await sb.auth.getSession();
    if (error) return null;
    return data.session || null;
  }

  async function signUpAdmin({ fullName, username, institution, email, phone, password }) {
    const sb = getClient();
    if (!sb) return { ok: false, offline: true, error: 'Supabase SDK unavailable' };
    const { data, error } = await sb.auth.signUp({
      email,
      password,
      options: { data: { full_name: fullName } },
    });
    if (error) return { ok: false, error: error.message };
    if (data.session) {
      const rpc = await sb.rpc('provision_admin_trial', {
        p_full_name: fullName,
        p_username: username,
        p_institution: institution,
        p_phone: phone,
      });
      if (rpc.error) return { ok: false, error: rpc.error.message };
      return { ok: true, user: data.user, trial: rpc.data, needsEmailConfirm: false };
    }
    return {
      ok: true,
      user: data.user,
      needsEmailConfirm: true,
      message: 'Check your email to confirm your account, then sign in to activate your free trial.',
    };
  }

  async function signIn(email, password) {
    const sb = getClient();
    if (!sb) return { ok: false, offline: true, error: 'Supabase SDK unavailable' };
    const { data, error } = await sb.auth.signInWithPassword({ email, password });
    if (error) return { ok: false, error: error.message };
    // Ensure trial row exists on first login after email verification
    const meta = data.user.user_metadata || {};
    const checkAdmin = await sb.from('admins').select('id, tenant_id, full_name, institution, status').eq('id', data.user.id).maybeSingle();
    if (!checkAdmin.data && meta.full_name) {
      await sb.rpc('provision_admin_trial', {
        p_full_name: meta.full_name,
        p_username: email.split('@')[0].replace(/[^a-zA-Z0-9_.-]/g, '_') + '_' + data.user.id.slice(0, 4),
        p_institution: '',
        p_phone: 'pending-' + data.user.id.slice(0, 8),
      });
    }
    return { ok: true, session: data.session, user: data.user };
  }

  async function signOut() {
    const sb = getClient();
    if (!sb) return;
    await sb.auth.signOut();
  }

  async function resetPassword(email) {
    const sb = getClient();
    if (!sb) return { ok: false, offline: true, error: 'Supabase SDK unavailable' };
    const { error } = await sb.auth.resetPasswordForEmail(email);
    if (error) return { ok: false, error: error.message };
    return { ok: true };
  }

  // Public RPCs (work even without signing in!)
  async function validateQuizPin(pin) {
    const sb = getClient();
    if (!sb) return null;
    const { data, error } = await sb.rpc('validate_quiz_pin', { p_pin: pin });
    if (error) return { ok: false, error: error.message };
    return data;
  }

  async function submitQuizAttempt(payload) {
    const sb = getClient();
    if (!sb) return null;
    const { data, error } = await sb.rpc('submit_quiz_attempt', payload);
    if (error) return { ok: false, error: error.message };
    return data;
  }

  async function submitFeedbackResponse(payload) {
    const sb = getClient();
    if (!sb) return null;
    const { data, error } = await sb.rpc('submit_feedback_response', payload);
    if (error) return { ok: false, error: error.message };
    return data;
  }

  async function verifyCertificate(code) {
    const sb = getClient();
    if (!sb) return null;
    const { data, error } = await sb.rpc('verify_certificate', { p_code: code });
    if (error) return { found: false, error: error.message };
    return data;
  }

  async function fetchPublicPlans() {
    const sb = getClient();
    if (!sb) return null;
    const { data, error } = await sb.from('subscription_plans').select('*').eq('is_active', true).order('price_amount');
    if (error) return null;
    return data;
  }

  async function fetchPlatformSettings() {
    const sb = getClient();
    if (!sb) return null;
    const { data, error } = await sb.from('platform_settings').select('*').eq('id', 1).maybeSingle();
    if (error) return null;
    return data;
  }

  // Owner RPC
  async function approvePayment(paymentId, approve, note = '') {
    const sb = getClient();
    if (!sb) return { ok: false, error: 'Supabase SDK unavailable' };
    const { data, error } = await sb.rpc('approve_payment_request', {
      p_payment_id: paymentId,
      p_approve: approve,
      p_note: note,
    });
    if (error) return { ok: false, error: error.message };
    return data;
  }

  async function checkIsOwner() {
    const sb = getClient();
    if (!sb) return false;
    const session = await getSession();
    if (!session) return false;
    const { data } = await sb.rpc('is_owner');
    return Boolean(data);
  }

  async function verifyOwnerLogin(username, password) {
    const sb = getClient();
    if (!sb) return { ok: false, offline: true, error: 'Cannot reach authentication server. Please check your connection.' };
    const { data, error } = await sb.rpc('verify_owner_login', {
      p_username: username,
      p_password: password,
    });
    if (error) return { ok: false, error: error.message };
    return data || { ok: false, error: 'Invalid owner username or password.' };
  }

  // Tenant-isolated Admin Storage helper
  async function uploadTenantFile(bucket, tenantId, file) {
    const sb = getClient();
    if (!sb) return { ok: false, error: 'Supabase SDK unavailable' };
    const safeName = `${Date.now()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, '_')}`;
    const path = `${tenantId}/${safeName}`;
    const { error } = await sb.storage.from(bucket).upload(path, file, { upsert: true });
    if (error) return { ok: false, error: error.message };
    return { ok: true, path };
  }

  // Load live backend catalog / status safely without wiping demo preview
  async function syncCatalogIntoLocalCache() {
    try {
      const plans = await fetchPublicPlans();
      const settings = await fetchPlatformSettings();
      if ((plans && plans.length) || settings) {
        window.QuizArenaStore.update((s) => {
          if (plans && plans.length) {
            s.plans = plans.map((p) => ({
              id: p.id,
              name: p.name,
              cycle: p.billing_cycle,
              durationDays: p.duration_days,
              price: Number(p.price_amount),
              maxQuizzes: p.max_quizzes,
              maxParticipants: p.max_participants,
              features: Array.isArray(p.features) ? p.features.join(' · ') : String(p.features || ''),
              active: p.is_active,
              featured: p.is_featured,
            }));
          }
          if (settings) {
            s.trialSettings = {
              enabled: settings.free_trial_enabled,
              durationDays: settings.free_trial_days,
              maxQuizzes: settings.free_quiz_limit,
              maxParticipants: settings.free_max_participants,
              emailLimit: settings.email_reg_limit,
              phoneLimit: settings.phone_reg_limit,
            };
            if (settings.upi_id) s.upiSettings.upiId = settings.upi_id;
            if (settings.upi_phone) s.upiSettings.phone = settings.upi_phone;
          }
        });
      }
    } catch {
      // Keep local preview working cleanly if network is unreachable
    }
  }

  window.QuizArenaAPI = {
    getClient,
    renderStatusBadge,
    getSession,
    signUpAdmin,
    signIn,
    signOut,
    resetPassword,
    validateQuizPin,
    submitQuizAttempt,
    submitFeedbackResponse,
    verifyCertificate,
    fetchPublicPlans,
    fetchPlatformSettings,
    approvePayment,
    checkIsOwner,
    verifyOwnerLogin,
    uploadTenantFile,
    syncCatalogIntoLocalCache,
  };
})();
