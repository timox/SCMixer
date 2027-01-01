import { z } from 'zod';
import { ConstantValue, FaustComposition } from '../contract/faust-composition.js';
import { FaustSymbolReference } from '../contract/faust-primitives.js';
import { CircuitContent, CircuitLane, CircuitComponent, ParameterLinks } from '../session/circuit-model.js';
import { LaneDestination } from '../contract/lanes.js';
import { SourceIdentity } from '../contract/schemas.js';
import { ComponentInsert, ComponentEdit, RoutingEdit, PublicInterfaceEdit } from '../session/circuit-commands.js';
import { PresentationPublish, PresentationApply } from '../session/component-presentations.js';

// The published object contract is generated from the same schemas that accept
// mutations. Custom semantic constraints (routing, ownership, DSP capabilities)
// remain enforced by CircuitContent at the API boundary.
export function circuitSchemas() {
  const registry = z.registry();
  registry.add(ConstantValue, { id: 'ConstantValue' });
  registry.add(FaustSymbolReference, { id: 'FaustSymbolReference' });
  registry.add(FaustComposition, { id: 'FaustComposition' });
  registry.add(ComponentInsert, { id: 'ComponentInsert' });
  registry.add(ComponentEdit, { id: 'ComponentEdit' });
  registry.add(RoutingEdit, { id: 'RoutingEdit' });
  registry.add(PublicInterfaceEdit, { id: 'PublicInterfaceEdit' });
  registry.add(PresentationPublish, { id: 'PresentationPublish' });
  registry.add(PresentationApply, { id: 'PresentationApply' });
  registry.add(CircuitContent, { id: 'CircuitContent' });
  registry.add(CircuitLane, { id: 'CircuitLane' });
  registry.add(CircuitComponent, { id: 'CircuitComponent' });
  registry.add(LaneDestination, { id: 'CircuitRouting' });
  registry.add(SourceIdentity, { id: 'CircuitSource' });
  registry.add(ParameterLinks, { id: 'CircuitParameterLinks' });
  const base = '#/components/schemas/';
  const { schemas } = z.toJSONSchema(registry, {
    target: 'draft-2020-12',
    io: 'output',
    uri: (id) => base + id,
  });
  // Zod's external registry emits an URI of its own for recursive JSON values.
  // Embed them in the OpenAPI document, without creating an external reference.
  const { __shared, ...named } = schemas;
  if (__shared) named.CircuitDefinitions = __shared;
  named.CircuitContent.description =
    'Circuit d’origine → entrée → couloirs et composants → sortie. Les routes audio doivent être acycliques ; les capacités, identités DSP et références sont validées par le moteur.';
  named.CircuitLane.description =
    'Port d’entrée, port de sortie, transit ou bande appartenant à un répartiteur. Les étapes sont ordonnées.';
  named.CircuitComponent.description =
    'Instance identifiée de traitement ou opération structurelle : paramètres, contournement, modulations et références de routage selon le type.';
  named.CircuitRouting.description =
    'Envoi explicite vers un couloir ou un port physique, avec matrice de canaux et niveau.';

  return JSON.parse(
    JSON.stringify(named, (key, value) => {
      if (key === '$id' || key === '$schema') return undefined;
      if (key === '$ref' && typeof value === 'string')
        return value.replace(base + '__shared#/', base + 'CircuitDefinitions/');
      return value;
    }),
  );
}
