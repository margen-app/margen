import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const migrationsDir = fileURLToPath(new URL('../migrations/', import.meta.url));

function sslFor(url, env) {
  const raw = env.DATABASE_SSL;
  if (raw === 'disable') return false;
  if (raw === 'require') return { rejectUnauthorized: false };
  let host = '';
  try {
    host = new URL(url).hostname;
  } catch {
    return false;
  }
  if (host === 'localhost' || host === '127.0.0.1' || host.endsWith('.railway.internal')) {
    return false;
  }
  return { rejectUnauthorized: false };
}

/// Applies every migration the database has not recorded yet. The server calls
/// this at boot so a deploy cannot start against empty tables; the CLI keeps
/// the same entry point for local databases. Applying an already-recorded
/// migration is a no-op.
export async function runMigrations({
  connectionString = process.env.DATABASE_URL?.trim(),
  env = process.env,
  log = console.log,
} = {}) {
  if (!connectionString) {
    throw new Error('DATABASE_URL is not set. Point it at the Railway PostgreSQL service.');
  }
  let pg;
  try {
    pg = await import('pg');
  } catch {
    throw new Error('Install the backend dependencies first: npm install --prefix backend');
  }
  const Pool = pg.default?.Pool ?? pg.Pool;
  const pool = new Pool({
    connectionString,
    ssl: sslFor(connectionString, env),
    max: 1,
    application_name: 'margen-migrate',
  });

  const applied = [];
  const skipped = [];
  try {
    await pool.query(
      'create table if not exists margen_schema_migrations (version text primary key, applied_at timestamptz not null default now())'
    );
    const recorded = new Set(
      (await pool.query('select version from margen_schema_migrations')).rows.map((row) => row.version)
    );
    const files = (await readdir(migrationsDir))
      .filter((name) => name.endsWith('.sql'))
      .sort();
    for (const file of files) {
      const version = file.replace(/\.sql$/, '');
      if (recorded.has(version)) {
        skipped.push(version);
        log(`skip ${version}`);
        continue;
      }
      const sql = await readFile(join(migrationsDir, file), 'utf8');
      const client = await pool.connect();
      try {
        await client.query('begin');
        await client.query(sql);
        await client.query(
          'insert into margen_schema_migrations (version) values ($1) on conflict (version) do nothing',
          [version]
        );
        await client.query('commit');
        applied.push(version);
        log(`applied ${version}`);
      } catch (error) {
        await client.query('rollback').catch(() => {});
        throw error;
      } finally {
        client.release();
      }
    }
  } finally {
    await pool.end().catch(() => {});
  }
  return { applied, skipped };
}

async function main() {
  try {
    await runMigrations();
  } catch (error) {
    console.error(`Migration failed: ${error?.message ?? error}`);
    process.exitCode = 1;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main();
}