import { swaggerClient } from './swagger-client.js';

// The only input is the published OpenAPI example; every business operation
// uses Swagger Client against the real HTTP API, not a storage or DSP constructor.
export async function morsureSwagger(base, diagnostic) {
  const { invoke, example } = await swaggerClient(base, diagnostic);
  const compose = example('/api/components/compositions', 'post', 'morsure');
  const primitives = await invoke('listFaustPrimitives');
  const original = await invoke('readComponentDefinition', { id: 'scvst.acid01' });
  const definition = await invoke('publishFaustComposition', {}, compose, 201);
  const published = await invoke('readComponentDefinition', { id: definition.id });
  const circuit = await invoke('createCircuit', {}, { name: 'Morsure', template: 'vst3Circuit', draft: true }, 201);
  const inserted = await invoke(
    'insertCircuitComponent',
    { id: circuit.id },
    {
      ...example('/api/models/{id}/circuit/components', 'post', 'morsure'),
      revision: circuit.revision,
      after: { objectId: circuit.processingGraph.routing[0].id, portId: 'out' },
      selection: definition.id,
    },
    201,
  );
  const { portable: plan } = await invoke('getModelsById', { id: circuit.id });
  return { compose, primitives, original, definition, published, inserted, plan, invoke };
}
