import { createMargenServer } from './app.mjs';
import { createPostgresStore } from './store.mjs';

const port = Number(process.env.PORT || 8787);

let analyticsStore = null;
if (process.env.DATABASE_URL?.trim()) {
  try {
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