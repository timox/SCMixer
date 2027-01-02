import { isAbsolute } from 'node:path';
import { z } from 'zod';
import { createHash } from 'node:crypto';
import { ApiError, codes, parse } from '../../contract/errors.js';
import {
  LayoutSave,
  LayoutExport,
  LayoutBuild,
  ExecutableBuild,
  validatePortableLayout,
  currentLayout,
  laneLayout,
  migrateLayout,
} from '../../session/portable-layout.js';
import { portableModel, portableReview } from '../../session/portable.js';
import { graphCatalog } from '../../session/portable-graph.js';
import { portableEqContract } from '../../session/portable-eq.js';
import { checkedVst3Name, dispatchPortableBuild, suggestedVst3Name } from '../../session/portable-build.js';
import { GithubSettingsUpdate } from '../../session/github-settings.js';
import { graphWithValues } from '../../session/portable-values.js';
import { assertLocal } from '../local-request.js';
import { fourStereoSession, pairStripsSession } from '../../session/dj-four.js';
import { route } from '../async-route.js';
import { PresetCreate } from '../../contract/schemas.js';
import { circuitRevision } from '../../session/circuit-supervisor.js';
import {
  CircuitRevision,
  ComponentInsert,
  ComponentEdit,
  RoutingEdit,
  PublicInterfaceEdit,
  editRouting,
  insertComponent,
  editComponent,
  ejectComponent,
} from '../../session/circuit-commands.js';
import { hostParameterManifest, parameterSlotManifest } from '../../session/circuit-interface.js';
import { newCircuit } from '../../session/circuit-model.js';
import {
  PresentationApply,
  PresentationPublish,
  componentPresentation,
  applyComponentPresentation,
  presentationReference,
} from '../../session/component-presentations.js';
import { circuitObject as logicalCircuitObject } from '../../session/circuit-object.js';
import { storedSession } from '../../session/session-lanes.js';
import { assertModelsAvailable } from '../../contract/models.js';
import { applyPreset } from '../../session/session-model.js';
import { applyPresetCode } from '../../sc/commands.js';
import { statePayload } from './engine.js';

/**
 * Presets : instantanés complets de la session (sources, réglages, Master, Cue).
 * L'application remplace toute la session en une seule mutation ; le contenu est validé
 * (canaux à la lecture du fichier, modèles disponibles ici) avant tout code sclang.
 */
