// Modèle de la carte des couloirs (desktop/qml/panels/LaneMap.js) : groupes, sous-groupes, nœuds,
// liens, mise à jour ciblée par couloir et disposition. Le module QML est chargé sans Qt.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

const source = await readFile(new URL('../qml/panels/LaneMap.js', import.meta.url), 'utf8');
const exported = ['hiddenKey', 'isHidden', 'nodeKind', 'rootId', 'mergeLane', 'removeLane', 'relatedLanes', 'describe',
    'describeGroup', 'update', 'matches', 'counts', 'layoutGroup', 'groupLinks', 'layoutMap', 'sendLinks', 'route', 'fitZoom'];
const Map_ = new Function(source.replace(/^\.pragma library\s*/, '') + '\nreturn {' + exported.join(',') + '}')();

const metrics = {nodeWidth: 200, nodeHeight: 132, nodeHeaderHeight: 34, pillWidth: 112, pillHeight: 24, outputWidth: 132,
    outputHeight: 48, nodeGap: 24, rowGap: 40, bandGap: 24, bandPadding: 12, bandTabHeight: 20, handleSpacing: 18, handleInset: 14,
    linkRadius: 6, linkStub: 12, groupWidth: 300, groupGap: 16, columnGap: 16, sideGap: 48, groupHeaderHeight: 34, miniHeight: 20,
    miniPerRow: 12, groupPadding: 12, summaryHeight: 40, viewWidth: 1400, viewHeight: 800, maxColumns: 3};

const step = (id, extra = {}) => ({id, type: 'processing', stage: id, bypass: false, ...extra});
const source_ = (id, steps = [step(id + '-in'), step(id + '-mix')], extra = {}) =>
    ({id, kind: 'source', name: id, revision: 1, steps, destinations: [{kind: 'lane', laneId: 'master'}], ...extra});
const master = (steps = [step('m-eq')]) => ({id: 'master', kind: 'output', name: 'Master', revision: 1, steps,
    destinations: [{kind: 'physical', firstChannel: 1, width: 2}]});
const band = (id, parent, extra = {}) => ({id, kind: 'band', parentLaneId: parent, revision: 1, steps: [], destinations: [], ...extra});
function split(owner, count, bandSteps = {}) {
    const bands = Array.from({length: count}, (_, i) => ({laneId: owner + '-b' + (i + 1), fromHz: i * 100, toHz: (i + 1) * 100}));
    const lanes = bands.map((b) => band(b.laneId, owner, {steps: bandSteps[b.laneId] || []}));
    return {steps: [{id: owner + '-split', type: 'splitter', bands}, {id: owner + '-sum', type: 'sum', splitterId: owner + '-split'}], lanes};
}

test('une source sans traitement ajouté : chaîne simple vers la sortie', () => {
    const model = Map_.describe([source_('a'), master()]);
    assert.deepEqual(model.order, ['a', 'master']);
    const g = model.groups.a;
    assert.deepEqual(g.nodes.map((n) => n.kind), ['treatment', 'treatment', 'output']);
    assert.deepEqual(g.edges.map((e) => [e.source, e.target, e.kind]),
        [['a', 'a-in', 'chain'], ['a-in', 'a-mix', 'chain'], ['a-mix', 'a#out', 'chain']]);
    assert.equal(g.treatments, 0);
    assert.deepEqual(model.groups.master.senders, ['a']);
});

test('deux et trois bandes : sous-groupes, poignées numérotées, somme', () => {
    for (const count of [2, 3]) {
        const s = split('a', count, {'a-b1': [step('eq1')]});
        const model = Map_.describe([source_('a', [step('in'), ...s.steps, step('mix')]), ...s.lanes, master()]);
        const g = model.groups.a;
        assert.equal(g.bands.length, count);
        assert.deepEqual(g.bands.map((b) => b.number), Array.from({length: count}, (_, i) => i + 1));
        assert.equal(g.bands[0].role, 'bandLow');
        assert.equal(g.bands.at(-1).role, 'bandHigh');
        const splitter = g.nodes.find((n) => n.kind === 'splitter');
        assert.deepEqual(splitter.bandHandles.map((h) => h.handle), g.bands.map((b) => 'band-' + b.number));
        const sum = g.nodes.find((n) => n.kind === 'sum');
        assert.equal(sum.bandHandles.length, count);
        // Bande 1 : répartiteur → eq1 → somme ; les autres : répartiteur → somme directement.
        assert.ok(g.edges.some((e) => e.source === 'a-split' && e.sourceHandle === 'band-1' && e.target === 'eq1'));
        assert.ok(g.edges.some((e) => e.source === 'eq1' && e.target === 'a-sum' && e.targetHandle === 'band-1'));
        assert.ok(g.edges.some((e) => e.source === 'a-split' && e.sourceHandle === 'band-2' && e.target === 'a-sum' && e.targetHandle === 'band-2'));
        assert.equal(g.nodes.find((n) => n.id === 'eq1').band, 'a-b1');
        assert.deepEqual(g.mini.map((i) => i.text).slice(1, 3 + count), ['⑂ ' + count, ...Array.from({length: count}, (_, i) => String(i + 1)), 'Σ']);
    }
});

