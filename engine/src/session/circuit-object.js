import { routedWidth, HOST_SIDECHAIN } from '../contract/lanes.js';
import { nativeFaustEffect, nativeFaustFields } from '../contract/faust-dsp.js';
import { variantArgs } from '../contract/variant-controls.js';
import { circuitPublicCandidates, publicParameterId, referenceKey } from './circuit-interface.js';
import { presentationsFor } from './component-presentations.js';
import { circuitParameters, wetDryControls } from './portable-graph.js';

// Logical object view of the existing authoring graph. No second stored graph,
// DSP implementation or compiler. Only declared facts are exposed.
const audio = (id, direction, role, channels, optional = false) => ({
  id,
  direction,
  nature: 'audio',
  role,
  channels,
  optional,
});
const end = (objectId, portId) => ({ objectId, portId });
const main = (width) => [audio('main', 'input', 'main', width), audio('out', 'output', 'output', width)];

// A single definition representation for the catalogue and every circuit instance.
export function nativeComponentDefinition(native, presentations = []) {
  const definition = {
    id: native.id,
    revision: native.descriptor.sourceSha256,
    name: native.name,
    nature: native.composition ? 'composite' : 'transformation',
    ...(native.composition && { composition: native.composition }),
    implementation: {
      kind: 'faust',
      sourcePath: native.sourcePath,
      ...(native.descriptor.libraries && { libraries: native.descriptor.libraries }),
      ...(native.descriptor.compilerOptions && { compilerOptions: native.descriptor.compilerOptions }),
    },
    ports: main(native.descriptor.inputs).map((port) =>
      port.direction === 'output' ? { ...port, channels: native.descriptor.outputs } : port,
    ),
    parameters: native.descriptor.parameters,
    publicInterface: {
      status: 'defined',
      parameters: nativeFaustFields(native).map((field) => ({ id: field.id, access: 'read-write' })),
    },
    ...(native.descriptor.specialization && { specialization: native.descriptor.specialization }),
    capabilities: {
      inputs: native.descriptor.inputs,
      outputs: native.descriptor.outputs,
      ...(native.descriptor.spectral && { spectral: native.descriptor.spectral }),
      ...(native.descriptor.latency && { latency: native.descriptor.latency }),
    },
    ...(native.descriptor.primitives && { primitives: native.descriptor.primitives }),
    ...(native.descriptor.transformation && { transformation: native.descriptor.transformation }),
  };
  return { ...definition, presentations: presentationsFor(definition, presentations) };
}

