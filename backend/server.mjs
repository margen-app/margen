import { createMargenServer } from './app.mjs';
import { createPostgresStore } from './store.mjs';
import { runMigrations } from './scripts/migrate.mjs';

const port = Number(process.env.PORT || 8787);

let analyticsStore = null;
if (process.env.DATABASE_URL?.trim()) {
  try {
    // A deploy must not start against empty tables. Migrations are recorded in
    // margen_schema_migrations, so running them on every boot is a no-op once
    // the database is current.
    await runMigrations({ log: (message) => console.log(`Margen migración: ${message}`) });
    analyticsStore = await createPostgresStore();
  } catch (error) {
    console.error(`Margen no pudo abrir PostgreSQL: ${error?.message ?? error}`);
    process.exitCode = 1;
    throw error;
  }
}

const server = createMargenServer({ analyticsStore });

server.listen(port, '0.0.0.0', () => {
  console.log(`Margen REST listening at http://0.0.0.0:${server.address().port}`);
});