test('redécoupage de niveau 2 : la sous-bande garde la couleur de la bande parente', () => {
    const outer = split('a', 2);
    const inner = split('a-b1', 2);
    outer.lanes[0].steps = inner.steps;
    const lanes = [source_('a', outer.steps), ...outer.lanes, ...inner.lanes, master()];
    const g = Map_.describe(lanes).groups.a;
    assert.equal(g.bands.length, 4);
    assert.equal(Map_.rootId(lanes, 'a-b1-b2'), 'a');
    assert.ok(g.edges.some((e) => e.source === 'a-b1-sum' && e.target === 'a-sum' && e.targetHandle === 'band-1'));
});

test('sélecteur A/B et couloir de bus', () => {
    const bus = {id: 'bus', kind: 'bus', name: 'Bus voix', revision: 1, steps: [{id: 'sel', type: 'selector'}],
        destinations: [{kind: 'lane', laneId: 'master'}]};
    const a = source_('a', [step('in')], {destinations: [{kind: 'lane', laneId: 'bus'}]});
    const model = Map_.describe([master(), bus, a]);
    assert.deepEqual(model.order, ['a', 'bus', 'master']);
    assert.equal(model.groups.bus.nodes[0].kind, 'selector');
    assert.deepEqual(model.groups.bus.senders, ['a']);
    assert.equal(model.groups.bus.treatments, 1);
});

test('contourné et masqué sont deux états distincts', () => {
    const lane = source_('a', [step('in'), step('hp', {bypass: true, canBypass: true}), step('mix')]);
    const shown = Map_.describe([lane, master()]).groups.a;
    assert.equal(shown.nodes[1].kind, 'bypassed');
    assert.equal(shown.nodes[1].hidden, false);
    assert.deepEqual(shown.edges.slice(1, 3).map((e) => e.kind), ['bypass', 'bypass']);
    const hidden = {[Map_.hiddenKey('a', 'hp')]: true};
    const masked = Map_.describe([lane, master()], {hidden}).groups.a;
    assert.deepEqual(masked.nodes.map((n) => n.id), ['in', 'mix', 'a#out']);
    assert.equal(masked.hiddenCount, 1);
    assert.deepEqual(masked.edges.map((e) => [e.source, e.target, e.kind]).slice(1),
        [['in', 'mix', 'bypass'], ['mix', 'a#out', 'chain']]);
    assert.ok(!masked.mini.some((i) => i.step === 'hp'));
    // L'étape redevenue active réapparaît : le masquage n'est effectif que sur une étape contournée.
    const active = Object.assign({}, lane, {steps: [step('in'), step('hp', {bypass: false}), step('mix')]});
    const back = Map_.describe([active, master()], {hidden}).groups.a;
    assert.equal(back.hiddenCount, 0);
    assert.equal(back.nodes[1].kind, 'treatment');
    // « Afficher les étapes masquées » les montre en gélule.
    const revealed = Map_.describe([lane, master()], {hidden, showHidden: true}).groups.a;
    assert.equal(revealed.nodes[1].kind, 'bypassed');
    assert.equal(revealed.nodes[1].hidden, true);
    assert.equal(revealed.nodes[1].bypassed, true);
});

test('mise à jour ciblée : révision connue ignorée, autres groupes intacts', () => {
    const lanes = [source_('a'), source_('b'), master()];
    const model = Map_.describe(lanes);
    const same = Map_.mergeLane(lanes, lanes[0]);
    assert.equal(same.changed, false);
    const older = Map_.mergeLane(lanes, Object.assign({}, lanes[0], {revision: 0, name: 'x'}));
    assert.equal(older.changed, false);
    const renamed = Map_.mergeLane(lanes, Object.assign({}, lanes[0], {revision: 2, steps: [step('a-in')]}));
    assert.equal(renamed.changed, true);
    assert.equal(renamed.root, 'a');
    const next = Map_.update(model, renamed.lanes, [renamed.root]);
    assert.ok(next.touched.includes('a'));
    assert.ok(!next.touched.includes('b'));
    assert.equal(next.model.groups.b, model.groups.b);
    assert.equal(next.model.order, model.order);
    assert.equal(next.model.groups.a.nodes.length, 2);
});

test('suppression d’un couloir de bande : son sous-groupe disparaît', () => {
    const s = split('a', 3);
    let lanes = [source_('a', s.steps), ...s.lanes, master()];
    const model = Map_.describe(lanes);
    const shortened = Object.assign({}, lanes[0], {revision: 2, steps: [s.steps[0], s.steps[1]].map((x) => x.type === 'splitter'
        ? Object.assign({}, x, {bands: x.bands.slice(0, 2)}) : x)});
    lanes = Map_.removeLane(lanes, 'a-b3').lanes;
    const merged = Map_.mergeLane(lanes, shortened);
    const next = Map_.update(model, merged.lanes, [merged.root]);
    assert.equal(next.model.groups.a.bands.length, 2);
    assert.ok(!next.model.groups.a.bands.some((b) => b.id === 'a-b3'));
});

