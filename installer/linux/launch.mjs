import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { fileURLToPath } from 'node:url';
import { main } from './engine/src/main.js';

const { engine, httpServer } = await main(['--sc-dir', '/usr/share/SuperCollider']);
const gui = spawn(fileURLToPath(new URL('./scmixer', import.meta.url)), process.argv.slice(2), {
  stdio: 'inherit',
  env: { ...process.env, SCMIXER_ENGINE_URL: 'http://127.0.0.1:' + httpServer.address().port },
});
const close = () => gui.kill('SIGTERM');
process.once('SIGINT', close);
process.once('SIGTERM', close);
let code = 1;
try {
  const [status] = await once(gui, 'exit');
  code = status ?? 1;
} finally {
  httpServer.close();
  httpServer.closeAllConnections();
  await engine.stop();
}
process.exit(code);
