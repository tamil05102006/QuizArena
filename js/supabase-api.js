/**
 * QuizArena Live Supabase API Client
 * Cross-network cloud sync, server-verified Owner & Admin sessions, branding,
 * trial expiry enforcement, and Realtime auto-updates across ALL portals.
 */
(function () {
  function getClient() {
    return typeof window.createQuizArenaSupabase === 'function'
      ? window.createQuizArenaSupabase()
      : null;
  }

  async function callRpc(name, params) {
    const sb = getClient();
    if (!sb) return { ok: false, offline: true, error: 'Cannot reach Supabase server. Check your internet connection.' };
    try {
      const { data, error } = await sb.rpc(name, params || {});
      if (error) return { ok: false, error: error.message };
      return data || { ok: false, error: 'Unexpected empty response.' };
    } catch (err) {
      return { ok: false, offline: true, error: (err && err.message) || 'Network error.' };
    }
  }

  function renderStatusBadge(containerSelector) {
    const target = document.querySelector(containerSelector);
    if (!target || document.getElementById('qa-backend-badge')) return;
    const sb = getClient();
    const badge = document.createElement('span');
    badge.id = 'qa-backend-badge';
    badge.className = 'no-print inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-label-sm font-label border border-light-outline-variant dark:border-dark-outline-variant bg-light-surface-container dark:bg-dark-surface-container whitespace-nowrap';
    badge.innerHTML = `<span class="w-2 h-2 rounded-full ${sb ? 'bg-success' : 'bg-warning'}"></span><span>${sb ? 'Live Sync' : 'Offline'}</span>`;
    target.prepend(badge);
  }

  function setSyncDotState(live) {
    const badge = document.getElementById('qa-backend-badge');
    if (!badge) return;
    const dot = badge.querySelector('span:first-child');
    const txt = badge.querySelector('span:last-child');
    if (dot) dot.className = `w-2 h-2 rounded-full ${live ? 'bg-success qa-live-dot' : 'bg-warning'}`;
    if (txt) txt.textContent = live ? 'Live Sync' : 'Syncing...';
  }

  // Legacy Auth helpers kept for backward compatibility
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
    const { data, error } = await sb.auth.signUp({ email, password, options: { data: { full_name: fullName } } });
    if (error) return { ok: false, error: error.message };
    return { ok: true, user: data.user, needsEmailConfirm: !data.session };
  }
  async function signIn(email, password) {
    const sb = getClient();
    if (!sb) return { ok: false, offline: true, error: 'Supabase SDK unavailable' };
    const { data, error } = await sb.auth.signInWithPassword({ email, password });
    if (error) return { ok: false, error: error.message };
    return { ok: true, session: data.session, user: data.user };
  }
  async function signOut() {
    const sb = getClient();
    if (!sb) return;
    await sb.auth.signOut().catch(() => {});
  }
  async function resetPassword(email) {
    const sb = getClient();
    if (!sb) return { ok: false, offline: true, error: 'Supabase SDK unavailable' };
    const { error } = await sb.auth.resetPasswordForEmail(email);
    return error ? { ok: false, error: error.message } : { ok: true };
  }
  async function checkIsOwner() {
    const sb = getClient();
    if (!sb) return false;
    const session = await getSession();
    if (!session) return false;
    const { data } = await sb.rpc('is_owner');
    return Boolean(data);
  }

  // ------------------------------------------------------------------
  // Owner Server-Side RPCs (protected by owner_sessions token)
  // ------------------------------------------------------------------
  const verifyOwnerLogin = (username, password) => callRpc('verify_owner_login', { p_username: username, p_password: password });
  const ownerLogout = (token) => callRpc('owner_logout', { p_token: token });
  const ownerGetDashboard = (token) => callRpc('owner_get_dashboard', { p_token: token });
  const ownerUpdateBranding = (token, siteName, siteLogoUrl) => callRpc('owner_update_branding', { p_token: token, p_site_name: siteName, p_site_logo_url: siteLogoUrl });
  const ownerUpdateTrialSettings = (token, s) => callRpc('owner_update_trial_settings', {
    p_token: token, p_enabled: s.enabled, p_days: s.durationDays, p_quizzes: s.maxQuizzes,
    p_participants: s.maxParticipants, p_email_limit: s.emailLimit, p_phone_limit: s.phoneLimit,
  });
  const ownerUpdateUpiSettings = (token, upiId, phone, qrUrl) => callRpc('owner_update_upi_settings', {
    p_token: token, p_upi_id: upiId, p_upi_phone: phone, p_upi_qr_url: qrUrl === undefined ? null : qrUrl,
  });
  const ownerCreatePlan = (token, p) => callRpc('owner_create_plan', {
    p_token: token, p_name: p.name, p_price: p.price, p_days: p.durationDays, p_features: p.features,
  });
  const ownerTogglePlan = (token, planId) => callRpc('owner_toggle_plan', { p_token: token, p_plan_id: planId });
  const ownerUpdatePlan = (token, p) => callRpc('owner_update_plan', {
    p_token: token, p_plan_id: p.id, p_name: p.name, p_price: p.price, p_days: p.durationDays,
    p_features: p.features, p_cycle: p.cycle || 'custom', p_featured: Boolean(p.featured),
  });
  const ownerDeletePlan = (token, planId) => callRpc('owner_delete_plan', { p_token: token, p_plan_id: planId });
  const ownerCreateTrialAdmin = (token, a) => callRpc('owner_create_trial_admin', {
    p_token: token, p_username: a.username, p_password: a.password, p_phone: a.phone,
    p_name: a.name, p_institution: a.institution, p_days: a.days,
  });
  const ownerUpdateAdmin = (token, a) => callRpc('owner_update_admin', {
    p_token: token, p_admin_id: a.id, p_name: a.name, p_username: a.username,
    p_institution: a.institution, p_phone: a.phone, p_plan: a.plan, p_status: a.status, p_expiry_date: a.expiryDate,
  });
  const ownerManageAdmin = (token, adminId, action, days) => callRpc('owner_manage_admin', {
    p_token: token, p_admin_id: adminId, p_action: action, p_days: days || 30,
  });
  const ownerDecidePayment = (token, paymentId, approve) => callRpc('owner_decide_payment', {
    p_token: token, p_payment_id: paymentId, p_approve: Boolean(approve),
  });
  const ownerUpdatePayment = (token, p) => callRpc('owner_update_payment', {
    p_token: token, p_payment_id: p.id, p_status: p.status, p_amount: p.amount, p_txn_id: p.txnId,
  });
  const ownerDeletePayment = (token, paymentId) => callRpc('owner_delete_payment', { p_token: token, p_payment_id: paymentId });
  const ownerDeleteLog = (token, logId) => callRpc('owner_delete_log', { p_token: token, p_log_id: Number(logId) });
  const ownerClearLogs = (token) => callRpc('owner_clear_logs', { p_token: token });
  const ownerClearUpi = (token) => callRpc('owner_clear_upi', { p_token: token });

  // ------------------------------------------------------------------
  // Admin Server-Side RPCs (bcrypt + token + trial lock + tenant isolation)
  // ------------------------------------------------------------------
  const cloudAdminRegister = (a) => callRpc('cloud_admin_register', {
    p_username: a.username, p_phone: a.phone, p_password: a.password,
    p_name: a.name || a.username, p_institution: a.institution || 'QuizArena',
  });
  const cloudAdminLogin = (username, password) => callRpc('cloud_admin_login', { p_username: username, p_password: password });
  const cloudAdminLogout = (token) => callRpc('cloud_admin_logout', { p_token: token });
  const cloudAdminSync = (token) => callRpc('cloud_admin_sync', { p_token: token });
  const cloudAdminSaveQuiz = (token, quiz) => callRpc('cloud_admin_save_quiz', { p_token: token, p_quiz: quiz });
  const cloudAdminDeleteQuiz = (token, quizId) => callRpc('cloud_admin_delete_quiz', { p_token: token, p_quiz_id: quizId });
  const cloudAdminSubmitPayment = (token, p) => callRpc('cloud_admin_submit_payment', {
    p_token: token, p_plan_name: p.planName, p_amount: p.amount, p_txn_id: p.txnId, p_proof: p.proof || 'Submitted via Admin Portal',
  });
  const cloudAdminUpdateProfile = (token, p) => callRpc('cloud_admin_update_profile', {
    p_token: token, p_name: p.name, p_institution: p.institution, p_phone: p.phone,
  });
  const cloudAdminSaveCertTemplate = (token, template) => callRpc('cloud_admin_save_cert_template', {
    p_token: token, p_template: template,
  });
  const cloudAdminUpdateParticipant = (token, p) => callRpc('cloud_admin_update_participant', {
    p_token: token, p_participant_id: p.id, p_name: p.name, p_institution: p.institution, p_email: p.email, p_phone: p.phone,
  });
  const cloudAdminDeleteParticipant = (token, participantId) => callRpc('cloud_admin_delete_participant', {
    p_token: token, p_participant_id: participantId,
  });
  const cloudAdminDeleteFeedback = (token, feedbackId) => callRpc('cloud_admin_delete_feedback', {
    p_token: token, p_feedback_id: feedbackId,
  });
  const cloudAdminUpdatePayment = (token, p) => callRpc('cloud_admin_update_payment', {
    p_token: token, p_payment_id: p.id, p_txn_id: p.txnId, p_plan_name: p.planName,
  });
  const cloudAdminDeletePayment = (token, paymentId) => callRpc('cloud_admin_delete_payment', {
    p_token: token, p_payment_id: paymentId,
  });

  // ------------------------------------------------------------------
  // Public / Participant RPCs (cross-network, zero private data leaked)
  // ------------------------------------------------------------------
  const publicGetPortalSnapshot = () => callRpc('public_get_portal_snapshot', {});
  const publicLookupQuizByPin = (pin) => callRpc('public_lookup_quiz_by_pin', { p_pin: pin });
  const publicSubmitCloudAttempt = (quizId, participant, certificate, feedback) => callRpc('public_submit_cloud_attempt', {
    p_quiz_id: quizId, p_participant: participant, p_certificate: certificate || null, p_feedback: feedback || null,
  });
  const publicVerifyCloudCert = (code) => callRpc('public_verify_cloud_cert', { p_code: code });
  const publicGetLeaderboard = (quizId) => callRpc('public_get_leaderboard', { p_quiz_id: quizId || null });

  // Backward-compatible aliases
  const validateQuizPin = (pin) => publicLookupQuizByPin(pin);
  const submitQuizAttempt = (payload) => callRpc('submit_quiz_attempt', payload);
  const submitFeedbackResponse = (payload) => callRpc('submit_feedback_response', payload);
  const verifyCertificate = async (code) => {
    const cloud = await publicVerifyCloudCert(code);
    if (cloud && cloud.found) return cloud;
    return callRpc('verify_certificate', { p_code: code });
  };
  const fetchPublicPlans = async () => {
    const sb = getClient();
    if (!sb) return null;
    const { data } = await sb.from('subscription_plans').select('*').eq('is_active', true).order('price_amount');
    return data || null;
  };
  const fetchPlatformSettings = async () => {
    const sb = getClient();
    if (!sb) return null;
    const { data } = await sb.from('platform_settings').select('*').eq('id', 1).maybeSingle();
    return data || null;
  };
  const approvePayment = (paymentId, approve, note = '') => callRpc('approve_payment_request', {
    p_payment_id: paymentId, p_approve: approve, p_note: note,
  });
  async function uploadTenantFile(bucket, tenantId, file) {
    const sb = getClient();
    if (!sb) return { ok: false, error: 'Supabase SDK unavailable' };
    const path = `${tenantId}/${Date.now()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, '_')}`;
    const { error } = await sb.storage.from(bucket).upload(path, file, { upsert: true });
    return error ? { ok: false, error: error.message } : { ok: true, path };
  }

  // Hydrate public branding, settings, plans, and published quizzes into local cache
  async function syncCatalogIntoLocalCache() {
    try {
      const snap = await publicGetPortalSnapshot();
      if (!snap || !snap.ok) return null;
      window.QuizArenaStore.update((s) => {
        if (snap.branding) s.branding = snap.branding;
        if (snap.plans) s.plans = snap.plans;
        if (snap.trialSettings) {
          s.trialSettings = Object.assign(s.trialSettings || {}, snap.trialSettings);
        }
        if (snap.upiSettings) {
          s.upiSettings = Object.assign(s.upiSettings || {}, snap.upiSettings);
        }
        if (snap.counts) s.liveCounts = snap.counts;
        if (snap.publishedQuizzes) s.publicQuizzes = snap.publishedQuizzes;
      });
      if (window.QuizArenaUI && typeof window.QuizArenaUI.applyWebsiteBranding === 'function') {
        window.QuizArenaUI.applyWebsiteBranding(snap.branding);
      }
      setSyncDotState(true);
      return snap;
    } catch {
      return null;
    }
  }

  // Real-time cross-network subscription (Supabase Realtime + gentle 15s fallback poll + tab focus refresh)
  let _lastSeenVersion = null;
  function subscribeCloudUpdates(onChange) {
    const sb = getClient();
    if (!sb || typeof onChange !== 'function') return () => {};
    let stopped = false;
    let debounceTimer = null;

    const trigger = (scope) => {
      if (stopped) return;
      clearTimeout(debounceTimer);
      debounceTimer = setTimeout(() => {
        if (!stopped) onChange(scope || 'realtime');
      }, 250);
    };

    const channel = sb
      .channel('qa-cloud-sync-' + Math.random().toString(36).slice(2, 8))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'cloud_state_meta' }, (payload) => {
        const nextVer = payload && payload.new && payload.new.version;
        if (nextVer) _lastSeenVersion = nextVer;
        trigger((payload && payload.new && payload.new.last_scope) || 'meta');
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'platform_settings' }, () => trigger('settings'))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'subscription_plans' }, () => trigger('plans'))
      .subscribe();

    const pollVersion = async () => {
      if (stopped || document.hidden) return;
      try {
        const { data } = await sb.from('cloud_state_meta').select('version, last_scope').eq('id', 1).maybeSingle();
        if (data && data.version !== undefined) {
          if (_lastSeenVersion !== null && data.version !== _lastSeenVersion) {
            _lastSeenVersion = data.version;
            trigger(data.last_scope || 'poll');
          } else {
            _lastSeenVersion = data.version;
          }
        }
      } catch {}
    };
    const interval = setInterval(pollVersion, 12000);
    const onVisible = () => { if (!document.hidden) pollVersion(); };
    document.addEventListener('visibilitychange', onVisible);

    return () => {
      stopped = true;
      clearTimeout(debounceTimer);
      clearInterval(interval);
      document.removeEventListener('visibilitychange', onVisible);
      try { sb.removeChannel(channel); } catch {}
    };
  }

  window.QuizArenaAPI = {
    getClient,
    renderStatusBadge,
    setSyncDotState,
    getSession,
    signUpAdmin,
    signIn,
    signOut,
    resetPassword,
    checkIsOwner,
    verifyOwnerLogin,
    ownerLogout,
    ownerGetDashboard,
    ownerUpdateBranding,
    ownerUpdateTrialSettings,
    ownerUpdateUpiSettings,
    ownerCreatePlan,
    ownerTogglePlan,
    ownerUpdatePlan,
    ownerDeletePlan,
    ownerCreateTrialAdmin,
    ownerUpdateAdmin,
    ownerManageAdmin,
    ownerDecidePayment,
    ownerUpdatePayment,
    ownerDeletePayment,
    ownerDeleteLog,
    ownerClearLogs,
    ownerClearUpi,
    cloudAdminRegister,
    cloudAdminLogin,
    cloudAdminLogout,
    cloudAdminSync,
    cloudAdminSaveQuiz,
    cloudAdminDeleteQuiz,
    cloudAdminSubmitPayment,
    cloudAdminUpdateProfile,
    cloudAdminSaveCertTemplate,
    cloudAdminUpdateParticipant,
    cloudAdminDeleteParticipant,
    cloudAdminDeleteFeedback,
    cloudAdminUpdatePayment,
    cloudAdminDeletePayment,
    publicGetPortalSnapshot,
    publicLookupQuizByPin,
    publicSubmitCloudAttempt,
    publicVerifyCloudCert,
    publicGetLeaderboard,
    validateQuizPin,
    submitQuizAttempt,
    submitFeedbackResponse,
    verifyCertificate,
    fetchPublicPlans,
    fetchPlatformSettings,
    approvePayment,
    uploadTenantFile,
    syncCatalogIntoLocalCache,
    subscribeCloudUpdates,
  };

  // Auto-apply branding updates on public pages right away
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => {
      syncCatalogIntoLocalCache();
    });
  } else {
    syncCatalogIntoLocalCache();
  }
})();
