/**
 * Decides what a visitor may see. Signed-out visitors only ever get the sign-in /
 * sign-up screen; there is no guest mode and no auto-login.
 *
 * Demo sessions (no real sign-in) exist only for local development without a
 * Supabase project, never in a production build.
 */
export type AuthGate = 'loading' | 'not-configured' | 'sign-in' | 'app';

/** True only in `vite dev`; always false in a production build and under Node tests. */
export const DEMO_ALLOWED: boolean = Boolean((import.meta as any).env?.DEV);

export function resolveAuthGate(input: {
  loading: boolean;
  hasSession: boolean;
  supabaseConfigured: boolean;
  allowDemo: boolean;
}): AuthGate {
  if (input.loading) return 'loading';
  // A production site without its Supabase settings must not fall back to a fake login.
  if (!input.supabaseConfigured && !input.allowDemo) return 'not-configured';
  return input.hasSession ? 'app' : 'sign-in';
}