test('un nouveau couloir de bus se range avec les bus, une destination changée fait relire la cible', () => {
    const lanes = [source_('a'), master()];
    const bus = {id: 'bus', kind: 'bus', name: 'Bus', revision: 1, steps: [], destinations: [{kind: 'lane', laneId: 'master'}]};
    const merged = Map_.mergeLane(lanes, bus);
    assert.deepEqual(merged.lanes.map((l) => l.id), ['a', 'bus', 'master']);
    const moved = Object.assign({}, lanes[0], {revision: 2, destinations: [{kind: 'lane', laneId: 'bus'}]});
    assert.deepEqual(Map_.relatedLanes(lanes[0], moved).sort(), ['bus', 'master']);
    assert.deepEqual(Map_.relatedLanes(lanes[0], Object.assign({}, lanes[0], {revision: 2})), []);
});

test('30 sources : filtres, disposition en trois colonnes et colonne de droite', () => {
    const lanes = Array.from({length: 30}, (_, i) => source_('s' + i, i % 3 ? [step('s' + i + '-in')]
        : [step('s' + i + '-in'), step('s' + i + '-vst', {type: 'vst3', canRemove: true})], {mute: i === 4, solo: i === 7}));
    lanes.push({id: 'bus', kind: 'bus', name: 'Bus voix', revision: 1, steps: [], destinations: [{kind: 'lane', laneId: 'master'}]});
    lanes.push(master(), {id: 'cue', kind: 'output', name: 'Cue', revision: 1, steps: [], destinations: []});
    const model = Map_.describe(lanes);
    assert.deepEqual(Map_.counts(model), {all: 33, treatments: 10, monitor: 2});
    assert.equal(model.order.filter((id) => Map_.matches(model.groups[id], 'treatments', '')).length, 10);
    assert.deepEqual(model.order.filter((id) => Map_.matches(model.groups[id], 'all', 's2')), ['s2', 's20', 's21', 's22', 's23', 's24', 's25', 's26', 's27', 's28', 's29']);
    assert.equal(model.groups.master.senders.length, 31, '30 sources et le bus');
    const layout = Map_.layoutMap(model, {}, metrics);
    assert.equal(layout.boxes.s0.y, layout.boxes.s1.y);
    assert.equal(layout.boxes.s3.x, layout.boxes.s0.x);
    assert.ok(layout.boxes.s3.y > layout.boxes.s0.y);
    assert.ok(layout.boxes.bus.x > layout.boxes.s2.x + metrics.groupWidth);
    assert.ok(layout.boxes.master.y > layout.boxes.bus.y);
    // Envois : seulement ceux du groupe désigné.
    assert.equal(Map_.sendLinks(model, layout, 's1', metrics).length, 1);
    assert.equal(Map_.sendLinks(model, layout, 'master', metrics).length, 31);
});

test('groupe ouvert : passage à la ligne, sous-groupes sous le répartiteur, somme en dessous', () => {
    const s = split('m', 2, {'m-b1': [step('lo')], 'm-b2': [step('hi')]});
    const steps = [step('a'), step('b', {bypass: true}), step('c'), ...s.steps, step('d'), step('e'), step('f'), step('g')];
    const lanes = [Object.assign(master(steps)), ...s.lanes];
    const model = Map_.describe(lanes);
    const layout = Map_.layoutMap(model, {expanded: {master: true}}, metrics);
    const body = layout.bodies.master;
    const p = body.positions;
    assert.ok(p.b.h < p.a.h, 'la gélule est plus basse qu’une carte');
    assert.ok(p['m-split'].y === p.a.y);
    assert.ok(body.frames['m-b1'].y > p['m-split'].y + p['m-split'].h);
    assert.equal(body.frames['m-b1'].y, body.frames['m-b2'].y);
    assert.ok(body.frames['m-b2'].x > body.frames['m-b1'].x);
    assert.ok(p['m-sum'].y > body.frames['m-b1'].y + body.frames['m-b1'].h);
    assert.ok(p.lo.y > body.frames['m-b1'].y && p.lo.x >= body.frames['m-b1'].x);
    const rows = new Set(Object.values(p).map((b) => b.y));
    assert.ok(rows.size >= 4, 'la chaîne passe à la ligne');
    const links = Map_.groupLinks(model.groups.master, body, metrics, {x: 0, y: 0, side: 'right'});
    assert.ok(links.every((l) => l.path.startsWith('M ')));
    assert.ok(links.find((l) => l.sourceHandle === 'band-2').path.includes('Q'), 'coudes arrondis');
});

test('ajuster le zoom', () => {
    assert.equal(Map_.fitZoom(2000, 1000, 1000, 1000, 0.3, 1.8), 0.5);
    assert.equal(Map_.fitZoom(10000, 1000, 1000, 1000, 0.3, 1.8), 0.3);
    assert.equal(Map_.fitZoom(100, 100, 1000, 1000, 0.3, 1.8), 1.8);
});
