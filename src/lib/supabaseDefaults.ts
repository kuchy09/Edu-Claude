/**
 * The Edu-Claude Supabase project's public settings.
 *
 * These two values are meant to be public: the project URL and the *publishable*
 * key are shipped to every browser anyway, and access is controlled by row-level
 * security in the database. NEVER put a secret key (`sb_secret_…`, or the
 * service-role key) here; the test in supabaseDefaults.test.ts refuses it.
 *
 * They are only used in production builds, and only when no VITE_… / NEXT_PUBLIC_…
 * variable is set, so a missing Vercel setting can no longer take the site offline.
 * Setting the variables still overrides them (for example for a staging project).
 */
export const PRODUCTION_SUPABASE_URL = 'https://cufdxbqhmqbvdethodyb.supabase.co';
export const PRODUCTION_SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_1FShXZFjP1iLf2Uezds8TA__-lVs7SI';

const isProductionBuild = Boolean((import.meta as any).env?.PROD);

/** Empty outside production builds, so local development never touches the live project by accident. */
export const DEFAULT_SUPABASE_URL = isProductionBuild ? PRODUCTION_SUPABASE_URL : '';
export const DEFAULT_SUPABASE_PUBLISHABLE_KEY = isProductionBuild ? PRODUCTION_SUPABASE_PUBLISHABLE_KEY : '';

/** The older "Edu AI" Supabase project. This site must never connect to it. */
export const BLOCKED_SUPABASE_PROJECT_REFS = ['bkvqckohhppylmgmfyod'];

/**
 * Chooses the Supabase settings the site uses.
 * - Settings from the environment win, EXCEPT a URL that points at a blocked project
 *   (for example variables copied over from the old edu-ai Vercel project): then both
 *   the URL and key fall back to the built-in Edu-Claude values, so the URL and key
 *   can never end up from different projects.
 * - With nothing set, the built-in values are used (production builds only).
 */
export function resolveSupabaseConfig(
  env: { url?: string; key?: string },
  defaults: { url: string; key: string } = {
    url: DEFAULT_SUPABASE_URL,
    key: DEFAULT_SUPABASE_PUBLISHABLE_KEY,
  },
): { url: string; key: string } {
  const url = (env.url ?? '').trim();
  const key = (env.key ?? '').trim();
  const blocked = BLOCKED_SUPABASE_PROJECT_REFS.some((ref) => url.includes(ref));
  if (blocked) return { ...defaults };
  return { url: url || defaults.url, key: key || defaults.key };
}
