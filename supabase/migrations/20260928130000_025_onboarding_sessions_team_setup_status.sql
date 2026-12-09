-- Migration 025: Explicit Team setup status on onboarding_sessions
-- Allowed values: 'pending', 'completed', 'skipped'

ALTER TABLE public.onboarding_sessions
  ADD COLUMN IF NOT EXISTS team_setup_status text DEFAULT 'pending'
    CHECK (team_setup_status IN ('pending', 'completed', 'skipped')),
  ADD COLUMN IF NOT EXISTS team_setup_completed_at timestamptz NULL;

COMMENT ON COLUMN public.onboarding_sessions.team_setup_status IS
  'Explicit status of team invitation step: pending, completed, or skipped. Does not rely on team member counts.';
