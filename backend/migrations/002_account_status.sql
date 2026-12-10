-- Account status, bans, and deletion (moderation logic only, no dashboard).
--
-- The backend verifies Supabase tokens locally, so Supabase's own ban only
-- stops sign-in and refresh: an access token already issued keeps working
-- until its `exp`. The state in this database is therefore the authority. The
-- request path reads it on every authenticated call.
--
-- Deletion removes the Supabase Auth user and then margen_accounts. A tombstone
-- with no foreign key survives that delete, because `ensureAccount` would
-- otherwise recreate the row for any still-valid token. It only needs to
-- outlive the longest access token by a wide margin, then it can be purged.

alter table margen_accounts
  add column if not exists status text not null default 'active',
  add column if not exists banned_at timestamptz,
  -- null means a permanent ban.
  add column if not exists ban_until timestamptz,
  add column if not exists ban_reason text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'margen_accounts_status'
       and conrelid = 'margen_accounts'::regclass
  ) then
    alter table margen_accounts
      add constraint margen_accounts_status
      check (status in ('active', 'banned', 'deleted'));
  end if;
  if not exists (
    select 1 from pg_constraint
     where conname = 'margen_accounts_ban_reason_length'
       and conrelid = 'margen_accounts'::regclass
  ) then
    alter table margen_accounts
      add constraint margen_accounts_ban_reason_length
      check (ban_reason is null or char_length(ban_reason) <= 200);
  end if;
end $$;

create table if not exists margen_account_tombstones (
  user_id uuid primary key,
  deleted_at timestamptz not null default now(),
  -- After this instant the tombstone may be removed: no token issued before
  -- the deletion is still valid. 30 days is far beyond the 1-hour access token.
  purge_after timestamptz not null default now() + interval '30 days',
  -- Set once Supabase Auth confirmed the user no longer exists.
  supabase_deleted_at timestamptz,
  -- Set once margen_accounts was deleted and its cascades ran.
  data_purged_at timestamptz
);

create index if not exists margen_account_tombstones_purge_idx
  on margen_account_tombstones (purge_after);

-- Moderation record. No foreign key: it must outlive the account it describes.
-- `reason` is operator text and never contains reader content.
create table if not exists margen_admin_actions (
  id bigserial primary key,
  target_user_id uuid not null,
  action text not null,
  reason text,
  -- Label sent by the dashboard. Unverifiable until admin JWTs replace the
  -- shared token; kept for accountability, not for authorization.
  actor text,
  outcome text not null,
  created_at timestamptz not null default now(),
  constraint margen_admin_actions_action
    check (action in ('ban', 'unban', 'delete', 'delete_retry')),
  constraint margen_admin_actions_outcome
    check (outcome in ('applied', 'unchanged', 'pending', 'failed')),
  constraint margen_admin_actions_reason_length
    check (reason is null or char_length(reason) <= 200)
);

create index if not exists margen_admin_actions_target_idx
  on margen_admin_actions (target_user_id, created_at desc);

insert into margen_schema_migrations (version)
values ('002_account_status')
on conflict (version) do nothing;