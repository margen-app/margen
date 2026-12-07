import { createMargenServer } from './app.mjs';

const port = Number(process.env.PORT || 8787);
const server = createMargenServer();

server.listen(port, '0.0.0.0', () => {
  console.log(`Margen REST listening at http://0.0.0.0:${server.address().port}`);
});