export function registerPresetRoutes(api, engine, presets, github, circuits, variants) {
  // Pilotage par les événements : chaque création ou suppression s'annonce par presets.changed.
  let revision = 0;
  const changed = (id, removed) =>
    engine.emit('presets.changed', removed ? { id, revision: ++revision, removed } : { id, revision: ++revision });
  const revisionOf = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  // Nouveau contrat de maquette : les anciennes références positionnelles ne sont pas reprises.
  const modelRevision = circuitRevision;
  function layoutFor(id, revision) {
    const saved = presets.mixerLayout(id);
    return saved?.revision === revision
      ? { ...saved, layout: currentLayout(saved.layout) }
      : { revision, layoutRevision: '', layout: {}, icon: '' };
  }
  function checkLayoutRevision(body, saved) {
    if (body.revision !== saved.revision || body.layoutRevision !== saved.layoutRevision)
      throw new ApiError(
        'MODEL_LAYOUT_CHANGED',
        codes.MODEL_LAYOUT_CHANGED,
        'Le modèle ou sa maquette a changé. Rouvrez la maquette depuis la liste des modèles.',
      );
  }
  async function checkCircuitCapabilities(circuit) {
    if (circuit.deliveryTarget !== 'standalone') return;
    const { channels = [] } = await engine.physicalOutputs();
    if (!channels.length)
      throw new ApiError('VALIDATION', 400, 'Aucune capacité de sortie physique annoncée pour le périphérique choisi.');
    const available = new Set(channels);
    for (const port of circuit.lanes.filter((lane) => lane.kind === 'exit'))
      for (let channel = port.firstChannel; channel < port.firstChannel + port.width; channel++)
        if (!available.has(channel))
          throw new ApiError('VALIDATION', 400, 'Canal de sortie physique indisponible : ' + channel + '.');
  }

  async function createEmptyCircuit(data) {
    const deliveryTarget = data.template === 'vst3Circuit' ? 'vst3' : 'standalone';
    const source =
      deliveryTarget === 'standalone'
        ? storedSession(engine.session()).sources.find((s) => s.id === data.sourceId)
        : undefined;
    if (deliveryTarget === 'standalone' && !source)
      throw new ApiError('NOT_FOUND', 404, 'Source inconnue : ' + data.sourceId);
    const circuit = newCircuit(deliveryTarget, source, data.outputPorts, { withTransit: data.draft === true });
    const preset = await circuits.create(data.name, circuit, data.draft, checkCircuitCapabilities);
    if (!data.draft) changed(preset.id);
    return preset;
  }

  api.get(
    '/presets',
    route((req, res) => res.json(presets.list())),
  );

  api.post(
    '/presets',
    route(async (req, res) => {
      const data = parse(PresetCreate, req.body, 'Preset');
      const { name, template, sourceId, probes } = data;
      if (template === 'circuitCopy') {
        const { id, createdAt, content } = presets.copyCircuit(name, data.presetId, data.draft);
        if (!data.draft) changed(id);
        return res.status(201).json({ id, name, createdAt, deliveryTarget: content.deliveryTarget, circuit: true });
      }
      if (template === 'vst3Circuit' || template === 'standaloneCircuit') {
        const { id, createdAt, content } = await createEmptyCircuit(data);
        return res.status(201).json({ id, name, createdAt, deliveryTarget: content.deliveryTarget, circuit: true });
      }
      if (template === 'vst3' || template === 'standaloneEffects') {
        const deliveryTarget = template === 'vst3' ? 'vst3' : 'standalone';
        const { id, createdAt } = presets.createEffects(name, data.width, data.effects, deliveryTarget, (id) =>
          variants.composition(id),
        );
        changed(id);
        return res.status(201).json({ id, name, createdAt, deliveryTarget });
      }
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
        ...(template && { withOutputs: true, deliveryTarget: 'standalone' }),
      });
    }),
  );

  const client = z.string().uuid();
  const file = z
    .string()
    .max(4096)
    .refine((v) => v === '' || (isAbsolute(v) && !/\p{Cc}/u.test(v)));
  const audition = z.discriminatedUnion('action', [
    z.strictObject({
      client,
      action: z.literal('start'),
      host: file,
      key: file,
      channels: z.number().int().min(0).max(2),
    }),
    z.strictObject({ client, action: z.literal('key'), connected: z.boolean() }),
    z.strictObject({ client, action: z.literal('stop') }),
  ]);
  api.post(
    '/models/:id/audition',
    route(async (req, res) => {
      assertLocal(req, 'Écoute réservée à cette machine.');
      const command = parse(audition, req.body, 'Écoute');
      if (command.action === 'start' && Boolean(command.host) !== (command.channels === 0))
        throw new ApiError('VALIDATION', 400, 'Choisissez un fichier ou une entrée audio.');
      const id = req.params.id;
      await engine.audition(id, command, () => circuits.read(id).content);
      res.status(204).end();
    }),
  );

  api.post(
    '/presets/:id/session',
    route((req, res) => {
      const { action } = parse(
        z.strictObject({ action: z.enum(['open', 'save', 'saveClose', 'discard']) }),
        req.body,
        'Session de circuit',
      );
      if (action === 'open') {
        const { id, name, createdAt, content } = presets.openCircuit(req.params.id);
        return res.status(201).json({ id, name, createdAt, deliveryTarget: content.deliveryTarget, circuit: true });
      }
      const { saved, modified } = presets.resolveCircuit(req.params.id, action);
      if (action !== 'save') engine.releaseAudition?.({ id: req.params.id });
      if (modified) {
        changed(saved.id);
        publishCircuit(saved);
      }
      res.json({ id: req.params.id, savedId: saved?.id });
    }),
  );

  api.get(
    '/presets/:id/portable',
    route((req, res) => {
      const preset = presets.get(req.params.id);
      assertStandalone(preset);
      const revision = modelRevision(preset);
      res.json({ ...portableModel(preset), revision });
    }),
  );

  api.get(
    '/presets/:id/mixer-preview',
    route((req, res) => {
      const preset = presets.get(req.params.id);
      const revision = modelRevision(preset);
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
  const publishModel = (id, saved, circuit) => {
    const revision = ++modelSequence;
    if (circuit) circuit.eventRevision = revision;
    engine.emit('models.changed', {
      ...(saved ? modelMetadata(id, saved) : { id, removed: true }),
      revision,
      ...(circuit && { circuit }),
    });
  };

  api.get(
    '/models',
    route((req, res) => res.json(presets.list().filter((preset) => preset.deliveryTarget))),
  );

  // Le workflow Windows et l'application de session ne doivent jamais interpréter des bus hôte comme des ports physiques.
  function assertStandalone(preset) {
    if (preset.content.deliveryTarget === 'vst3')
      throw new ApiError('VALIDATION', codes.VALIDATION, 'Modèle VST3 : cette action est réservée aux standalones.');
  }

  function checkPresentation(circuit, layout) {
    if (circuit && Object.keys(layout.interface?.values ?? {}).length)
      throw new ApiError(
        'VALIDATION',
        codes.VALIDATION,
        'Les valeurs du circuit se règlent dans l’éditeur de chaîne, pas dans le Studio graphique.',
      );
  }

  function modelFor(id, standaloneOnly = false) {
    const preset = presets.get(id);
    if (standaloneOnly) assertStandalone(preset);
    if (!preset.content.outputDestinations && !preset.content.deliveryTarget)
      throw new ApiError('NOT_FOUND', codes.NOT_FOUND, 'Ce preset est une session. Enregistrez-le comme modèle.');
    const revision = modelRevision(preset);
    const circuit = preset.content.lanes.some((lane) => lane.kind === 'entry');
    const review = circuit ? circuits.review(preset) : portableReview(preset.content);
    const bricks = review.portable && graphCatalog(review.portable);
    const parameterSlots =
      circuit && review.portable ? parameterSlotManifest(preset.content, review.portable) : undefined;
    const stored = layoutFor(preset.id, revision);
    checkPresentation(circuit, stored.layout);
    // Une maquette enregistrée avec l'ancien catalogue est lue avec les clés du catalogue actuel.
    // Un modèle sans maquette enregistrée s'ouvre avec un onglet par couloir.
    const omittedMeasures = [];
    const proposal = bricks && laneLayout(review.portable, bricks, preset.probes, omittedMeasures);
    const layout = bricks && (stored.layoutRevision ? migrateLayout(stored.layout, bricks, review.portable) : proposal);
    const saved = bricks ? { ...stored, layout } : stored;
    if (stored.layoutRevision && bricks) {
      const { executable: _executable, ...draft } = saved;
      validatePortableLayout(review.portable, bricks, parse(LayoutSave, draft, 'Maquette enregistrée'), parameterSlots);
    }
    return {
      preset,
      saved,
      model: {
        ...modelMetadata(preset.id, saved),
        name: preset.name,
        deliveryTarget: preset.content.deliveryTarget === 'vst3' ? 'vst3' : 'standalone',
        ...(preset.content.deliveryTarget === 'vst3' && { vst3Name: suggestedVst3Name(preset.name) }),
        ...(circuit && {
          circuit: true,
          ...(parameterSlots && { parameterSlots }),
          publicInterface: logicalCircuitObject(preset.content, presets.componentPresentations(), stored)
            .publicInterface,
        }),
        graph: preset.content,
        ...review,
        ...(bricks && { bricks, portableEq: portableEqContract(), proposal, omittedMeasures }),
      },
    };
  }
  function compiled(model) {
    if (!model.portable) throw new ApiError('VALIDATION', codes.VALIDATION, model.problems.join('\n'));
    return model.portable;
  }
  api.get(
    '/models/:id',
    route((req, res) => res.json({ ...modelFor(req.params.id).model, eventRevision: modelSequence })),
  );

  const circuitObject = (preset) => {
    const revision = modelRevision(preset);
    return {
      id: preset.id,
      name: preset.name,
      revision,
      eventRevision: modelSequence,
      ...logicalCircuitObject(preset.content, presets.componentPresentations(), layoutFor(preset.id, revision)),
    };
  };

  function componentDetail(model, componentId) {
    const instance = model.processingGraph.components.find((c) => c.id === componentId);
    if (!instance) throw new ApiError('NOT_FOUND', 404, 'Instance inconnue : ' + componentId);
    const definition = model.componentDefinitions.find(
      (d) => d.id === instance.definition.id && d.revision === instance.definition.revision,
    );
    return { instance, definition };
  }

  // An arbitrary supplied circuit, not another hardcoded creation template.
  api.post(
    '/models/circuits',
    route(async (req, res) => {
      let preset;
      if (req.body?.template !== undefined) {
        const data = parse(PresetCreate, req.body, 'Circuit');
        if (!['vst3Circuit', 'standaloneCircuit'].includes(data.template))
          throw new ApiError('VALIDATION', 400, 'Choisir un modèle de circuit.');
        preset = await createEmptyCircuit(data);
      } else {
        const { name, content, draft } = parse(
          z.strictObject({ name: z.string().min(1).max(60), content: z.unknown(), draft: z.literal(true).optional() }),
          req.body,
          'Circuit',
        );
        preset = await circuits.create(name, content, draft, checkCircuitCapabilities);
        if (!draft) changed(preset.id);
      }
      res.status(201).json(circuitObject(preset));
    }),
  );

  api.get(
    '/models/:id/circuit',
    route((req, res) => res.json(circuitObject(circuits.read(req.params.id)))),
  );

  api.get(
    '/models/:id/circuit/components/:componentId',
    route((req, res) => {
      res.json(componentDetail(circuitObject(circuits.read(req.params.id)), req.params.componentId));
    }),
  );

  function publishCircuit(preset) {
    const circuit = circuitObject(preset);
    publishModel(preset.id, layoutFor(preset.id, circuit.revision), circuit);
    return circuit;
  }
  function changeCircuit(preset) {
    const circuit = publishCircuit(preset);
    engine.updateAudition?.(preset);
    return circuit;
  }
  // The committed document is materialized once for the command and its event.
  function mutateCircuit(id, edit, notify, revision) {
    let document;
    const preset = circuits.mutate(
      id,
      edit,
      (updated) => {
        document = notify(updated);
      },
      revision,
    );
    return document ?? circuitObject(preset);
  }
  api.put(
    '/models/:id/circuit/public-interface',
    route((req, res) => {
      const command = parse(PublicInterfaceEdit, req.body, 'Interface publique');
      res.json(
        mutateCircuit(
          req.params.id,
          (previous) => ({ session: { ...previous, publicParameters: command.parameters } }),
          // Exposure does not change the audio program. Do not rebuild its
          // audition or send lane edits; only publish the new model revision.
          publishCircuit,
          command.revision,
        ),
      );
    }),
  );
  api.patch(
    '/models/:id/circuit/routing',
    route((req, res) => {
      const command = parse(RoutingEdit, req.body, 'Routage du circuit');
      res.json(
        mutateCircuit(req.params.id, (previous) => editRouting(previous, command), changeCircuit, command.revision),
      );
    }),
  );
  api.post(
    '/models/:id/circuit/components',
    route((req, res) => {
      const command = parse(ComponentInsert, req.body, 'Insertion de composant');
      res
        .status(201)
        .json(
          mutateCircuit(
            req.params.id,
            (previous) => insertComponent(previous, command, (id) => variants.composition(id)),
            changeCircuit,
            command.revision,
          ),
        );
    }),
  );
  api.patch(
    '/models/:id/circuit/components/:componentId',
    route((req, res) => {
      const command = parse(ComponentEdit, req.body, 'Modification de composant');
      res.json(
        mutateCircuit(
          req.params.id,
          (previous) => editComponent(previous, req.params.componentId, command),
          changeCircuit,
          command.revision,
        ),
      );
    }),
  );
  api.delete(
    '/models/:id/circuit/components/:componentId',
    route((req, res) => {
      const revision = parse(CircuitRevision, req.query.revision, 'Révision du circuit');
      res.json(
        mutateCircuit(
          req.params.id,
          (previous) => ejectComponent(previous, req.params.componentId),
          changeCircuit,
          revision,
        ),
      );
    }),
  );

  // The same layout write path serves the Studio and an explicit application
  // of a reusable visual asset. It never writes the circuit document.
  function saveLayout(current, draft) {
    const { preset, saved, model } = current;
    const maquette = { ...draft, layoutRevision: revisionOf([draft.layout, draft.icon]) };
    if (maquette.layoutRevision === saved.layoutRevision) return maquette;
    checkPresentation(model.circuit, draft.layout);
    validatePortableLayout(compiled(model), model.bricks, draft, model.parameterSlots);
    const updated = { ...maquette, ...(saved.executable && { executable: saved.executable }) };
    presets.saveMixerLayout(preset.id, updated);
    publishModel(preset.id, updated, model.circuit ? circuitObject(preset) : undefined);
    return maquette;
  }

  api.put(
    '/models/:id/layout',
    route((req, res) => {
      const draft = parse(LayoutSave, req.body, 'Maquette');
      const current = modelFor(req.params.id);
      checkLayoutRevision(draft, current.saved);
      res.json(saveLayout(current, draft));
    }),
  );

  function presentationContext(id, componentId, request) {
    const current = modelFor(id);
    checkLayoutRevision(request, current.saved);
    if (!current.model.circuit)
      throw new ApiError('VALIDATION', 400, 'La présentation d’un composant exige un circuit éditable.');
    const { instance } = componentDetail(logicalCircuitObject(current.preset.content), componentId);
    compiled(current.model);
    const family = instance.presentation?.family;
    if (!family || !instance.definition.revision)
      throw new ApiError('VALIDATION', 400, 'Ce composant ne possède pas de panneau à définition versionnée.');
    return { current, instance, family };
  }

  api.get(
    '/presentations/:presentationId',
    route((req, res) => res.json(presets.componentPresentation(req.params.presentationId))),
  );

  api.post(
    '/models/:id/circuit/components/:componentId/presentations',
    route((req, res) => {
      const request = parse(PresentationPublish, req.body, 'Publication de présentation');
      const { current, instance, family } = presentationContext(req.params.id, req.params.componentId, request);
      if (!current.saved.layoutRevision)
        throw new ApiError('VALIDATION', 400, 'Enregistrer la maquette avant de publier une présentation.');
      const asset = componentPresentation(
        request.name,
        instance.definition,
        family,
        current.saved.layout,
        instance.id,
        request.elementId,
      );
      const created = presets.publishComponentPresentation(asset);
      if (created)
        engine.emit('componentPresentations.changed', {
          id: asset.id,
          revision: asset.id,
          definition: asset.definition,
          presentation: presentationReference(asset),
        });
      res.status(created ? 201 : 200).json(asset);
    }),
  );

  api.put(
    '/models/:id/circuit/components/:componentId/presentation',
    route((req, res) => {
      const request = parse(PresentationApply, req.body, 'Sélection de présentation');
      const { current, instance, family } = presentationContext(req.params.id, req.params.componentId, request);
      const asset = presets.componentPresentation(request.presentationId);
      if (
        asset.definition.id !== instance.definition.id ||
        asset.definition.revision !== instance.definition.revision ||
        asset.family !== family
      )
        throw new ApiError('VALIDATION', 400, 'La présentation appartient à une autre définition ou révision.');
      // The family shares a panel in the existing Studio. Instantiation is
      // explicit and detached: no silent propagation to any other maquette.
      res.json(
        saveLayout(current, {
          revision: request.revision,
          layoutRevision: request.layoutRevision,
          layout: applyComponentPresentation(current.saved.layout, asset, instance.id, request.page, request.cell),
          icon: current.saved.icon,
        }),
      );
    }),
  );

  function validatedExport(id, request, current = modelFor(id)) {
    const { preset, saved, model } = current;
    checkLayoutRevision(request, saved);
    if (!saved.layoutRevision)
      throw new ApiError('VALIDATION', codes.VALIDATION, 'Enregistrez la maquette avant de demander son export.');
    if (model.deliveryTarget !== 'vst3' && request.vst3Name !== undefined)
      throw new ApiError('VALIDATION', codes.VALIDATION, 'Nom VST3 réservé aux modèles VST3.');
    const draft = model.maquette;
    const graph = compiled(model);
    const hostInterface =
      model.circuit && hostParameterManifest(preset.content, graph, model.parameterSlots, draft.layout);
    return {
      format: 'scmixer.mixer.v3',
      ...(model.deliveryTarget === 'vst3' && { deliveryTarget: 'vst3', hostContent: preset.content }),
      ...(hostInterface && { hostInterface }),
      ...(model.deliveryTarget === 'standalone' &&
        draft.layout.interface?.presentationMode === 'explicit' && { parameterSlots: model.parameterSlots }),
      modelName: model.deliveryTarget === 'vst3' ? checkedVst3Name(request.vst3Name ?? preset.name) : preset.name,
      model: { id, revision: draft.revision, layoutRevision: draft.layoutRevision },
      graph: model.circuit ? graph : graphWithValues(graph, draft.layout.interface?.values),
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

  // Compilation lancée par le moteur (réglages de /github) : même export validé que /export.
  api.post(
    '/models/:id/build',
    route(async (req, res) => {
      const { verifyAudio, target, ...request } = parse(LayoutBuild, req.body, 'Compilation portable');
      const current = modelFor(req.params.id);
      if (current.model.deliveryTarget === 'vst3' && (!target || verifyAudio))
        throw new ApiError(
          'VALIDATION',
          codes.VALIDATION,
          'VST3 : confirmez le dépôt et la branche sans test audio standalone.',
        );
      const exported = validatedExport(req.params.id, request, current);
      res.status(202).json(await dispatchPortableBuild(exported, { verifyAudio }, github.forTarget(target)));
    }),
  );

  // Réglages communs à tous les modèles : chaque fenêtre ouverte suit github.changed, sans relire.
  let githubRevision = 0;
  api.get(
    '/github',
    route((req, res) => res.json({ ...github.describe(), revision: githubRevision })),
  );
  api.put(
    '/github',
    route((req, res) => {
      assertLocal(req, 'Les réglages GitHub ne se modifient que depuis cette machine.');
      const settings = github.update(parse(GithubSettingsUpdate, req.body, 'Réglages GitHub'));
      const answer = { ...settings, revision: ++githubRevision };
      engine.emit('github.changed', { id: 'github', ...answer });
      res.json(answer);
    }),
  );

  api.put(
    '/models/:id/executable',
    route((req, res) => {
      const executable = parse(ExecutableBuild, req.body, 'Exécutable du modèle');
      const id = req.params.id;
      if (executable.model.id !== id)
        throw new ApiError('VALIDATION', codes.VALIDATION, 'Cet exécutable appartient à un autre modèle.');
      const current = modelFor(id, true);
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
      engine.releaseAudition?.({ id: req.params.id });
      changed(req.params.id, true);
      publishModel(req.params.id);
      res.status(204).end();
    }),
  );

  api.post(
    '/presets/:id/apply',
    route(async (req, res) => {
      const preset = presets.get(req.params.id);
      assertStandalone(preset);
      if (preset.content.deliveryTarget === 'standalone')
        throw new ApiError('VALIDATION', codes.VALIDATION, 'Chaîne autonome sans session SuperCollider.');
      const { content, probes } = preset;
      const session = await engine.mutate((current, { meterIdFor }) => {
        const next = applyPreset(current, content);
        assertModelsAvailable(next, engine.state().models);
        return { session: next, replaceAllSources: true, code: applyPresetCode(current, next, meterIdFor) };
      });
      if (probes) engine.emit('modelProbes', { probes });
      res.json({ ...statePayload(engine, session), ...(probes && { probes }) });
    }),
  );
  return changeCircuit;
}
