import { createHash } from 'node:crypto';
import { z } from 'zod';
import { ApiError } from '../contract/errors.js';
import { LayoutRevision } from './portable-layout.js';

// A published panel is a reusable visual asset, not a second renderer or a
// new parameter schema. The identifier addresses immutable visual content.
export const PresentationId = z.string().regex(/^presentation-[a-f0-9]{64}$/);
export const PresentationPublish = LayoutRevision.extend({ name: z.string().trim().min(1).max(60) });
export const PresentationApply = LayoutRevision.extend({ presentationId: PresentationId });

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

export function componentPresentation(name, definition, family, layout) {
  const content = { name, definition, family, layout: publishablePanel(layout, family) };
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

export function applyComponentPresentation(layout, asset) {
  const next = structuredClone(layout);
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
