-- Existing grants have no trustworthy first-grant history. Each account
-- starts its cohort at the first explicit grant observed under this schema.
alter table analytics_consent
  add column if not exists first_grant_observed_at timestamptz;

alter table analytics_events
  drop constraint if exists analytics_events_type,
  add constraint analytics_events_type check (event_type in (
    'app_active',
    'import_finished',
    'reading_interval',
    'listening_interval',
    'review_started',
    'review_completed',
    'help_shown'
  ));
