import { z } from 'zod';
import { route } from '../async-route.js';
import { ApiError } from '../../contract/errors.js';
import { parse } from '../../session/session-model.js';

const insert = z.strictObject({
  pluginPath: z.string().min(1),
  beforeStage: z.literal('mix'),
  beforeStep: z.string().min(1).optional(),
  firstChannel: z.number().int().min(1).max(64).optional(),
});
const generation = z.strictObject({ generation: z.number().int().positive().safe() });
const instance = z.string().uuid();
const settings = z.strictObject({ directories: z.array(z.string()), blacklist: z.array(z.string()) });
const parameter = generation.extend({ value: z.number().min(0).max(1) });
const editor = generation.extend({ visible: z.boolean() });
const readGeneration = z.coerce.number().int().positive().safe();
const fileList = z.strictObject({ files: z.array(z.string()).min(1) });

export function registerVstRoutes(api, engine) {
  api.get(
    '/plugins',
    route((req, res) => res.json({ available: engine.vstAvailable() })),
  );
  const resource = '/sources/:id/inserts/:instanceId';
  const local = (req, res, next) => {
    const { host, origin } = req.headers;
    if (!/^(localhost|127\.0\.0\.1)(:\d+)?$/i.test(host ?? '') || (origin && origin !== `http://${host}`)) {
      return next(new ApiError('VALIDATION', 400, 'Commande VST3 locale attendue.'));
    }
    next();
  };
  api.get(
    '/plugins/catalog',
    local,
    route((req, res) => res.json(engine.vstCatalog.snapshot())),
  );
  api.put(
    '/plugins/settings',
    local,
    route((req, res) => {
      res.json(engine.vstCatalog.configure(parse(settings, req.body, 'Préférences VST3')));
    }),
  );
  api.post(
    '/plugins/blacklist',
    local,
    route((req, res) => {
      const { files } = parse(fileList, req.body, 'Exclusion VST3');
      res.json(engine.vstCatalog.configure({ blacklist: [...engine.vstCatalog.blacklist, ...files] }));
    }),
  );
  api.post(
    '/plugins/scan',
    local,
    route((req, res) => {
      engine.vstCatalog.scan().catch((error) => console.error('Inventaire VST3 :', error.message));
      res.status(202).json(engine.vstCatalog.snapshot());
    }),
  );
  api.post(
    '/plugins/catalog/rescan',
    local,
    route((req, res) => {
      const { files } = parse(fileList, req.body, 'Réanalyse VST3');
      engine.vstCatalog.scan(files).catch((error) => console.error('Réanalyse VST3 :', error.message));
      res.status(202).json(engine.vstCatalog.snapshot());
    }),
  );

  const validate = [
    local,
    (req, res, next) => {
      const result = instance.safeParse(req.params.instanceId);
      if (!result.success) return next(new ApiError('VALIDATION', 400, 'Identifiant d’instance VST3 invalide.'));
      next();
    },
  ];
  api.get(
    resource + '/controls',
    validate,
    route(async (req, res) => {
      const { id, instanceId } = req.params;
      const generation = parse(readGeneration, req.query.generation, 'Génération VST3');
      res.json(await engine.vstControls(id, instanceId, generation));
    }),
  );
  api.put(
    resource + '/controls/:index',
    validate,
    route(async (req, res) => {
      const { id, instanceId } = req.params;
      const index = parse(z.coerce.number().int().nonnegative().safe(), req.params.index, 'Index VST3');
      const { generation, value } = parse(parameter, req.body, 'Paramètre VST3');
      res.json(await engine.vstControls(id, instanceId, generation, index, value));
    }),
  );
  api.post(
    resource + '/editor',
    validate,
    route(async (req, res) => {
      const { id, instanceId } = req.params;
      const { generation, visible } = parse(editor, req.body, 'Éditeur VST3');
      await engine.vstEditor(id, instanceId, generation, visible);
      res.status(204).end();
    }),
  );
  api.put(
    resource,
    validate,
    route(async (req, res) => {
      const { id, instanceId } = req.params;
      const body = parse(insert, req.body, 'Insert VST3');
      const { created, record } = await engine.openVst(
        id,
        instanceId,
        body.pluginPath,
        body.beforeStep,
        body.firstChannel,
      );
      res.status(created ? 201 : 200).json(record);
    }),
  );
  api.post(
    resource + '/eject',
    validate,
    route(async (req, res) => {
      const { generation: expected } = parse(generation, req.body, 'Génération VST3');
      res.json(await engine.ejectVst(req.params.id, req.params.instanceId, expected));
    }),
  );
  api.delete(
    resource,
    validate,
    route(async (req, res) => {
      await engine.removeVst(req.params.id, req.params.instanceId);
      res.status(204).end();
    }),
  );
}
