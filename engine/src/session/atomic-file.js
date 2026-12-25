import fs from 'node:fs';
import path from 'node:path';

export function writeJsonAtomic(file, value, options) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.tmp`;
  fs.writeFileSync(tmp, `${JSON.stringify(value, null, 2)}\n`, options);
  fs.renameSync(tmp, file);
}
