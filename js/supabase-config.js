/**
 * QuizArena Live Supabase Client Configuration
 * Only uses the PUBLIC Project URL and PUBLISHABLE key (safe with RLS enabled).
 * NEVER place service_role keys, secret keys, or Owner credentials in frontend code.
 */
window.QUIZARENA_SUPABASE_CONFIG = {
  url: 'https://esvuhqiqlqexppbdsmig.supabase.co',
  publishableKey: 'sb_publishable_PRTMqf_YY47QKMJ7ZNykog_uvNx7BWa',
  projectRef: 'esvuhqiqlqexppbdsmig',
};

window.createQuizArenaSupabase = function () {
  if (!window.supabase || !window.QUIZARENA_SUPABASE_CONFIG.url) return null;
  if (!window._qaSupabaseClient) {
    window._qaSupabaseClient = window.supabase.createClient(
      window.QUIZARENA_SUPABASE_CONFIG.url,
      window.QUIZARENA_SUPABASE_CONFIG.publishableKey,
      {
        auth: {
          persistSession: true,
          autoRefreshToken: true,
          detectSessionInUrl: true,
        },
      }
    );
  }
  return window._qaSupabaseClient;
};
