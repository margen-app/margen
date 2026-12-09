import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const migrationsDir = fileURLToPath(new URL('../migrations/', import.meta.url));

function sslFor(url) {
  const raw = process.env.DATABASE_SSL;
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

async function main() {
  const connectionString = process.env.DATABASE_URL?.trim();
  if (!connectionString) {
    console.error('DATABASE_URL is not set. Point it at the Railway PostgreSQL service.');
    process.exitCode = 1;
    return;
  }
  let pg;
  try {
    pg = await import('pg');
  } catch {
    console.error('Install the backend dependencies first: npm install --prefix backend');
    process.exitCode = 1;
    return;
  }
  const Pool = pg.default?.Pool ?? pg.Pool;
  const pool = new Pool({
    connectionString,
    ssl: sslFor(connectionString),
    max: 1,
    application_name: 'margen-migrate',
  });

  try {
    await pool.query(
      'create table if not exists margen_schema_migrations (version text primary key, applied_at timestamptz not null default now())'
    );
    const applied = new Set(
      (await pool.query('select version from margen_schema_migrations')).rows.map((row) => row.version)
    );
    const files = (await readdir(migrationsDir))
      .filter((name) => name.endsWith('.sql'))
      .sort();
    for (const file of files) {
      const version = file.replace(/\.sql$/, '');
      if (applied.has(version)) {
        console.log(`skip ${version}`);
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
        console.log(`applied ${version}`);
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
}

main().catch((error) => {
  console.error(`Migration failed: ${error?.message ?? error}`);
  process.exitCode = 1;
});