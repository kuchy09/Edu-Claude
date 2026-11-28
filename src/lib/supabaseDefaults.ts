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
