import path from 'node:path';

// Même répertoire de modules standard que dans sc/engine.scd, y compris en rendu hors ligne.
export function standardPlugins(executable, platform = process.platform, env = process.env) {
  if (platform === 'linux') return env.SCMIXER_SC_PLUGINS || '/usr/lib/SuperCollider/plugins';
  return path.isAbsolute(executable) ? path.join(path.dirname(executable), 'plugins') : env.SC_PLUGIN_PATH;
}
