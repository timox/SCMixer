import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import vm from 'node:vm';

const read = path => readFileSync(new URL(path,import.meta.url),'utf8');
const project = vm.runInNewContext(read('../qml/panels/GraphLayout.js').replace('.pragma library','')+';project');
const metrics = {padding:12,rowGap:14,railGap:60,badge:12,nodeWidth:66,nodeHeight:34,detailWidth:164,titleWidth:180,
  viewportWidth:920,groupIdWidth:()=>75,nodePortsWidth:()=>125,
  groupTextWidth:g=>String(g.nodeId).length*6+60,busTextWidth:()=>75,rangeTextWidth:()=>40,countTextWidth:()=>85};
const fixture = JSON.parse(read('./fixtures/signal-topology.json'));
function layout(topology,level=1,folded={}) {
  const saved=JSON.stringify(topology);
  const scene=project(topology,level,folded,metrics);
  assert.equal(JSON.stringify(topology),saved);
  return scene;
}
function segments(stroke) {
  return stroke.points.slice(1).map((p,i)=>[stroke.points[i],p]);
}
function assertRails(scene) {
  for (const stroke of scene.strokes) {
    for (const [[x,y],[xx,yy]] of segments(stroke)) {
      assert.ok([x,y,xx,yy].every(Number.isInteger));
      assert.ok(x===xx || y===yy,'non-orthogonal '+stroke.path);
      if (stroke.role==='reader' && y===yy) {
        for (const trunk of scene.strokes.filter(t=>t.role==='trunk' && t.bus!==stroke.bus)) {
          const [[tx,ty],[,end]]=trunk.points;
          assert.ok(!(tx>Math.min(x,xx) && tx<Math.max(x,xx) && y>ty && y<end),
            'return '+stroke.bus+' crosses '+trunk.bus);
        }
      }
      for (const t of scene.tiles) {
        const enters = x===xx
          ? x>t.x+1 && x<t.x+t.w-1 && Math.min(y,yy)<t.y+t.h-1 && Math.max(y,yy)>t.y+1
          : y>t.y+1 && y<t.y+t.h-1 && Math.min(x,xx)<t.x+t.w-1 && Math.max(x,xx)>t.x+1;
        assert.ok(!enters, 'stroke '+stroke.role+' '+stroke.path+' intersects '+t.id);
      }
    }
  }
  for(const frame of scene.frames.filter(f=>!f.root)) {
    const parent=scene.frames.find(f=>f.id===frame.group.parent);
    assert.ok(parent && frame.x>=parent.x && frame.y>=parent.y && frame.x+frame.w<=parent.x+parent.w
       && frame.y+frame.h<=parent.y+parent.h,'uncontained group '+frame.id);
  }
}
function topology(groupCount,sharedCount,depth) {
  const groups=[{id:'root',nodeId:0,parent:null,children:[]}], nodes=[], buses=[], edges=[];
  function group(parent,id) {
    const g={id,nodeId:groups.length,parent:parent.id,children:[]};
    parent.children.push(id); groups.push(g); return g;
  }
  function node(parent,id) {
    const n={id,nodeId:nodes.length+100,parent:parent.id,reads:[],writes:[],synthDef:'anonymous'};
    nodes.push(n); parent.children.push(id); return id;
  }
  let parent=groups[0];
  for(let i=1;i<depth;i++) parent=group(parent,'layer'+i);
  const writers=Array.from({length:groupCount},(_,i)=>node(group(parent,'src'+i),'a'+i));
  const destination=group(groups[0],'receivers');
  for(let i=0;i<sharedCount;i++) {
    const reader=node(destination,'r'+i), id='b'+i;
    buses.push({id,first:i*2,width:2,writers,readers:[reader]});
    for(const writer of writers) edges.push({from:writer,to:reader,bus:id,feedback:false});
  }
  group(groups[0],'empty');
  return {groups,nodes,buses,edges};
}
for(const {groups,sharedBuses,depth} of JSON.parse(read('./fixtures/graph-layout-cases.json'))) {
  test(groups+' sources, '+depth+' nested groups, '+sharedBuses+' shared rails',()=>{
    const snapshot=topology(groups,sharedBuses,depth);
    for(const level of [0,1,2]) {
      const scene=layout(snapshot,level);
      assert.equal(scene.strokes.filter(s=>s.role==='trunk').length,sharedBuses);
      assert.equal(scene.tiles.length,snapshot.nodes.length);
      assert.ok(scene.frames.some(f=>f.id==='empty' && f.h>0));
      assertRails(scene);
    }
  });
}
test('realistic fixture preserves source groups and ordered badges at overview',()=>{
  const scene=layout(fixture,0);
  for (const id of ['vlc','mixxx','firefoxwasapi','renoise910']) {
    assert.ok(scene.frames.find(f=>f.id===id).folded);
    assert.deepEqual(Array.from(scene.tiles.filter(t=>t.parent===id),t=>t.id),
      fixture.groups.find(g=>g.id===id).children);
    const card=scene.frames.find(f=>f.id===id);
    assert.ok(card.summaryCard);
    assert.ok(scene.labels.some(l=>l.y>card.y && l.y<card.y+card.h && l.x>card.x && l.x<card.x+card.w));
  }
  assertRails(scene);
  assert.ok(scene.frames.find(f=>f.id==='sources').organization);
  const outputs=scene.tiles.filter(t=>t.readerCard);
  assert.equal(outputs.length,2);
  assert.ok(outputs[0].y+outputs[0].h<outputs[1].y && outputs.every(t=>!t.compact && t.w>=metrics.detailWidth));
  for(const level of [1,2]) assertRails(layout(fixture,level,{firefoxwasapi:true,renoise910:true}));
});
test('every bus has a distinct selectable label, including hardware outputs and folded private buses',()=>{
  const expected=fixture.buses.map(b=>b.id).sort();
  for (const level of [0,1,2]) {
    for (const folds of [{}, {sources:true}, {outputs:true}, {session:true}]) {
      const {labels,tiles}=layout(fixture,level,folds);
      assert.deepEqual(Array.from(labels,l=>l.bus.id).sort(),expected);
      for (let i=0;i<labels.length;i++) {
        const a=labels[i];
        for (const b of labels.slice(i+1)) {
          assert.ok(Math.abs(a.y-b.y)>=metrics.padding+metrics.badge || a.x+a.width<=b.x || b.x+b.width<=a.x,
            'overlapping labels '+a.bus.id+' and '+b.bus.id);
        }
      }
      const output=fixture.groups.find(g=>g.id==='outputs');
      if (!folds.session) {
        const visible=tiles.filter(t=>t.parent===output.id);
        assert.deepEqual(Array.from(visible,t=>t.id),output.children);
        for(let i=1;i<visible.length;i++)
          assert.ok(visible[i].compact ? visible[i].x>visible[i-1].x : visible[i].y>visible[i-1].y);
      }
    }
  }
});
test('a bus skips a processor with unknown ports and stays outside wide output cards',()=>{
  const topology=structuredClone(fixture);
  const group=topology.groups.find(g=>g.id==='mixxx'), [from,,to]=group.children;
  const shared=topology.buses.find(b=>b.writers.includes(from) && b.readers.includes(to));
  topology.edges.push({from,to,bus:shared.id});
  const outputs=topology.groups.find(g=>g.id==='outputs');
  const reader=outputs.children[1], writer=outputs.children[0];
  topology.buses.push({id:'private-output', first:350, width:2, writers:[writer], readers:[reader]});
  topology.edges.push({from:writer,to:reader,bus:'private-output'});
  const sizes={...metrics, nodeDetailWidth:n=>n.id===reader ? 390 : 112};
  assertRails(project(topology,2,{},sizes));
});
test('new private bus in the next revision, two branches, no hints and a feedback edge',()=>{
  const before=structuredClone(fixture);
  const first=before.buses.find(b=>b.first===286), source=before.groups.find(g=>g.id==='vlc');
  before.buses=before.buses.filter(b=>b!==first);
  before.edges=before.edges.filter(e=>e.bus!==first.id);
  before.revision='before';
  assert.ok(!layout(before).labels.some(l=>l.bus.id===first.id));
  const after=structuredClone(fixture);
  after.revision='after';
  const main=after.buses.find(b=>b.first===272);
  const firstWriter=first.writers[0], firstReader=first.readers[0];
  const nextWriter='new-writer', nextReader='new-reader', second='new-bus';
  after.nodes.push({...after.nodes.find(n=>n.id===firstWriter),id:nextWriter,hints:{kind:'future'}},
    {...after.nodes.find(n=>n.id===firstReader),id:nextReader,hints:undefined});
  after.groups.find(g=>g.id===source.id).children.push(nextWriter,nextReader);
  after.buses.push({...first,id:second,first:300,writers:[nextWriter],readers:[nextReader]});
  main.readers.push(nextWriter,nextReader); main.writers.push(nextReader);
  after.edges.push({from:nextWriter,to:nextReader,bus:second},{from:nextReader,to:firstReader,bus:main.id,feedback:true});
  const scene=layout(after);
  const branches=scene.labels.filter(l=>l.branch);
  assert.ok(branches.some(l=>l.bus.id===first.id) && branches.some(l=>l.bus.id===second));
  assert.equal(new Set(branches.map(l=>l.y)).size,2);
  assert.ok(scene.strokes.some(s=>s.role==='feedback'));
  assert.ok(scene.strokes.some(s=>s.role==='return' && s.bus===second));
  assert.ok(scene.labels.some(l=>!l.bus.readers.length));
  assert.equal(scene.tiles.find(t=>t.id===nextWriter).node.hints.kind,'future');
  assertRails(scene);
});

