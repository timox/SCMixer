import { createHash } from 'node:crypto';
import { z } from 'zod';
import { ApiError } from '../contract/errors.js';
import { LayoutRevision, presentationElements } from './portable-layout.js';

// A published panel is a reusable visual asset, not a second renderer or a
// new parameter schema. The identifier addresses immutable visual content.
export const PresentationId = z.string().regex(/^presentation-[a-f0-9]{64}$/);
export const PresentationPublish = LayoutRevision.extend({
  name: z.string().trim().min(1).max(60),
  elementId: z
    .string()
    .regex(/^#[1-9]\d{0,2}$/)
    .optional(),
});
export const PresentationApply = LayoutRevision.extend({
  presentationId: PresentationId,
  page: z.int().min(0).max(24).optional(),
  cell: z.int().min(0).max(1023).optional(),
});

const belongs = (family, key) => key.startsWith(family + '.');
const byFamily = (family, entries = {}) =>
  Object.fromEntries(Object.entries(entries).filter(([key]) => belongs(family, key)));
const maps = ['labels', 'shapes', 'sizes'];

export function publishablePanel(layout, family) {
  const visual = layout.interface ?? {};
  // Placement (tab) belongs to the receiving circuit. Constants, values and
  // MIDI/OSC belong to its public interface, never to the graphic asset.
  const { tab: _tab, ...panel } = visual.dsp?.[family] ?? {};
  for (const element of Object.values(panel.elements ?? {})) {
    if (element.kind === 'pad' && [element.x, element.y].some((key) => !belongs(family, key)))
      throw new ApiError('VALIDATION', 400, 'Une présentation réutilisable ne peut pas désigner un autre traitement.');
  }
  return {
    interface: {
      ...(Object.keys(panel).length && { dsp: { [family]: panel } }),
      ...Object.fromEntries(
        maps.flatMap((key) => {
          const values = byFamily(family, visual[key]);
          return Object.keys(values).length ? [[key, values]] : [];
        }),
      ),
      ...((visual.large ?? []).some((key) => belongs(family, key)) && {
        large: visual.large.filter((key) => belongs(family, key)),
      }),
    },
  };
}

const identity = (content) => 'presentation-' + createHash('sha256').update(JSON.stringify(content)).digest('hex');

const error = (text) => {
  throw new ApiError('VALIDATION', 400, text);
};

// A library fragment addresses a local parameter, never another instance.
// Use the same recursive table for promotion and insertion.
function mapGroup(group, from, to, newId) {
  const change = (element) => {
    const next = structuredClone(element);
    if (!next.kind) return next;
    if (next.kind === 'group') {
      if (next.instanceId && next.instanceId !== from) error('Panneau d’une autre instance.');
      if (next.instanceId) next.instanceId = to;
      const table = next.table;
      const cells = {},
        elements = {};
      for (const [id, child] of Object.entries(table.elements ?? {})) {
        const name = newId(id);
        cells[name] = table.cells[id];
        elements[name] = change(child);
      }
      next.table = { ...table, cells, elements };
    } else if (next.kind === 'control' || next.kind === 'pad') {
      for (const key of next.kind === 'control' ? ['target'] : ['xTarget', 'yTarget']) {
        if (next[key].instanceId !== from)
          error('Une présentation réutilisable ne peut pas désigner une autre instance.');
        next[key].instanceId = to;
      }
    } else error('Un point de mesure ou une source ne fait pas partie du panneau local d’un traitement.');
    return next;
  };
  return change(group);
}

function explicitPanel(layout, instanceId, elementId) {
  const group = Object.values(layout.interface.pages ?? {})
    .flatMap((page) => [...presentationElements(page)])
    .find(([id]) => id === elementId)?.[1];
  if (group?.kind !== 'group' || group.instanceId !== instanceId)
    error('Choisissez le groupe graphique de cette instance.');
  let count = 1;
  const local = mapGroup(group, instanceId, '@self', () => '#' + ++count);
  // Root geometry belongs to the receiver, not to the library asset.
  delete local.span;
  return {
    interface: {
      presentationMode: 'explicit',
      pages: {
        0: {
          columns: 1,
          cells: { '#1': 0 },
          elements: { '#1': local },
        },
      },
    },
  };
}

export function componentPresentation(name, definition, family, layout, instanceId, elementId) {
  const fragment =
    layout.interface?.presentationMode === 'explicit'
      ? explicitPanel(layout, instanceId, elementId)
      : publishablePanel(layout, family);
  if (elementId !== undefined && layout.interface?.presentationMode !== 'explicit')
    error('Le panneau exige une présentation explicite.');
  const content = { name, definition, family, layout: fragment };
  return { id: identity(content), ...content };
}

export function assertPresentationIdentity(id, asset) {
  const { id: recorded, ...content } = asset;
  if (recorded !== id || identity(content) !== id)
    throw new ApiError('VALIDATION', 400, 'Identité de présentation incohérente : ' + id);
  return asset;
}

export function presentationReference({ id, name }) {
  return { id, name };
}

export function presentationsFor(definition, presentations) {
  return presentations
    .filter((p) => p.definition.id === definition.id && p.definition.revision === definition.revision)
    .map(presentationReference);
}

export function applyComponentPresentation(layout, asset, instanceId, page, cell) {
  const next = structuredClone(layout);
  if (asset.layout.interface.presentationMode === 'explicit') {
    if (next.interface?.presentationMode !== 'explicit' || page === undefined || cell === undefined)
      error('Choisissez une page et une case dans une présentation explicite.');
    const pages = (next.interface.pages ??= {});
    if (page > (next.interface.tabs ?? []).length) error('Onglet absent.');
    const used = new Set(Object.values(pages).flatMap((table) => [...presentationElements(table)].map(([id]) => id)));
    const newId = () => {
      for (let n = 1; n <= 999; n++)
        if (!used.has('#' + n)) {
          const key = '#' + n;
          used.add(key);
          return key;
        }
      error('Limite d’éléments graphiques atteinte.');
    };
    const id = newId();
    const group = mapGroup(asset.layout.interface.pages[0].elements['#1'], '@self', instanceId, newId);
    const table = (pages[page] ??= { columns: 4, elements: {}, cells: {} });
    (table.elements ??= {})[id] = group;
    (table.cells ??= {})[id] = cell;
    return next;
  }
  if (next.interface?.presentationMode === 'explicit' || page !== undefined || cell !== undefined)
    error('La présentation historique par famille n’est pas un fragment explicite.');

  const family = asset.family;
  const visual = (next.interface ??= {});
  const source = asset.layout.interface;
  const panels = (visual.dsp ??= {});
  const { tab } = panels[family] ?? {};
  panels[family] = { ...source.dsp?.[family], ...(tab !== undefined && { tab }) };
  if (!Object.keys(panels[family]).length) delete panels[family];
  if (!Object.keys(panels).length) delete visual.dsp;
  for (const key of maps) {
    const values = {
      ...Object.fromEntries(Object.entries(visual[key] ?? {}).filter(([id]) => !belongs(family, id))),
      ...source[key],
    };
    if (Object.keys(values).length) visual[key] = values;
    else delete visual[key];
  }
  const large = [...(visual.large ?? []).filter((id) => !belongs(family, id)), ...(source.large ?? [])];
  if (large.length) visual.large = large;
  else delete visual.large;
  return next;
}
