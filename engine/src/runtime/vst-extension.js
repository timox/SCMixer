import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const bundled = fileURLToPath(new URL('../../vendor/VSTPlugin/', import.meta.url));

export function resolveVstExtension(
  directory = process.env.SCMIXER_VST_EXTENSION || bundled,
  platform = process.platform,
) {
  const root = path.resolve(directory);
  const files = [
    'classes/VSTPlugin.sc',
    'classes/VSTPluginController.sc',
    platform === 'linux' ? 'plugins/VSTPlugin.so' : 'plugins/VSTPlugin.scx',
    platform === 'linux' ? 'plugins/host' : 'plugins/host.exe',
  ];
  if (platform === 'linux') {
    try {
      fs.accessSync(path.join(root, 'plugins/host'), fs.constants.X_OK);
    } catch (error) {
      if (['EACCES', 'ENOENT', 'ENOTDIR'].includes(error.code)) return null;
      throw error;
    }
  }
  return files.every((file) => fs.statSync(path.join(root, file), { throwIfNoEntry: false })?.isFile()) ? root : null;
}
