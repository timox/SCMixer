import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { SYNTHDEF_CATALOG } from '../contract/synthdef-catalog.js';

// La grammaire des variantes ne peut modifier ni les ports ni le sélecteur dry/wet de l'enveloppe.
function variantEnvelopes(session) {
  const names = new Map();
  for (const target of [...(session?.sources ?? []), ...Object.values(session?.outputs ?? {})]) {
    for (const variant of Object.values(target.variants ?? {})) {
      const base = SYNTHDEF_CATALOG[variant.scope]?.[variant.stage]?.models.find((m) => m.id === variant.model);
      if (base) names.set(variant.def.replace('{width}', target.width), base.def.replace('{width}', target.width));
    }
  }
  return names;
}

// Un seul /s_get par Synth pour ses adresses de bus et ses sélecteurs de traitement.
// Les descriptions volumineuses passent par un fichier temporaire privé du moteur.
export async function readTopologyPorts(tree, query, session) {
  const synths = tree.nodes.filter((n) => n.kind === 'synth' && /^[A-Za-z0-9_]+$/.test(n.synthDef));
  const envelopes = variantEnvelopes(session);
  const instances = synths
    .map((n) => JSON.stringify([n.nodeId, n.synthDef, envelopes.get(n.synthDef) ?? n.synthDef]))
    .join(',');
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-topology-'));
  const filename = path.join(dir, 'ports.json');
  try {
    const code = String.raw`var defs = Dictionary.new, ports = List.new, values = List.new, ids = List.new;
var pending = 0, cond = Condition(false), responders = List.new, messages = List.new;
var describe = { |name, d|
  var rows = List.new, expression;
  expression = { |b|
    case { b.isNumber } { b }
         { b.isKindOf(Symbol) } { b.asString }
         { b.isKindOf(OutputProxy) and: { b.source.isKindOf(Control) } } {
           var control = d.controls.detect { |c| c.index == (b.outputIndex + b.source.specialIndex) };
           if(control.isNil) { "" } { control.name.asString }
         }
         { b.isKindOf(NumOutputBuses) } { ["hardwareOutputs"] }
         { b.isKindOf(BinaryOpUGen) and: { ['+', '-', '*'].includes(b.operator) } } {
           [b.operator.asString] ++ b.inputs.collect { |v| expression.(v) }
         }
         { true } { "" }
  };
  if(d.notNil) {
    [[d.inputs, "reads"], [d.outputs, "writes"]].do { |pair|
      pair[0].do { |io|
        var address = io.startingChannel;
        if(io.rate == \audio) {
          if(address.isKindOf(UGen) and: { d.def.notNil }) {
            address = d.def.children[address.synthIndex]
          };
          address = expression.(address);
          rows.add([pair[1], address, io.numberOfChannels, io.type.name.asString])
        }
      }
    };
    ports.add([name, rows.asArray])
  };
  defs[name] = rows.asArray
};
var identify = { |node, scope, target, stage, instance = ""|
  if(node.notNil) { ids.add([node.nodeID, scope, target.asString, stage.asString, instance.asString]) }
};
protect {
  [${instances}].do { |instance|
    var id = instance[0], name = instance[1], names, collectNames;
    var desc = SynthDescLib.global.at(name.asSymbol) ?? { SynthDescLib.global.at(instance[2].asSymbol) };
    if(defs[name].isNil) { describe.(name, desc) };
    names = Set.new;
    collectNames = { |x|
      if(x.isString) { if(x.notEmpty) { names.add(x) } } {
        if(x.isArray) { x.drop(1).do { |term| collectNames.(term) } }
      }
    };
    defs[name].do { |row| collectNames.(row[1]) };
    if(desc.notNil) {
      #[enabled, bypass, blend, mute, lowBypass, midBypass, highBypass, compressorBypass, limiterEnabled, eqBypass, infraHpfEnabled, sideHpfEnabled, clipperEnabled].do { |field|
        if(desc.controlDict.includesKey(field)) { names.add(field.asString) }
      }
    };
    names = names.asArray;
    if(names.notEmpty) {
      pending = pending + 1;
      responders.add(OSCFunc({ |reply|
        var pairs = reply.drop(2).clump(2);
        if(pairs.collect { |p| p[0].asString } == names) {
          values.add([id, pairs.collect { |p| [p[0].asString, if(p[1].isNumber) { p[1] } { p[1].asString }] }]);
          pending = pending - 1;
          if(pending == 0) { cond.test = true; cond.signal }
        }
      }, '/n_set', ~mxServer.addr, argTemplate:[id]));
      messages.add(['/s_get', id] ++ names)
    }
  };
  if(pending > 0) {
    messages.do { |m| ~mxServer.sendMsg(*m) };
    SystemClock.sched(5, {cond.test = true; cond.signal; nil});
    cond.wait;
    if(pending > 0) { Error("Ports audio non confirmés").throw }
  };
  identify.(~mxSourcesGroup, "group", "sources", "");
  identify.(~mxOutputGroup, "group", "outputs", "");
  identify.(~mxBenchGroup, "group", "benches", "");
  ~mxSources.keysValuesDo { |key, src|
    identify.(src[\group], "source", key, "");
    src[\nodes].keysValuesDo { |stage,node| identify.(node, "source", key, stage) }
  };
  ~mxOutputs.keysValuesDo { |key, out|
    identify.(out[\reader], "output", key, "reader");
    out[\nodes].keysValuesDo { |stage,node| identify.(node, "output", key, stage) };
    identify.(out[\writer], "output", key, "writer")
  };
  (~mxVstSlots ? Dictionary.new).keysValuesDo { |key, slot|
    identify.(slot[\fx], "source", slot[\sourceId], "vst", key);
    identify.(slot[\selector], "source", slot[\sourceId], "vstReturn", key)
  };
  File.use(${JSON.stringify(filename.replaceAll('\\', '/'))}, "w", { |file|
    file.write([ports.asArray, values.asArray, ids.asArray].asCompileString)
  })
} { responders.do(_.free) };
"ok"`;
    if ((await query(code)) !== 'ok') throw new Error('Description des ports non confirmée');
    const [ports, values, identities] = JSON.parse(await fs.readFile(filename, 'utf8'));
    return {
      definitions: new Map(
        ports.map(([name, list]) => [
          name,
          list.map(([direction, address, width, type]) => ({ direction, address, width, type })),
        ]),
      ),
      controls: new Map(values.map(([id, pairs]) => [id, Object.fromEntries(pairs)])),
      identities,
    };
  } finally {
    await fs.rm(dir, { recursive: true, force: true });
  }
}
