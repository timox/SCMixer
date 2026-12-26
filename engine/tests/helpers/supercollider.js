import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { stringify } from 'yaml';

const linux = process.platform === 'linux';
export const sclang =
  process.env.SCLANG_PATH || (linux ? '/usr/bin/sclang' : 'C:/Program Files/SuperCollider-3.14.1/sclang.exe');
export const scsynth = process.env.SCSYNTH_PATH || path.join(path.dirname(sclang), linux ? 'scsynth' : 'scsynth.exe');

export function sclangArgs(conf, port, script) {
  const library =
    process.env.SCMIXER_SC_CLASSLIB ||
    (linux ? '/usr/share/SuperCollider/SCClassLibrary' : path.join(path.dirname(sclang), 'SCClassLibrary'));
  const plugins = fileURLToPath(new URL('../../sc/plugins', import.meta.url));
  // SuperCollider 3.13 (Debian) ne connaît pas --include-path en mode autonome.
  const includePaths = linux ? [library, plugins] : [plugins];
  fs.writeFileSync(conf, stringify({ includePaths, excludePaths: [], postInlineWarnings: false }));
  return ['-a', ...(linux ? [] : ['--include-path', library]), '-u', port, '-l', conf, script];
}