test('sibling rows align published keys across omitted and unlabelled stages', () => {
  const groups = [{id:'root', children:['a','b']},
    {id:'a', parent:'root', children:['first','extra','last']},
    {id:'b', parent:'root', children:['one','two']}];
  const nodes = [
    {id:'first', parent:'a', hints:{alignKey:'A', alignLabel:'Début'}},
    {id:'extra', parent:'a'},
    {id:'last', parent:'a', hints:{alignKey:'B'}},
    {id:'one', parent:'b', hints:{alignKey:'A', kind:'unknown'}},
    {id:'two', parent:'b', hints:{alignKey:'B'}}];
  for (const level of [1,2]) {
    const scene = layout({groups,nodes}, level);
    const tile = id => scene.tiles.find(t=>t.id===id);
    assert.equal(tile('first').x, tile('one').x);
    assert.equal(tile('last').x, tile('two').x);
    assert.ok(tile('extra').x + tile('extra').w < tile('last').x);
    assert.equal(tile('one').columnLabel, '');
    assert.equal(tile('first').columnLabel, 'Début');
  }
  groups[2].children.reverse();
  const scene = layout({groups,nodes});
  assert.ok(scene.tiles.find(t=>t.id==='two').x < scene.tiles.find(t=>t.id==='one').x);
});

test('overview distributes surplus height between source cards while keeping the rails connected', () => {
  const natural = layout(fixture, 0);
  const height = natural.height + 300;
  const expanded = project(fixture, 0, {}, {...metrics, viewportHeight:height});
  const cards = diagram => diagram.frames.filter(frame => frame.summaryCard);
  assert.equal(cards(natural).length, 4);
  assert.ok(cards(expanded)[3].y >= cards(natural)[3].y + 290);
  assert.ok(expanded.height <= height && expanded.height >= height - 3);
  assertRails(expanded);
  assert.equal(project(fixture, 0, {}, {...metrics, viewportHeight:200}).height, natural.height);
});
