import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const bundled = fileURLToPath(new URL('../../vendor/VSTPlugin/', import.meta.url));

export function resolveVstExtension(directory = process.env.SCMIXER_VST_EXTENSION || bundled) {
  const root = path.resolve(directory);
  const files = ['classes/VSTPlugin.sc', 'classes/VSTPluginController.sc', 'plugins/VSTPlugin.scx', 'plugins/host.exe'];
  return files.every((file) => fs.statSync(path.join(root, file), { throwIfNoEntry: false })?.isFile()) ? root : null;
}
