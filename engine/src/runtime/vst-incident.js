import { createHash } from 'node:crypto';
import path from 'node:path';

function probeCause(error, raw) {
  const command = /^Échec de la sonde VST3 : Command failed:[^\r\n]*(?:\r?\n|$)/;
  const output = command.test(raw) ? raw.replace(command, '').trim() : raw.trim();
  const detail = output.split(/\r?\n/)[0].replace(/^Probe failed:\s*/i, '');
  const native = error?.cause;
  if (
    native?.cause?.name === 'TimeoutError' ||
    (native?.killed && native.signal === 'SIGKILL') ||
    native?.code === 'ETIMEDOUT'
  ) {
    return { key: 'timeout', label: 'Délai de la sonde dépassé', code: null, detail };
  }
  if (command.test(raw) && !output) {
    return { key: 'probe-no-output', label: 'Sonde sans message', code: null, detail: '' };
  }
  if (/\[1114\]\s*$/.test(detail)) {
    return {
      key: 'dll-init-failed',
      label: 'Échec de l’initialisation de la bibliothèque',
      code: 'Windows 1114',
      detail,
    };
  }
  return { key: 'other', label: 'Autre échec', code: null, detail };
}

export function vstIncident(file, error, roots, at, savedCause) {
  let raw = error.message;
  const stdout = error.cause?.stdout?.trimEnd();
  if (stdout && !raw.includes(stdout)) raw += '\n' + stdout;
  const root = roots.find((candidate) => {
    const relative = path.relative(candidate, file);
    return relative !== '..' && !relative.startsWith('..' + path.sep) && !path.isAbsolute(relative);
  });
  const identity = process.platform === 'win32' ? file.toLowerCase() : file;
  return {
    id: 'inc-' + createHash('sha256').update(identity).digest('hex'),
    path: file,
    message: error.message,
    file,
    name: path.basename(file).replace(/\.vst3$/i, ''),
    folder: root && path.relative(root, file) ? path.relative(root, path.dirname(file)) : '',
    stage: 'analysis',
    cause: savedCause ?? probeCause(error, raw),
    raw,
    at,
  };
}
