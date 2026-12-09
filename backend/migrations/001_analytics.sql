-- Margen analytics schema (Supabase Auth identity, Railway PostgreSQL data).
--
-- Supabase owns account credentials and issues the access tokens the backend
-- verifies. This database stores only the internal account link, the
-- analytics consent flag, whitelisted structured activity events, and provider
-- usage counters. It never stores imported text, titles, file paths,
-- explanations, Repaso questions, answers, citations, or scores.
--
-- Identity: margen_accounts.user_id is the Supabase `sub` UUID taken from a
-- verified token by the Node backend. The iPhone and browser never write here
-- directly. There is no public database port; only the backend service
-- connects through Railway private networking (DATABASE_URL).
--
-- Retention (team decision, recorded in docs/accounts-and-analytics-plan.md):
-- keep raw analytics events and provider usage for 13 months, then delete or
-- roll up. The dashboard team owns that job. Account deletion must delete
-- margen_accounts for the user (cascades consent and events) and null out
-- provider_usage.user_id (set null), keeping only anonymous spend totals.

create table if not exists margen_schema_migrations (
  version text primary key,
  applied_at timestamptz not null default now()
);

create table if not exists margen_accounts (
  user_id uuid primary key,
  -- Optional, reader-chosen display name copied from Supabase user metadata.
  -- Email addresses and passwords are never stored here.
  username text,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  constraint margen_accounts_username_length
    check (username is null or char_length(username) between 2 and 32)
);

create table if not exists analytics_consent (
  user_id uuid primary key references margen_accounts(user_id) on delete cascade,
  granted boolean not null,
  policy_version text not null,
  updated_at timestamptz not null default now()
);

create table if not exists analytics_events (
  id bigserial primary key,
  user_id uuid not null references margen_accounts(user_id) on delete cascade,
  -- Stable client-generated event ID: retries insert the same row only once.
  client_event_id uuid not null,
  event_type text not null,
  schema_version smallint not null default 1,
  occurred_at timestamptz not null,
  received_at timestamptz not null default now(),
  -- Pre-validated whitelist output: enum values, dates, durations, opaque IDs.
  fields jsonb not null,
  constraint analytics_events_fields_object check (jsonb_typeof(fields) = 'object'),
  constraint analytics_events_fields_size check (pg_column_size(fields) <= 1024),
  constraint analytics_events_type check (event_type in (
    'app_active',
    'import_finished',
    'reading_interval',
    'listening_interval',
    'review_started',
    'review_completed'
  )),
  constraint analytics_events_dedup unique (user_id, client_event_id)
);

create index if not exists analytics_events_user_time_idx
  on analytics_events (user_id, occurred_at desc);
create index if not exists analytics_events_type_time_idx
  on analytics_events (event_type, occurred_at desc);
create index if not exists analytics_events_user_type_time_idx
  on analytics_events (user_id, event_type, occurred_at desc);

create table if not exists provider_usage (
  id bigserial primary key,
  -- One row per attempt that reached (or tried to reach) a provider. Retries
  -- create a new attempt and can therefore have real provider spend of their
  -- own.
  attempt_id uuid not null unique,
  user_id uuid references margen_accounts(user_id) on delete set null,
  action text not null,
  provider text not null,
  model text not null,
  outcome text not null,
  latency_ms integer not null,
  prompt_tokens integer,
  completion_tokens integer,
  total_tokens integer,
  -- False means the provider did not report usage: the row is unknown, never
  -- estimated from text length or price tables.
  usage_known boolean not null default false,
  created_at timestamptz not null default now(),
  constraint provider_usage_action check (action in (
    'claro', 'pista', 'explica', 'repaso', 'speech'
  )),
  constraint provider_usage_outcome check (outcome in (
    'ok', 'rejected', 'provider_error', 'timeout', 'not_configured', 'invalid_request'
  )),
  constraint provider_usage_latency check (latency_ms >= 0 and latency_ms <= 300000),
  constraint provider_usage_tokens check (
    (prompt_tokens is null or prompt_tokens >= 0) and
    (completion_tokens is null or completion_tokens >= 0) and
    (total_tokens is null or total_tokens >= 0)
  )
);

create index if not exists provider_usage_user_time_idx
  on provider_usage (user_id, created_at desc);
create index if not exists provider_usage_action_time_idx
  on provider_usage (action, created_at desc);
create index if not exists provider_usage_unassociated_time_idx
  on provider_usage (created_at desc)
  where user_id is null;

insert into margen_schema_migrations (version)
values ('001_analytics')
on conflict (version) do nothing;