import { isDeepStrictEqual } from 'node:util';
import { routedWidth } from '../../contract/lanes.js';
import { z } from 'zod';
import { SOURCE_STAGES, BAND_GROUPS, SourcePatch } from '../../contract/schemas.js';
import { stageResponse } from './curve-response.js';
import { route } from '../async-route.js';
import { ApiError, parse } from '../../contract/errors.js';
import {
  addSource,
  patchSource,
  removeSource,
  setSourceStage,
  setSourceBand,
  resetSourceStage,
  resetSourceBand,
  resetSource,
} from '../../session/session-model.js';
import {
  addSourceCode,
  replaceSourceCode,
  removeSourceCode,
  resetMoogCode,
  sourceFileSetCode,
} from '../../sc/commands.js';
import { assertLocal } from '../local-request.js';
import { describeSources, sameInputRouting } from '../../session/source-inputs.js';
import { sourceGraph } from '../../contract/chains.js';

const find = (session, id) => {
  const source = session.sources.find((s) => s.id === id);
  if (!source) throw new ApiError('NOT_FOUND', 404, `Source inconnue : ${id}.`);
  return source;
};

const known = (list, value, what) => {
  if (!list.includes(value)) throw new ApiError('NOT_FOUND', 404, `${what} inconnu : ${value}.`);
};

const SourcePreview = z.strictObject({
  sourceId: z.string().optional(),
  name: SourcePatch.shape.name,
  inputs: SourcePatch.shape.inputs.unwrap(),
});
const VizRequest = z.strictObject({ enabled: z.boolean() });

export function sourcePayload(engine, source, session) {
  const lane = session.lanes?.find((l) => l.sourceId === source.id);
  const width = lane && routedWidth(session, lane);
  const vizIndex = engine.vizIndex(source.id);
  const inserts = engine.vstInserts(source.id);
  return {
    ...source,
    ...(width < source.width && { routedWidth: width }),
    ...(inserts.length && { inserts }),
    vizEnabled: vizIndex !== null,
    vizIndex,
  };
}

