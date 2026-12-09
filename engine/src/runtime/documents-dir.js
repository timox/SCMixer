import { execFileSync } from 'node:child_process';

/**
 * Dossier Documents défini par Windows, y compris lorsqu'il est redirigé vers OneDrive ou déplacé.
 */
export function documentsDir(
  exec = (file, args) => execFileSync(file, args, { encoding: 'utf8', windowsHide: true }),
  env = process.env,
) {
  const out = String(
    exec('reg.exe', [
      'query',
      'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders',
      '/v',
      'Personal',
    ]),
  )
    .match(/\bPersonal\s+REG_(?:EXPAND_)?SZ\s+(.+)\s*$/im)?.[1]
    ?.trim()
    .replace(/%([^%]+)%/g, (variable, name) => env[name] ?? variable);
  if (out === '') throw new Error('Dossier Documents introuvable : Windows ne renvoie aucun chemin.');
  if (!out) throw new Error('Dossier Documents introuvable dans le registre Windows.');
  return out;
}
