import { fourStereoSession, pairStripsSession } from '../../session/dj-four.js';
import { route } from '../async-route.js';
import { PresetCreate } from '../../contract/schemas.js';
import { assertModelsAvailable } from '../../contract/models.js';
import { parse, applyPreset } from '../../session/session-model.js';
import { applyPresetCode } from '../../sc/commands.js';
import { statePayload } from './engine.js';

/**
 * Presets : instantanés complets de la session (sources, réglages, Master, Cue).
 * L'application remplace toute la session en une seule mutation ; le contenu est validé
 * (canaux à la lecture du fichier, modèles disponibles ici) avant tout code sclang.
 */
export function registerPresetRoutes(api, engine, presets) {
  // Pilotage par les événements : chaque création ou suppression s'annonce par presets.changed.
  let revision = 0;
  const changed = (id, removed) =>
    engine.emit('presets.changed', removed ? { id, revision: ++revision, removed } : { id, revision: ++revision });
  api.get(
    '/presets',
    route((req, res) => res.json(presets.list())),
  );

  api.post(
    '/presets',
    route(async (req, res) => {
      const { name, template, sourceId } = parse(PresetCreate, req.body, 'Preset');
      const current = template === 'fourStereo' ? fourStereoSession(engine.session()) : await engine.presetSession();
      const session = template === 'pairStrips' ? pairStripsSession(current, sourceId) : current;
      const { id, createdAt } = presets.create(name, session, !!template);
      changed(id);
      res.status(201).json({ id, name, createdAt, ...(template && { withOutputs: true }) });
    }),
  );

  api.delete(
    '/presets/:id',
    route((req, res) => {
      presets.remove(req.params.id);
      changed(req.params.id, true);
      res.status(204).end();
    }),
  );

  api.post(
    '/presets/:id/apply',
    route(async (req, res) => {
      const { content } = presets.get(req.params.id);
      const session = await engine.mutate((current, { meterIdFor }) => {
        const next = applyPreset(current, content);
        assertModelsAvailable(next, engine.state().models);
        return { session: next, replaceAllSources: true, code: applyPresetCode(current, next, meterIdFor) };
      });
      res.json(statePayload(engine, session));
    }),
  );
}
