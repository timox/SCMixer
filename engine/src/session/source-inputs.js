import { isDeepStrictEqual } from 'node:util';
import { ApiError, codes } from '../contract/errors.js';
import { MAX_CHANNELS } from '../contract/schemas.js';

function reject(message, code = 'VALIDATION') {
  throw new ApiError(code, codes[code], message);
}

/** Découpe les anciennes plages sans perdre le canal mono de fin. */
export function contiguousInputs(first, width) {
  return Array.from({ length: Math.ceil(width / 2) }, (_, i) => ({
    first: first + 2 * i,
    width: Math.min(2, width - i * 2),
  }));
}

export function assignInputs(source, requested) {
  let seq = source.nextInputSeq ?? 1;
  const previous = new Set((source.inputs ?? []).map((input) => input.id));
  const inputs = requested.map(({ id, first, width, name, feed }) => {
    if (id !== undefined && !previous.delete(id)) reject('Identifiant de paire inconnu ou répété : ' + id);
    return {
      id: id ?? source.id + '.in' + seq++,
      first,
      width,
      ...(name && { name }),
      ...(feed && { feed: { ...feed } }),
    };
  });
  return {
    ...source,
    inputs,
    nextInputSeq: seq,
    firstChannel: inputs[0].first,
    width: inputs.reduce((n, input) => n + input.width, 0),
  };
}

export function migrateSourceInputs(source) {
  if (
    source?.file !== undefined ||
    source?.inputs !== undefined ||
    !Number.isInteger(source?.firstChannel) ||
    !Number.isInteger(source.width) ||
    source.width < 1 ||
    source.width > MAX_CHANNELS
  )
    return source;
  return assignInputs(source, contiguousInputs(source.firstChannel, source.width));
}

export function inputGroups(source) {
  // Source fichier : aucune entrée TimoxVasio.
  if (source.file) return [];
  return (source.inputs ?? contiguousInputs(source.firstChannel, source.width)).map(({ first, width }) =>
    Array.from({ length: width }, (_, i) => first + i),
  );
}

export function inputChannels(source) {
  return inputGroups(source).flat();
}

export function sameInputRouting(a, b) {
  return (
    isDeepStrictEqual(inputGroups(a), inputGroups(b)) &&
    a.file?.path === b.file?.path &&
    (!a.file || a.width === b.width)
  );
}

export function checkSourceInputs(sources, capacity = MAX_CHANNELS) {
  const identities = new Set();
  let total = 0;
  for (const raw of sources) {
    const source = migrateSourceInputs(raw);
    const channels = inputChannels(source);
    if (channels.some((c) => c > (capacity ?? MAX_CHANNELS) || c > MAX_CHANNELS))
      reject('Canal hors des entrées disponibles pour ' + source.id, 'CHANNEL_LIMIT');
    if (new Set(channels).size !== channels.length)
      reject('Un canal apparaît plusieurs fois dans la source ' + source.id, 'CHANNEL_OVERLAP');
    if (!source.file && (source.width !== channels.length || source.firstChannel !== channels[0]))
      reject('Largeur ou premier canal incohérent pour ' + source.id);
    for (const input of source.inputs) {
      const prefix = source.id + '.in';
      const tail = input.id.slice(prefix.length);
      if (
        !input.id.startsWith(prefix) ||
        !/^[1-9]\d*$/.test(tail) ||
        Number(tail) >= source.nextInputSeq ||
        identities.has(input.id)
      )
        reject('Identifiant de paire ou compteur incohérent : ' + input.id);
      identities.add(input.id);
    }
    total += source.inputs.length;
  }
  if (total > 64) reject('TimoxVasio accepte 64 paires au plus pour SCMixer.', 'CHANNEL_LIMIT');
}

/** Nom d'un fichier sans dossier ni extension, en séparateurs Windows ou POSIX. */
export const fileTitle = (path) =>
  path
    .split(/[\\/]/)
    .pop()
    .replace(/\.[^.]+$/, '');

const interval = (input) =>
  input.width === 1 ? String(input.first) : input.first + '–' + (input.first + input.width - 1);

export function describeSources(sources, device = {}) {
  const names = new Set(sources.map((s) => s.name).filter(Boolean));
  let nextNumber = 1;
  const allInputs = [];
  const result = sources.map((raw) => {
    const { nextInputSeq, ...s } = migrateSourceInputs(raw);
    let defaultName = s.file
      ? fileTitle(s.file.path)
      : (s.inputs[0]?.feed?.application.replace(/\.exe$/i, '') ?? device?.applicationByChannel?.[s.firstChannel]);
    if (!defaultName) {
      while (names.has('Source ' + nextNumber)) nextNumber++;
      defaultName = 'Source ' + nextNumber;
    }
    const displayName = s.name || defaultName;
    names.add(displayName);
    const inputs = s.inputs.map((input) => {
      const defaultName =
        s.inputs.length === 1 ? displayName : (input.width === 1 ? 'Entrée ' : 'Entrées ') + interval(input);
      const entry = { ...input, defaultName, displayName: input.name || defaultName, sameNameAs: [], sharedWith: [] };
      allInputs.push({
        sourceId: s.id,
        sourceName: displayName,
        entry,
        nameKey: entry.displayName.toLocaleLowerCase('fr'),
      });
      return entry;
    });
    return { ...s, displayName, defaultName, inputs, warnings: [] };
  });
  for (const source of result) {
    for (const input of source.inputs) {
      const nameKey = input.displayName.toLocaleLowerCase('fr');
      for (const other of allInputs) {
        if (input.id === other.entry.id) continue;
        if (nameKey === other.nameKey) input.sameNameAs.push(other.entry.id);
        if (
          source.id !== other.sourceId &&
          input.first < other.entry.first + other.entry.width &&
          other.entry.first < input.first + input.width
        ) {
          input.sharedWith.push(other.entry.id);
          if (!source.warnings.some((w) => w.inputId === input.id && w.with === other.sourceId)) {
            source.warnings.push({
              code: 'INPUT_SHARED',
              input: interval(input),
              inputId: input.id,
              with: other.sourceId,
              text: 'Entrées ' + interval(input) + ' partagées avec ' + other.sourceName + '.',
            });
          }
        }
      }
    }
  }
  return result;
}
