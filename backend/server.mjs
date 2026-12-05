import { createMargenServer } from './app.mjs';

const port = Number(process.env.PORT || 8787);
const server = createMargenServer();

server.listen(port, '127.0.0.1', () => {
  console.log(`Margen REST listening at http://127.0.0.1:${server.address().port}`);
});