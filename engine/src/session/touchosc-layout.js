import { inflateSync } from 'node:zlib';
import { SaxesParser } from 'saxes';
import { ApiError, codes } from '../contract/errors.js';

const fail = (message) => {
  throw new ApiError('VALIDATION', codes.VALIDATION, message);
};
const children = (element, tag) => element?.children.filter((child) => child.tag === tag) ?? [];
const first = (element, tag) => children(element, tag)[0];
const valueMap = (element, item, value) =>
  new Map(children(element, item).map((child) => [first(child, 'key')?.text, first(child, value)]));

function parseXml(xml) {
  const tree = { children: [] };
  const stack = [tree];
  const parser = new SaxesParser();
  parser.on('doctype', () => fail('Les déclarations DOCTYPE ne sont pas prises en charge dans une maquette TouchOSC.'));
  parser.on('error', () => fail('Le document XML TouchOSC est invalide.'));
  parser.on('opentag', ({ name, attributes }) => {
    if (stack.length > 64) fail('La maquette TouchOSC contient trop de niveaux imbriqués.');
    const node = { tag: name, attributes, children: [], text: '' };
    stack.at(-1).children.push(node);
    stack.push(node);
  });
  const append = (text) => (stack.at(-1).text += text);
  parser.on('text', append);
  parser.on('cdata', append);
  parser.on('closetag', () => stack.pop());
  parser.write(xml).close();
  return first(tree, 'lexml');
}

function readColor(value) {
  const channels = ['r', 'g', 'b'].map((key) => Number(first(value, key)?.text));
  if (channels.every((channel) => Number.isFinite(channel) && channel >= 0 && channel <= 1))
    return (
      '#' +
      channels
        .map((channel) =>
          Math.round(channel * 255)
            .toString(16)
            .padStart(2, '0'),
        )
        .join('')
    );
}

function rect(properties, name, [parentX, parentY]) {
  const frame = properties.get('frame');
  const raw = ['x', 'y', 'w', 'h'].map((key) => first(frame, key)?.text.trim());
  if (raw.some((value) => !value || !Number.isFinite(Number(value)))) fail('Cadre TouchOSC invalide : ' + name + '.');
  const [x, y, width, height] = raw.map(Number);
  return [x + parentX, y + parentY, width, height];
}

export function importTouchOscLayout(encoded) {
  let xml;
  try {
    xml = new TextDecoder('utf-8', { fatal: true }).decode(
      inflateSync(Buffer.from(encoded, 'base64'), { maxOutputLength: 2 * 1024 * 1024 }),
    );
  } catch {
    fail('Le fichier doit être une maquette TouchOSC .tosc valide (XML décompressé de 2 Mio maximum).');
  }
  const doc = parseXml(xml);
  const roots = children(doc, 'node');
  const root = roots[0];
  if (!['3', '4', '5'].includes(doc?.attributes.version) || roots.length !== 1 || root.attributes.type !== 'GROUP')
    fail('Version ou racine TouchOSC non prise en charge. Un document .tosc à une page est requis.');
  const properties = valueMap(first(root, 'properties'), 'property', 'value');
  const [, , width, height] = rect(properties, 'page', [0, 0]);
  const items = Object.create(null);
  const decorations = [];
  let messages = false;
  function walk(node, origin) {
    const props = valueMap(first(node, 'properties'), 'property', 'value');
    const name = props.get('name')?.text.trim() || node.attributes.ID || 'commande sans nom';
    if (props.get('visible')?.text.trim() === '0') return;
    if (props.get('script')?.text.trim()) fail('Script Lua TouchOSC non pris en charge : ' + name + '.');
    messages ||= !!first(node, 'messages');
    const type = node.attributes.type;
    const frame = rect(props, name, origin);
    const color = readColor(props.get('color'));
    const appearance = color ? { color } : {};
    if (type === 'GROUP' || (type === 'BOX' && !/^s\d+\./.test(name))) {
      if (props.get('background')?.text.trim() === '1' && color) decorations.push({ frame, color });
      if (type === 'GROUP') for (const child of children(first(node, 'children'), 'node')) walk(child, frame);
      return;
    }
    if (type === 'LABEL' || type === 'TEXT') {
      const label = valueMap(first(node, 'values'), 'value', 'default').get('text')?.text.trim();
      if (label) {
        const font = Number(props.get('textSize')?.text || 14);
        const ink = readColor(props.get('textColor'));
        decorations.push({ frame, text: label, font, ...(ink && { color: ink }) });
      }
      return;
    }
    if (!/^s\d+\.[A-Za-z0-9.]+$/.test(name))
      fail('Nommez la commande TouchOSC « ' + name + ' » avec son identifiant SCMixer, par exemple s0.level.');
    if (Object.hasOwn(items, name)) fail('Commande TouchOSC dupliquée : ' + name + '.');
    let shape, inverted;
    if (type === 'FADER') {
      const orientation = props.get('orientation')?.text.trim() ?? '0';
      if (!/^[0-3]$/.test(orientation)) fail('Orientation de fader TouchOSC invalide : ' + name + '.');
      shape = orientation === '1' || orientation === '3' ? 'horizontal' : 'vertical';
      inverted = orientation === '2' || orientation === '3';
    } else if (type === 'RADIAL') shape = 'dial';
    else if (type === 'BUTTON' && !/\.(probe|meters)$/.test(name)) shape = '';
    else if (type === 'BOX' && /\.(probe|meters)$/.test(name)) shape = '';
    else fail('Type TouchOSC non pris en charge pour ' + name + ' : ' + type + '.');
    items[name] = { frame, shape, ...(inverted && { inverted }), ...appearance };
  }
  if (properties.get('script')?.text.trim()) fail('Le document contient un script Lua TouchOSC.');
  messages ||= !!first(root, 'messages');
  const color = properties.get('background')?.text.trim() === '1' && readColor(properties.get('color'));
  for (const node of children(first(root, 'children'), 'node')) walk(node, [0, 0]);
  if (!Object.keys(items).length) fail('Aucune commande SCMixer trouvée dans la maquette TouchOSC.');
  return {
    touchosc: { width, height, items, decorations, ...(color && { color }) },
    warnings: messages ? ['Les messages OSC et MIDI du fichier sont remplacés par les liaisons locales SCMixer.'] : [],
  };
}
