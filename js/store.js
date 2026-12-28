/**
 * QuizArena Shared Client-Side Store (Clean — Zero Fake/Duplicate Seed Data)
 * Real plans/settings sync automatically from Supabase (esvuhqiqlqexppbdsmig).
 */
(function () {
  const OLD_KEY = 'quizarena_saas_state_v1';
  const STORAGE_KEY = 'quizarena_saas_state_v2';

  // Purge legacy cached mock data automatically
  try { localStorage.removeItem(OLD_KEY); } catch {}

  const DEFAULT_STATE = {
    theme: 'dark',
    branding: { siteName: 'QuizArena', siteLogoUrl: '' },
    liveCounts: { activeQuizzes: 0, totalParticipants: 0, totalCertificates: 0 },
    publicQuizzes: [],
    ownerAccount: null, // legacy unused — server-verified only
    ownerLoggedIn: false,
    currentAdminEmail: '',
    currentAdminId: '',
    selectedQuizId: '',

    trialSettings: {
      enabled: true,
      durationDays: 14,
      maxQuizzes: 3,
      maxParticipants: 100,
      emailLimit: 1,
      phoneLimit: 1,
    },

    upiSettings: {
      upiId: '',
      phone: '',
      merchantName: 'QuizArena',
      qrImage: '',
    },

    // Plans are hydrated live from Supabase `public.subscription_plans`
    plans: [],

    admins: [],
    payments: [],
    revenueMonthly: [],
    activityLogs: [],
    quizzes: [],
    participants: [],
    certificates: {},
    feedbackResponses: [],

    certificateTemplate: {
      theme: 'purple',
      heading: 'Certificate of Achievement',
      orgHeader: 'OFFICIAL CREDENTIAL',
      subtext: 'This credential is proudly awarded to',
      signerName: 'Authorized Signatory',
      signerTitle: 'Competition Chair',
      fontFamily: 'Space Grotesk',
      nameFontSize: 36,
      bold: true,
      italic: false,
      underline: false,
      accentColor: '#06B6D4',
      logoDataUrl: '',
      signatureDataUrl: '',
      bgDataUrl: '',
      allowMultiple: true,
      rules: [],
    },
  };

  function clone(obj) {
    return JSON.parse(JSON.stringify(obj));
  }

  function load() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) {
        const fresh = clone(DEFAULT_STATE);
        localStorage.setItem(STORAGE_KEY, JSON.stringify(fresh));
        return fresh;
      }
      const parsed = JSON.parse(raw);
      return Object.assign(clone(DEFAULT_STATE), parsed);
    } catch {
      return clone(DEFAULT_STATE);
    }
  }

  function save(state) {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch {
      // Ignore quota errors cleanly
    }
  }

  window.QuizArenaStore = {
    KEY: STORAGE_KEY,
    getState: load,
    setState: function (next) {
      save(next);
      return next;
    },
    update: function (mutator) {
      const state = load();
      const result = mutator(state);
      save(state);
      return result !== undefined ? result : state;
    },
    reset: function () {
      const fresh = clone(DEFAULT_STATE);
      save(fresh);
      return fresh;
    },
    generateQuizPin: function () {
      const state = load();
      const used = new Set(state.quizzes.map((q) => String(q.pin || '').toUpperCase()));
      let pin;
      do {
        pin = String(Math.floor(100000 + Math.random() * 899999));
      } while (used.has(pin));
      return pin;
    },
    getCurrentAdmin: function () {
      const state = load();
      if (!state.currentAdminId && !state.currentAdminEmail) return null;
      return state.admins.find(
        (a) =>
          (state.currentAdminId && a.id === state.currentAdminId) ||
          (state.currentAdminEmail && a.email && a.email.toLowerCase() === state.currentAdminEmail.toLowerCase())
      ) || null;
    },
    logoutAdmin: function () {
      const state = load();
      state.currentAdminId = '';
      state.currentAdminEmail = '';
      save(state);
    },
    findQuizByPin: function (pin) {
      const cleaned = String(pin || '').replace(/[^A-Za-z0-9]/g, '').toUpperCase();
      if (!cleaned) return null;
      const state = load();
      return state.quizzes.find((q) => String(q.pin).replace(/[^A-Za-z0-9]/g, '').toUpperCase() === cleaned) || null;
    },
    isQuizPinActive: function (quiz) {
      if (!quiz) return { ok: false, reason: 'Quiz PIN not found.' };
      if (quiz.status !== 'Published') return { ok: false, reason: 'This quiz is not published yet.' };
      if (quiz.pinEnabled === false) return { ok: false, reason: 'This Quiz PIN has been disabled by the organizer.' };
      if (quiz.pinExpiresAt && new Date(quiz.pinExpiresAt + 'T23:59:59') < new Date()) {
        return { ok: false, reason: 'This Quiz PIN has expired.' };
      }
      return { ok: true };
    },
    logActivity: function (actor, role, action) {
      const state = load();
      if (!Array.isArray(state.activityLogs)) state.activityLogs = [];
      state.activityLogs.unshift({
        id: 'log-' + Date.now(),
        actor: actor || 'System',
        role: role || 'System',
        action,
        time: new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }) +
          ' · ' + new Date().toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' }),
      });
      if (state.activityLogs.length > 50) state.activityLogs.length = 50;
      save(state);
    },
    getQuizStats: function (quizId) {
      const state = load();
      const quiz = state.quizzes.find((q) => q.id === quizId) || state.quizzes[0] || null;
      if (!quiz) {
        return {
          quiz: null,
          participants: [],
          totalDisplay: 0,
          avgPct: 0,
          passPct: 0,
          top3: [],
          distribution: [0, 0, 0, 0, 0],
          feedback: [],
        };
      }
      const rows = state.participants.filter((p) => p.quizId === quiz.id);
      const sorted = rows.slice().sort((a, b) => b.scorePct - a.scorePct || a.timeSec - b.timeSec);
      const avg = rows.length ? rows.reduce((s, r) => s + r.scorePct, 0) / rows.length : 0;
      const passCount = rows.filter((r) => r.scorePct >= quiz.passMark).length;
      const passPct = rows.length ? (passCount / rows.length) * 100 : 0;
      const dist = [0, 0, 0, 0, 0];
      rows.forEach((r) => {
        if (r.scorePct < 50) dist[0]++;
        else if (r.scorePct < 70) dist[1]++;
        else if (r.scorePct < 80) dist[2]++;
        else if (r.scorePct < 90) dist[3]++;
        else dist[4]++;
      });
      return {
        quiz,
        participants: sorted,
        totalDisplay: rows.length,
        avgPct: Number(avg.toFixed(1)),
        passPct: Number(passPct.toFixed(1)),
        top3: sorted.slice(0, 3),
        distribution: dist,
        feedback: state.feedbackResponses.filter((f) => f.quizId === quiz.id),
      };
    },
    generateCertId: function () {
      const state = load();
      const year = new Date().getFullYear();
      let id;
      do {
        id = `QA-${year}-${Math.floor(1000 + Math.random() * 8999)}`;
      } while (state.certificates[id]);
      return id;
    },
    determineTier: function (scorePct, rank) {
      const state = load();
      const rules = (state.certificateTemplate && state.certificateTemplate.rules) || [];
      const active = rules.filter((r) => r.enabled);
      const matched = [];
      for (const rule of active) {
        if (rule.type === 'Position' && rank === rule.position) matched.push(rule.name);
        else if (rule.type === 'Score' && scorePct >= (rule.minScore || 0)) {
          if (!matched.includes(rule.name)) {
            matched.push(rule.name);
            break;
          }
        }
      }
      if (!matched.length) {
        const partRule = active.find((r) => r.type === 'Participation');
        return partRule ? partRule.name : 'Participation Certificate';
      }
      if (state.certificateTemplate.allowMultiple && matched.length > 1) {
        return matched.join(' & ');
      }
      return matched[0];
    },
  };
})();
