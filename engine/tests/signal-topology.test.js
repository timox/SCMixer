import test from 'node:test';
import assert from 'node:assert/strict';
import {projectTopology} from '../src/contract/signal-topology.js';

test('ordre physique, remplacement, somme et recouvrement mono/stéréo sans indices graphiques', () => {
  const tree = {rootId:0, nodes:['a','b','c','d','e'].map((synthDef, order) => ({
    nodeId:100+order, parentId:0, order, kind:'synth', synthDef, controls:{input:7},
  }))};
  const port = (direction,address,width,type) => ({direction,address,width,type});
  const defs = new Map([
    ['a',[port('writes',6,2,'Out')]], ['b',[port('writes',6,2,'ReplaceOut')]],
    ['c',[port('writes',7,1,'Out')]], ['d',[port('reads','input',1,'In')]],
    ['e',[port('reads','unresolved',1,'In')]],
  ]);
  const result = projectTopology(tree,defs,new Map(),8);
  assert.deepEqual(result.buses.map(b => [b.first,b.width,b.hardwareOutput]), [[6,1,true],[7,1,true]]);
  assert.deepEqual(result.edges.map(e => e.from), [result.nodes[1].id,result.nodes[2].id]);
  assert.equal(result.orphans[0].reason,'unresolved-port');
  const restarted = {...tree,nodes:tree.nodes.map(n => ({...n,nodeId:n.nodeId+400}))};
  assert.deepEqual(projectTopology(restarted,defs,new Map(),8).edges,result.edges);
});
import {writeFileSync} from 'node:fs';
import {startHarness} from './helpers/api-harness.js';

test('route de topologie : relevé cohérent, lecture sans mutation, arbre changeant écarté', async t => {
  let stale = false, reads = 0;
  const h = await startHarness({lang:{reply(code) {
    if (code.includes("'/g_queryTree'")) {
      reads++;
      return JSON.stringify([0,0,1,stale && reads % 2 === 0 ? 105 : 104,-1,'test_routes']);
    }
    const filename = /File\.use\("(.*?)", "w"/.exec(code)?.[1];
    if (filename) {
      writeFileSync(filename,JSON.stringify([[['test_routes',[['reads','bus',2,'In'],['writes',0,2,'Out']]]],
        [[104,[['bus',16]]]], [[104,'source','id','vstReturn','instance']]]));
      return 'ok';
    }
  }}});
  t.after(() => h.close());
  const before = h.engine.session();
  const first = await h.call('GET','/api/signal-topology');
  assert.equal(first.status,200);
  assert.equal(first.body.status,'running');
  assert.equal(first.body.nodes[0].reads[0].first,16);
  assert.equal(first.body.nodes[0].hints.kind,'selector');
  assert.deepEqual(first.body.nodes[0].hints.settingsLink,
    {scope:'insert', target:'id', stage:'vstReturn', instanceId:'instance'});
  assert.equal(first.body.buses[0].hardwareOutput,true);
  const second = await h.call('GET','/api/signal-topology');
  assert.equal(second.body.revision,first.body.revision);
  stale = true;
  const changed = await h.call('GET','/api/signal-topology');
  assert.equal(changed.body.status,'stale');
  assert.deepEqual(changed.body.nodes,[]);
  assert.deepEqual(h.engine.session(),before);
});
test('graphe sans indice : groupes vides, dérivations, sommes sans lecteur et retour temporel', () => {
  const group = {kind:'group', nodeId:1, parentId:0, order:0};
  const synth = (nodeId, reads, writes) => ({
    kind:'synth', nodeId, parentId:1, order:nodeId, synthDef:'arbitrary', controls:{reads,writes},
  });
  const tree = {rootId:0,nodes:[group,synth(2,20,30),synth(3,30,40),synth(4,30,50),
    synth(5,40,20),synth(6,50,20),{...group,nodeId:7,order:7}]};
  const defs = new Map([['arbitrary', [
    {direction:'reads',address:'reads',width:1,type:'InFeedback'},
    {direction:'writes',address:'writes',width:1,type:'Out'},
  ]]]);
  const result = projectTopology(tree,defs,new Map(),8);
  assert.deepEqual(result.groups.at(-1).children,[]);
  assert.equal(result.buses.find(b => b.first === 30).readers.length,2);
  assert.equal(result.buses.find(b => b.first === 20).writers.length,2);
  assert.equal(result.edges.filter(e => e.feedback).length,2);
  tree.nodes.push(synth(8,20,999));
  assert.deepEqual(projectTopology(tree,defs,new Map(),8).buses.at(-1).readers,[]);
});
