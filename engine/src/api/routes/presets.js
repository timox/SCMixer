import { importTouchOscLayout } from '../../session/touchosc-layout.js';
import { createHash } from 'node:crypto';
import { ApiError, codes } from '../../contract/errors.js';
import {
  LayoutSave,
  LayoutExport,
  TouchOscImport,
  ExecutableBuild,
  validatePortableLayout,
} from '../../session/portable-layout.js';
import { portableModel, portableReview } from '../../session/portable.js';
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
  const revisionOf = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  function layoutFor(id, revision) {
    const saved = presets.mixerLayout(id);
    return saved?.revision === revision ? saved : { revision, layoutRevision: '', layout: { console: true }, icon: '' };
  }
  function checkLayoutRevision(body, saved) {
    if (body.revision !== saved.revision || body.layoutRevision !== saved.layoutRevision)
      throw new ApiError(
        'MODEL_LAYOUT_CHANGED',
        codes.MODEL_LAYOUT_CHANGED,
        'Le modèle ou sa maquette a changé. Rouvrez la maquette depuis la liste des modèles.',
      );
  }
  api.get(
    '/presets',
    route((req, res) => res.json(presets.list())),
  );

  api.post(
    '/presets',
    route(async (req, res) => {
      const { name, template, sourceId, probes } = parse(PresetCreate, req.body, 'Preset');
      const current = template === 'fourStereo' ? fourStereoSession(engine.session()) : await engine.presetSession();
      const session = template === 'pairStrips' ? pairStripsSession(current, sourceId) : current;
      const generatedSources =
        template === 'fourStereo'
          ? session.sources
          : template === 'pairStrips'
            ? session.sources.filter(({ id }) => !current.sources.some((source) => source.id === id))
            : [];
      const {
        id,
        createdAt,
        probes: saved,
        reused,
      } = presets.create(
        name,
        session,
        !!template,
        probes,
        generatedSources.map(({ id }) => id),
      );
      const valid = new Set(saved?.map((p) => p.point));
      const omittedProbes = probes?.map((p) => p.point).filter((point) => !valid.has(point));
      if (!reused) changed(id);
      res.status(reused ? 200 : 201).json({
        id,
        name,
        createdAt,
        ...(reused && { reused }),
        ...(omittedProbes?.length && { omittedProbes }),
        ...(template && { withOutputs: true }),
      });
    }),
  );

  api.get(
    '/presets/:id/portable',
    route((req, res) => {
      const preset = presets.get(req.params.id);
      const revision = revisionOf(preset);
      res.json({ ...portableModel(preset), revision });
    }),
  );

  api.get(
    '/presets/:id/mixer-preview',
    route((req, res) => {
      const preset = presets.get(req.params.id);
      const revision = revisionOf(preset);
      res.json({ ...portableReview(preset.content), revision });
    }),
  );

  function modelMetadata(id, saved) {
    const { executable, ...maquette } = saved;
    return {
      id,
      revision: saved.revision,
      maquette,
      executable: executable
        ? {
            ...executable,
            current:
              executable.model.revision === saved.revision && executable.model.layoutRevision === saved.layoutRevision,
          }
        : null,
    };
  }
  let modelSequence = 0;
  const publishModel = (id, saved) =>
    engine.emit('models.changed', {
      ...(saved ? modelMetadata(id, saved) : { id, removed: true }),
      revision: ++modelSequence,
    });

  api.get(
    '/models',
    route((req, res) => res.json(presets.list().filter((preset) => preset.withOutputs))),
  );

  function modelFor(id) {
    const preset = presets.get(id);
    if (!preset.content.outputDestinations)
      throw new ApiError('NOT_FOUND', codes.NOT_FOUND, 'Ce preset est une session. Enregistrez-le comme modèle.');
    const revision = revisionOf(preset);
    const saved = layoutFor(preset.id, revision);
    return {
      preset,
      saved,
      model: {
        ...modelMetadata(preset.id, saved),
        name: preset.name,
        graph: preset.content,
        ...portableReview(preset.content),
      },
    };
  }
  function compiled(model) {
    if (!model.profile) throw new ApiError('VALIDATION', codes.VALIDATION, model.problems.join('\n'));
    return model.profile;
  }
  api.get(
    '/models/:id',
    route((req, res) => res.json({ ...modelFor(req.params.id).model, eventRevision: modelSequence })),
  );

  api.put(
    '/models/:id/layout',
    route((req, res) => {
      const draft = parse(LayoutSave, req.body, 'Maquette');
      const { preset, saved, model } = modelFor(req.params.id);
      checkLayoutRevision(draft, saved);
      validatePortableLayout(compiled(model), draft);
      const maquette = { ...draft, layoutRevision: revisionOf([draft.layout, draft.icon]) };
      const updated = { ...maquette, ...(saved.executable && { executable: saved.executable }) };
      presets.saveMixerLayout(preset.id, updated);
      publishModel(preset.id, updated);
      res.json(maquette);
    }),
  );

  api.post(
    '/models/:id/layout/touchosc',
    route((req, res) => {
      const request = parse(TouchOscImport, req.body, 'Import TouchOSC');
      const { saved, model } = modelFor(req.params.id);
      checkLayoutRevision(request, saved);
      const profile = compiled(model);
      const { touchosc, warnings } = importTouchOscLayout(request.file);
      const draft = parse(
        LayoutSave,
        { revision: request.revision, layoutRevision: request.layoutRevision, layout: { touchosc }, icon: '' },
        'Maquette TouchOSC',
      );
      validatePortableLayout(profile, draft);
      res.json({ touchosc, warnings });
    }),
  );

  function validatedExport(id, request, current = modelFor(id)) {
    const { preset, saved, model } = current;
    checkLayoutRevision(request, saved);
    if (!saved.layoutRevision)
      throw new ApiError('VALIDATION', codes.VALIDATION, 'Enregistrez la maquette avant de demander son export.');
    const draft = parse(LayoutSave, model.maquette, 'Maquette enregistrée');
    const { constants: _constants, ...profile } = compiled(model);
    validatePortableLayout(profile, draft);
    return {
      format: 'scmixer.mixer.v2',
      modelName: preset.name,
      model: { id, revision: draft.revision, layoutRevision: draft.layoutRevision },
      ...profile,
      layout: draft.layout,
      ...(draft.icon && { icon: draft.icon }),
      ...(request.scmixerVersion && { scmixerVersion: request.scmixerVersion }),
    };
  }

  api.post(
    '/models/:id/export',
    route((req, res) => {
      const request = parse(LayoutExport, req.body, 'Export portable');
      res.json(validatedExport(req.params.id, request));
    }),
  );

  api.put(
    '/models/:id/executable',
    route((req, res) => {
      const executable = parse(ExecutableBuild, req.body, 'Exécutable du modèle');
      const id = req.params.id;
      if (executable.model.id !== id)
        throw new ApiError('VALIDATION', codes.VALIDATION, 'Cet exécutable appartient à un autre modèle.');
      const current = modelFor(id);
      validatedExport(id, executable.model, current);
      const { saved } = current;
      const updated = { ...saved, executable };
      presets.saveMixerLayout(id, updated);
      publishModel(id, updated);
      res.json({ ...executable, current: true });
    }),
  );

  api.delete(
    '/presets/:id',
    route((req, res) => {
      presets.remove(req.params.id);
      changed(req.params.id, true);
      publishModel(req.params.id);
      res.status(204).end();
    }),
  );

  api.post(
    '/presets/:id/apply',
    route(async (req, res) => {
      const { content, probes } = presets.get(req.params.id);
      const session = await engine.mutate((current, { meterIdFor }) => {
        const next = applyPreset(current, content);
        assertModelsAvailable(next, engine.state().models);
        return { session: next, replaceAllSources: true, code: applyPresetCode(current, next, meterIdFor) };
      });
      if (probes) engine.emit('modelProbes', { probes });
      res.json({ ...statePayload(engine, session), ...(probes && { probes }) });
    }),
  );
}
