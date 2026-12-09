import { createHash } from 'node:crypto';
import { existsSync, readFileSync, realpathSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = realpathSync(fileURLToPath(new URL('../../', import.meta.url)));
const release = new URL('../../release.txt', import.meta.url);
export const serviceIdentity = createHash('sha256')
  .update(process.platform === 'win32' ? root.toLowerCase() : root)
  .update('\0')
  .update(existsSync(release) ? readFileSync(release) : 'development')
  .digest('hex');