export function registerSourceRoutes(api, engine) {
  const sourceOf = (session, id) =>
    sourcePayload(engine, find({ sources: describeSources(session.sources, engine.cachedInputDevice()) }, id), session);
  api.get(
    '/sources',
    route(async (req, res) => {
      const device = await engine.inputDevice();
      const session = engine.session();
      res.json(describeSources(session.sources, device).map((source) => sourcePayload(engine, source, session)));
    }),
  );
  // Avant '/sources/:id'.
  api.get(
    '/sources/applications',
    route(async (req, res) => {
      res.json(await engine.applications());
    }),
  );
  api.post(
    '/sources/preview',
    route(async (req, res) => {
      const { sourceId, ...draft } = parse(SourcePreview, req.body, 'Aperçu de source');
      const device = await engine.inputDevice();
      const current = engine.session();
      const next =
        sourceId === undefined
          ? addSource(current, draft, device.inputChannelCount).session
          : patchSource(current, sourceId, draft, device.inputChannelCount);
      const id = sourceId ?? next.sources.at(-1).id;
      const source = describeSources(next.sources, device).find((s) => s.id === id);
      res.json({ source: sourcePayload(engine, source, next) });
    }),
  );

  api.post(
    '/sources',
    route(async (req, res) => {
      if (req.body?.file !== undefined) assertLocal(req, 'Choix de fichier local attendu.');
      const device = await engine.inputDevice();
      let created;
      const session = await engine.configureSources((current, { meterIdFor }) => {
        const result = addSource(current, req.body, device.inputChannelCount);
        created = result.source;
        return { session: result.session, code: addSourceCode(created, meterIdFor(created.id), result.session) };
      });
      res.status(201).json(sourceOf(session, created.id));
    }),
  );

  api.get(
    '/sources/:id',
    route((req, res) => res.json(sourceOf(engine.session(), req.params.id))),
  );
  api.put(
    '/sources/:id/viz',
    route(async (req, res) => {
      const { enabled } = parse(VizRequest, req.body, 'Télémétrie de source');
      await engine.setSourceViz(req.params.id, enabled);
      res.json(sourceOf(engine.session(), req.params.id));
    }),
  );

  api.get(
    '/sources/:id/processing-graph/response',
    route((req, res) => {
      const source = find(engine.session(), req.params.id);
      res.json(stageResponse(req.query, 'source', source.processing, source.variants, engine));
    }),
  );

  api.get(
    '/sources/:id/processing-graph',
    route(async (req, res) => {
      const { session, definitions } = await engine.processingSnapshot({ sourceId: req.params.id });
      res.json(sourceGraph(find(session, req.params.id), definitions, session));
    }),
  );

  api.patch(
    '/sources/:id',
    route(async (req, res) => {
      const { id } = req.params;
      if (req.body?.file?.path !== undefined) assertLocal(req, 'Choix de fichier local attendu.');
      const device = await engine.inputDevice();
      const session = await engine.configureSources((current, { meterIdFor }) => {
        const before = find(current, id);
        const next = patchSource(current, id, req.body, device.inputChannelCount);
        const after = find(next, id);
        if (isDeepStrictEqual(before, after)) return { session: current, unchanged: true };
        const moved = !sameInputRouting(before, after);
        // ~mxReplaceSource construit d'abord les SynthDefs de la nouvelle largeur (jusqu'à environ 9 s pour 256, l'ancienne chaîne reste audible),
        // puis fait descendre l'ancienne chaîne et monter la nouvelle dans un seul bundle.
        // Lecture, pause et boucle d'une source fichier se règlent en place sur son lecteur.
        const transport =
          after.file && (before.file.playing !== after.file.playing || before.file.loop !== after.file.loop);
        const code = moved
          ? replaceSourceCode(after, meterIdFor(id), next)
          : transport
            ? sourceFileSetCode(after)
            : null;
        return { session: next, code };
      });
      res.json(sourceOf(session, id));
    }),
  );

  // « Revenir au début » d'une source fichier, sans modifier la session.
  api.post(
    '/sources/:id/file/restart',
    route(async (req, res) => {
      await engine.restartSourceFile(req.params.id);
      res.status(204).end();
    }),
  );

  api.delete(
    '/sources/:id',
    route(async (req, res) => {
      const { id } = req.params;
      await engine.configureSources((current) => ({ session: removeSource(current, id), code: removeSourceCode(id) }));
      res.status(204).end();
    }),
  );

  // Routes littérales avant la route à paramètre `:stage`.
  const editBand = route(async (req, res) => {
    const { id, band } = req.params;
    known(BAND_GROUPS, band, 'Bande');
    const session = await engine.mutate((current) => {
      const next = setSourceBand(current, id, band, req.body, req.method === 'PATCH');
      // Les nœuds de la source sont réglés par le plan de couloir (sourceLaneCode, à l'application).
      return { session: next };
    });
    res.json(sourceOf(session, id));
  });
  api.route('/sources/:id/processing/bandCompressor/:band').put(editBand).patch(editBand);

  api.post(
    '/sources/:id/processing/reset',
    route(async (req, res) => {
      const { id } = req.params;
      const session = await engine.mutate((current) => {
        const next = resetSource(current, id);
        return { session: next };
      });
      res.json(sourceOf(session, id));
    }),
  );

  api.post(
    '/sources/:id/processing/bandCompressor/:band/reset',
    route(async (req, res) => {
      const { id, band } = req.params;
      known(BAND_GROUPS, band, 'Bande');
      const session = await engine.mutate((current) => {
        const next = resetSourceBand(current, id, band);
        return { session: next };
      });
      res.json(sourceOf(session, id));
    }),
  );

  api.post(
    '/sources/:id/processing/lp/reset-state',
    route(async (req, res) => {
      const { id } = req.params;
      const session = await engine.mutate((current) => {
        if (find(current, id).processing.lp.model !== 'MoogFF') {
          throw new ApiError('VALIDATION', 400, "La réinitialisation d'état ne concerne que le modèle MoogFF.");
        }
        return { session: current, code: resetMoogCode(id) };
      });
      res.json(sourceOf(session, id));
    }),
  );

  api.post(
    '/sources/:id/processing/:stage/reset',
    route(async (req, res) => {
      const { id, stage } = req.params;
      known(SOURCE_STAGES, stage, 'Étage de source');
      const session = await engine.mutate((current) => {
        return { session: resetSourceStage(current, id, stage) };
      });
      res.json(sourceOf(session, id));
    }),
  );

  const editStage = route(async (req, res) => {
    const { id, stage } = req.params;
    known(SOURCE_STAGES, stage, 'Étage de source');
    const session = await engine.mutate((current) => {
      return { session: setSourceStage(current, id, stage, req.body, req.method === 'PATCH') };
    });
    res.json(sourceOf(session, id));
  });
  api.route('/sources/:id/processing/:stage').put(editStage).patch(editStage);
}