export function circuitObject(content, presentations = [], layout = {}) {
  const { lanes, deliveryTarget, sources } = content;
  const byId = new Map(lanes.map((lane) => [lane.id, lane]));
  // The object API edits declared variant names; mxVarN remains the internal
  // address used by the portable plan, lane commands and existing layouts.
  const steps = new Map(lanes.flatMap((lane) => lane.steps.map((step) => [step.id, step])));
  const parameterId = (instanceId, control) => publicParameterId(steps.get(instanceId), control);
  const resolved = new Map(lanes.map((lane) => [lane.id, circuitParameters(content, lane, true)]));
  const inputLane = lanes.find((lane) => lane.kind === 'entry');
  const host = deliveryTarget === 'vst3';
  const input = {
    id: inputLane.id,
    ports: [
      audio('main', 'input', 'main', inputLane.width),
      ...(host ? [audio('sidechain', 'input', 'sidechain', inputLane.width, true)] : []),
    ],
  };
  const output = lanes
    .filter((lane) => lane.kind === 'exit')
    .map((lane) => ({
      id: lane.id,
      ports: [audio('out', 'output', 'output', lane.width)],
    }));
  const definitions = new Map();
  const components = [];
  const connections = [];
  const routing = [];
  const parameterBindings = [];
  const boundaries = new Map();
  const connect = (source, destination, operation, details = {}) =>
    connections.push({ source, destination, operation, ...details });
  function addDefinition(definition) {
    const key = JSON.stringify([definition.id, definition.revision]);
    if (!definitions.has(key)) definitions.set(key, definition);
    return { id: definition.id, revision: definition.revision };
  }
  function visit(lane, start) {
    let source = start;
    const points = new Map([['entry', start]]);
    const width = routedWidth(content, lane);
    const parameters = resolved.get(lane.id);
    for (const step of lane.steps) {
      const native = step.type === 'faust' ? nativeFaustEffect(step.effect, step.composition) : undefined;
      const isSplit = step.type === 'splitter';
      const isSum = step.type === 'sum';
      const wetDry = step.type === 'selector' && step.wetPct !== undefined;
      const split = isSum ? lane.steps.find((s) => s.id === step.splitterId) : undefined;
      const sidechainUsed =
        host && (step.stage === HOST_SIDECHAIN.stage || step.modulation?.some((m) => m.source === 'envelope'));
      const ports = isSplit
        ? [
            audio('main', 'input', 'main', width),
            ...step.bands.map((b) => audio(b.laneId, 'output', 'output', step.mode === 'pairs' ? 2 : width)),
          ]
        : isSum
          ? [
              ...split.bands.map((b) => audio(b.laneId, 'input', 'main', split.mode === 'pairs' ? 2 : width)),
              audio('out', 'output', 'output', width),
            ]
          : main(width);
      const alternative = step.type === 'selector' ? points.get(step.pointB) : undefined;
      if (alternative) ports.push(audio('alternative', 'input', step.wetPct === undefined ? 'main' : 'dry', width));
      if (sidechainUsed) ports.push(audio('sidechain', 'input', 'sidechain', inputLane.width, true));
      const { values: _instanceValues, settings: _instanceSettings, ...variantDocumentation } = step.variant ?? {};
      const definition = native
        ? nativeComponentDefinition(native, presentations)
        : {
            id: step.variantId ?? step.stage ?? 'scmixer.' + (wetDry ? 'wetDry' : step.type),
            revision: step.variant?.def ?? null,
            name: parameters.get(step.id)?.name ?? (wetDry ? 'Wet/Dry' : step.type),
            nature: isSplit || isSum || step.type === 'selector' ? 'routing' : 'transformation',
            implementation: {
              kind: step.type,
              ...(step.type === 'processing' && {
                documentation: {
                  type: step.type,
                  custom: step.custom,
                  scope: step.scope ?? 'source',
                  stage: step.stage,
                  ...(step.variant && { variant: variantDocumentation }),
                },
              }),
            },
            parameters: (wetDry ? wetDryControls(step.wetPct) : (parameters.get(step.id)?.controls ?? [])).map(
              ({ control, ...p }) => ({
                id: parameterId(step.id, control),
                ...p,
              }),
            ),
            capabilities: {},
            publicInterface: { status: 'not-modeled', parameters: null },
          };
      if (!native) definition.presentations = presentationsFor(definition, presentations);
      // Ports are resolved at each insertion (splitter branch IDs and width are
      // instance-specific). Definitions carry the native descriptor, not this layout.
      const component = {
        id: step.id,
        definition: addDefinition(definition),
        ...(parameters.get(step.id)?.family && {
          presentation: {
            resource: 'layout',
            family: parameters.get(step.id).family,
            layoutRevision: layout.layoutRevision ?? '',
          },
        }),
        ports,
        bypass: step.bypass,
        parameterValues:
          step.type === 'selector'
            ? step.wetPct === undefined
              ? { selectedB: step.selectedB }
              : { wetPct: step.wetPct }
            : step.variant
              ? Object.fromEntries(
                  Object.entries(variantArgs(step.variant)).map(([control, value]) => [
                    parameterId(step.id, control),
                    value,
                  ]),
                )
              : step.type === 'processing'
                ? Object.fromEntries(
                    (parameters.get(step.id)?.controls ?? []).map(({ control, type }) => [
                      control,
                      type === 'boolean'
                        ? Boolean(parameters.get(step.id).values[control])
                        : parameters.get(step.id).values[control],
                    ]),
                  )
                : (step.values ?? step.settings ?? {}),
        ...(step.modulation && { modulations: step.modulation }),
        ...(step.type === 'selector' && {
          selector: {
            pointB: step.pointB,
            mode: step.wetPct === undefined ? 'selection' : 'wetDry',
          },
        }),
        ...(alternative &&
          step.wetPct !== undefined && {
            wetDry: { dry: alternative, wet: source, parameter: { instanceId: step.id, parameterId: 'wetPct' } },
          }),
        ...(isSplit && {
          splitter: {
            mode: step.mode ?? 'bands',
            bands: step.bands.map(({ laneId, ...band }) => ({ portId: laneId, ...band })),
          },
        }),
        ...(isSum && { sum: { splitterId: step.splitterId } }),
        ...(step.channels && { channels: step.channels }),
      };
      components.push(component);
      for (const link of step.parameterLinks ?? [])
        parameterBindings.push({
          source: { instanceId: link.sourceStep, parameterId: parameterId(link.sourceStep, link.sourceControl) },
          destination: { instanceId: step.id, parameterId: parameterId(step.id, link.targetControl) },
          depth: link.depth,
        });
      if (alternative)
        connect(alternative, end(step.id, 'alternative'), step.wetPct === undefined ? 'selection' : 'wetDry');
      if (sidechainUsed) connect(end(input.id, 'sidechain'), end(step.id, 'sidechain'), 'sidechain');
      if (isSum) {
        for (const b of split.bands) {
          const band = byId.get(b.laneId);
          const from = visit(band, end(split.id, b.laneId));
          connect(from, end(step.id, b.laneId), 'sum', {
            ...(band.levelDb !== undefined && { levelDb: band.levelDb }),
            ...(band.mute !== undefined && { mute: band.mute }),
            ...(band.solo !== undefined && { solo: band.solo }),
          });
        }
      } else {
        connect(source, end(step.id, 'main'), 'series');
      }
      source = isSplit ? null : end(step.id, 'out');
      if (source) points.set(step.id, source);
    }
    return source;
  }
  for (const lane of lanes.filter((l) => l.kind !== 'band')) {
    if (lane.kind === 'entry') {
      boundaries.set(lane.id, { from: end(lane.id, 'main') });
    } else if (lane.kind === 'exit') {
      boundaries.set(lane.id, { to: end(lane.id, 'out') });
    } else {
      // The existing bus is an explicit routing junction, not a DSP component.
      routing.push({
        id: lane.id,
        name: lane.name,
        ports: main(lane.width),
        ...(lane.mute !== undefined && { mute: lane.mute }),
        ...(lane.solo !== undefined && { solo: lane.solo }),
      });
      const from = visit(lane, end(lane.id, 'out'));
      boundaries.set(lane.id, { to: end(lane.id, 'main'), from });
    }
  }
  for (const lane of lanes.filter((l) => l.kind !== 'band')) {
    for (const route of lane.destinations) {
      // CircuitContent admits only lane destinations; physical bindings
      // belong to BuildTarget's exit ports, never to the processing graph.
      const { laneId, kind: _kind, ...details } = route;
      connect(boundaries.get(lane.id).from, boundaries.get(laneId).to, 'route', { routingOwner: lane.id, ...details });
    }
  }
  const constants = new Set(layout.layout?.interface?.constants ?? []);
  const published = layout.layoutRevision
    ? components.flatMap((instance) => {
        if (!instance.presentation) return [];
        const definition = definitions.get(JSON.stringify([instance.definition.id, instance.definition.revision]));
        return (definition.publicInterface.parameters ?? [])
          .filter((parameter) => !constants.has(instance.presentation.family + '.' + parameter.id))
          .map((parameter) => ({
            id: instance.id + ':' + parameter.id,
            targets: [{ instanceId: instance.id, parameterId: parameter.id }],
            access: parameter.access,
          }));
      })
    : null;
  const explicit = Array.isArray(content.publicParameters);
  const availableParameters = circuitPublicCandidates(content, resolved);
  const selected = explicit ? new Set(content.publicParameters.map(referenceKey)) : null;
  const publicParameters = explicit
    ? availableParameters
        .filter((reference) => selected.has(referenceKey(reference)))
        .map(({ instanceId, parameterId }) => ({
          id: instanceId + ':' + parameterId,
          targets: [{ instanceId, parameterId }],
          access: 'read-write',
          automatable: true,
        }))
    : content.publicParameters === null
      ? null
      : published;
  return {
    input,
    processingGraph: { components, connections, routing, parameterBindings },
    output,
    componentDefinitions: [...definitions.values()],
    publicInterface: {
      status: explicit
        ? 'defined'
        : content.publicParameters === null
          ? 'pending-selection'
          : published
            ? 'partial'
            : 'not-modeled',
      parameters: publicParameters,
      availableParameters,
    },
    presentation: { resource: 'layout', layoutRevision: layout.layoutRevision ?? '' },
    buildTarget: {
      format: deliveryTarget,
      ...(host
        ? { binding: 'host' }
        : {
            sources,
            outputs: lanes
              .filter((l) => l.kind === 'exit')
              .map(({ id, firstChannel, width }) => ({ id, firstChannel, width })),
          }),
    },
    supervisor: { authoringAvailable: true, hotEjectionImplemented: false },
  };
}
