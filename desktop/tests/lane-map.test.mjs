// Modèle des cartes de couloir (desktop/qml/panels/LaneMap.js, design system Couloirs § 9.2, 9.3 et § 10) :
// une carte commune, renvois, étapes contournées cachées par défaut, disposition libre indépendante
// du zoom, points d'insertion, enchaînements. Le module QML est chargé sans Qt.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

const source = await readFile(new URL('../qml/panels/LaneMap.js', import.meta.url), 'utf8');
const exported = ['hiddenKey', 'isHidden', 'isFixed', 'nodeKind', 'rootId', 'mergeLane', 'removeLane', 'relatedLanes', 'targetsChanged', 'keepReread',
    'sameOffer', 'describeGroup', 'blockLayout', 'route', 'fitZoom', 'laneMap', 'mapLayout', 'mapLinks', 'insertionChoices', 'insertionLinks',
    'stepCounts', 'sessionLayout', 'sessionLinks', 'sessionOrder', 'isIo', 'isAbsent', 'linkSides', 'snapPort'];
const Map_ = new Function(source.replace(/^\.pragma library\s*/, '') + '\nreturn {' + exported.join(',') + '}')();

const metrics = {nodeWidth: 200, nodeHeight: 132, nodeHeaderHeight: 34, pillWidth: 112, pillHeight: 24, outputWidth: 168,
    outputHeight: 52, ioGap: 12, nodeGap: 24, rowGap: 40, bandGap: 24, bandPadding: 12, bandTabHeight: 20, handleSpacing: 18,
    handleInset: 14, linkRadius: 6, linkStub: 12};

const step = (id, extra = {}) => ({id, type: 'processing', stage: id, bypass: false, ...extra});
const fixedOff = (id) => step(id, {bypass: true, canBypass: true});
const source_ = (id, steps = [step(id + '-in'), step(id + '-mix')], extra = {}) =>
    ({id, kind: 'source', name: id, revision: 1, steps, destinations: [{kind: 'lane', laneId: 'master'}], ...extra});
const master = (steps = [step('m-eq')]) => ({id: 'master', kind: 'output', outputId: 'master', name: 'Master', revision: 1, steps,
    destinations: [{kind: 'physical', firstChannel: 1, width: 2}]});
const band = (id, parent, extra = {}) => ({id, kind: 'band', parentLaneId: parent, revision: 1, steps: [], destinations: [], ...extra});
function split(owner, count, bandSteps = {}) {
    const bands = Array.from({length: count}, (_, i) => ({laneId: owner + '-b' + (i + 1), fromHz: i * 100, toHz: (i + 1) * 100}));
    const lanes = bands.map((b) => band(b.laneId, owner, {steps: bandSteps[b.laneId] || []}));
    return {steps: [{id: owner + '-split', type: 'splitter', bands}, {id: owner + '-sum', type: 'sum', splitterId: owner + '-split'}], lanes};
}
// Source comme dans le moteur : 9 étapes fixes, Entrée, Égaliseur et Mix actifs, les autres contournées.
const engineSource = (id, extra = []) => source_(id, [step(id + '-input'), fixedOff(id + '-smoothing'), fixedOff(id + '-inputCompressor'),
    step(id + '-eq'), ...extra, fixedOff(id + '-hp'), fixedOff(id + '-lp'), fixedOff(id + '-pitch'), fixedOff(id + '-bandCompressor'), step(id + '-mix')]);
const defaults = {hideBypassedFixed: true};

test('une carte commune : la source à gauche, les envois à droite', () => {
    const map = Map_.laneMap([source_('a'), master()], 'a', {});
    assert.deepEqual(map.inputs.map((n) => n.kind), ['source']);
    assert.deepEqual(map.outputs.map((n) => [n.kind, n.target]), [['send', 'master']]);
    assert.deepEqual(map.edges.map((e) => [e.source, e.target, e.kind]),
        [['a-in', 'a-mix', 'chain'], ['a#src', 'a-in', 'chain'], ['a-mix', 'a#to#master', 'chain']]);
    assert.equal(Map_.laneMap([source_('a'), master()], 'zz', {}), null);
});

test('un couloir neuf montre ce qui traite le signal : les étapes fixes contournées sont cachées', () => {
    const lanes = [engineSource('k'), master()];
    const shown = Map_.laneMap(lanes, 'k', defaults);
    assert.deepEqual(shown.nodes.filter((n) => !Map_.isIo(n)).map((n) => n.id), ['k-input', 'k-eq', 'k-mix']);
    assert.equal(shown.hiddenCount, 6);
    const links = shown.edges.filter((e) => e.skipped.length);
    assert.deepEqual(links.map((e) => [e.source, e.target, e.skipped.length]), [['k-input', 'k-eq', 2], ['k-eq', 'k-mix', 4]]);
    // Option décochée : toutes les étapes reviennent, en gélule.
    const all = Map_.laneMap(lanes, 'k', {});
    assert.equal(all.nodes.filter((n) => n.kind === 'bypassed').length, 6);
    // Une étape ajoutée par l'utilisateur n'est pas cachée par défaut, même contournée.
    const custom = Map_.laneMap([engineSource('k', [step('k-comp', {custom: true, bypass: true})]), master()], 'k', defaults);
    assert.equal(custom.nodes.find((n) => n.id === 'k-comp').kind, 'bypassed');
});

test('contourné et masqué restent distincts : montrer, masquer, réapparaître', () => {
    const lanes = [engineSource('k'), master()];
    const shownHp = Map_.laneMap(lanes, 'k', {...defaults, shown: {[Map_.hiddenKey('k', 'k-hp')]: true}});
    assert.equal(shownHp.nodes.find((n) => n.id === 'k-hp').kind, 'bypassed');
    assert.equal(shownHp.hiddenCount, 5);
    const hiddenEq = Map_.laneMap(lanes, 'k', {...defaults, hidden: {[Map_.hiddenKey('k', 'k-eq')]: true}});
    assert.ok(hiddenEq.nodes.some((n) => n.id === 'k-eq'), 'une étape active ne se cache jamais');
    assert.equal(Map_.isHidden({}, 'k', step('x', {bypass: false}), defaults), false);
    assert.equal(Map_.isFixed(step('x')), true);
    assert.equal(Map_.isFixed(step('x', {custom: true})), false);
    assert.equal(Map_.isFixed({id: 's', type: 'splitter'}), false);
    // « Afficher les étapes cachées » les montre en gélule, marquées comme cachées.
    const revealed = Map_.laneMap(lanes, 'k', {...defaults, showHidden: true});
    assert.equal(revealed.nodes.filter((n) => n.hidden).length, 6);
});

test('bus : les couloirs qui arrivent sont des renvois nommés, un bus vide relie arrivées et envoi', () => {
    const bus = {id: 'bus', kind: 'bus', name: 'Bus batterie', revision: 1, steps: [], destinations: [{kind: 'lane', laneId: 'master'}]};
    const lanes = [source_('a', undefined, {destinations: [{kind: 'lane', laneId: 'bus'}]}),
        source_('b', undefined, {destinations: [{kind: 'lane', laneId: 'bus', mute: true}]}), bus, master()];
    const map = Map_.laneMap(lanes, 'bus', defaults);
    assert.deepEqual(map.inputs.map((n) => [n.kind, n.lane, n.mute]), [['arrival', 'a', false], ['arrival', 'b', true]]);
    assert.deepEqual(map.edges.map((e) => [e.source, e.target, e.kind]), [['bus#from#a', 'bus#to#master', 'chain'], ['bus#from#b', 'bus#to#master', 'mute']]);
    const links = Map_.mapLinks(map, Map_.mapLayout(map, metrics), metrics);
    assert.equal(Map_.insertionLinks(map, links).length, 1, 'un seul point d’insertion pour le bus vide');
    const out = Map_.laneMap(lanes, 'master', defaults);
    assert.deepEqual(out.inputs.map((n) => [n.lane, n.senderKind]), [['bus', 'bus']]);
    assert.deepEqual(out.outputs.map((n) => n.kind), ['physical']);
});

test('disposition : de gauche à droite, indépendante de la fenêtre, positions enregistrées', () => {
    const lanes = [engineSource('k'), master()];
    const map = Map_.laneMap(lanes, 'k', defaults);
    const layout = Map_.mapLayout(map, metrics);
    const p = layout.positions;
    assert.equal(p['k#src'].x, 0);
    assert.ok(p['k-input'].x > p['k#src'].x + metrics.outputWidth);
    assert.ok(p['k-eq'].x > p['k-input'].x && p['k-mix'].x > p['k-eq'].x);
    assert.equal(p['k-input'].y, p['k-mix'].y, 'pas de retour à la ligne');
    assert.ok(p['k#to#master'].x > p['k-mix'].x + metrics.nodeWidth);
    // Une position enregistrée remplace la position par défaut et suit un lanes.changed.
    const moved = Map_.mapLayout(map, metrics, {'k-eq': {x: 900, y: 400}});
    assert.deepEqual([moved.positions['k-eq'].x, moved.positions['k-eq'].y], [900, 400]);
    const again = Map_.mapLayout(Map_.laneMap([Object.assign({}, lanes[0], {revision: 2}), master()], 'k', defaults), metrics, {'k-eq': {x: 900, y: 400}});
    assert.equal(again.positions['k-eq'].x, 900);
    assert.ok(moved.height >= 400 + metrics.nodeHeight);
    // Rien au-dessus ni à gauche de l'origine.
    const clamped = Map_.mapLayout(map, metrics, {'k-eq': {x: -50, y: -20}});
    assert.deepEqual([clamped.positions['k-eq'].x, clamped.positions['k-eq'].y], [0, 0]);
});

test('points d’attache selon la position des blocs ; rangement automatique sur une rangée', () => {
    const box = (x, y) => ({x, y, w: 200, h: 132});
    assert.deepEqual(Map_.linkSides(box(0, 0), box(300, 0), metrics), ['right', 'left']);
    assert.deepEqual(Map_.linkSides(box(0, 0), box(0, 300), metrics), ['bottom', 'top']);
    assert.deepEqual(Map_.linkSides(box(0, 300), box(0, 0), metrics), ['top', 'bottom']);
    assert.deepEqual(Map_.linkSides(box(400, 0), box(0, 10), metrics), ['left', 'right']);
    assert.deepEqual(Map_.linkSides(box(0, 0), box(50, 50), metrics), ['right', 'left'], 'blocs qui se chevauchent : par défaut');

    const lanes = [engineSource('k'), master()];
    const map = Map_.laneMap(lanes, 'k', defaults);
    // Bloc déplacé sous le précédent : le lien descend du bas vers le haut, sans détour.
    const layout = Map_.mapLayout(map, metrics);
    const p = layout.positions['k-input'];
    const below = Map_.mapLayout(map, metrics, {'k-eq': {x: p.x, y: p.y + 400}});
    const link = Map_.mapLinks(map, below, metrics).find((l) => l.source === 'k-input' && l.target === 'k-eq');
    assert.equal(link.from.side, 'bottom');
    assert.equal(link.to.side, 'top');
    assert.equal(link.to.y, below.positions['k-eq'].y);
    // « Ranger automatiquement » : la disposition par défaut, la chaîne sur une seule rangée, liens droits.
    const arranged = Map_.mapLayout(map, metrics, {});
    for (const id in layout.positions) assert.deepEqual([arranged.positions[id].x, arranged.positions[id].y], [layout.positions[id].x, layout.positions[id].y], id);
    const chain = map.nodes.filter((n) => !Map_.isIo(n)).map((n) => arranged.positions[n.id].y);
    assert.equal(new Set(chain).size, 1);
    assert.ok(Map_.mapLinks(map, arranged, metrics).every((l) => l.from.y === l.to.y && !l.path.includes('Q')));
});

test('points d’attache : poignées de bande automatiques et côtés choisis à la main', () => {
    const s = split('m', 3, {'m-b1': [step('lo')]});
    const lanes = [master([step('m-eq'), ...s.steps, step('m-vol')]), ...s.lanes];
    const map = Map_.laneMap(lanes, 'master', defaults);
    const layout = Map_.mapLayout(map, metrics);
    const links = Map_.mapLinks(map, layout, metrics);
    // Barres : chaque bande quitte le répartiteur par sa droite et rejoint la somme par sa gauche, à hauteur de sa rangée.
    const fromSplit = links.find((l) => l.sourceHandle === 'band-1');
    assert.equal(fromSplit.from.side, 'right');
    const intoSum = links.find((l) => l.source === 'lo');
    assert.equal(intoSum.to.side, 'left');
    assert.equal(intoSum.to.y, fromSplit.from.y, 'bande 1 : une ligne droite');
    const third = links.filter((l) => l.sourceHandle === 'band-3' || l.targetHandle === 'band-3');
    assert.ok(third.length && third.every((l) => l.from.y === l.to.y && l.from.y > fromSplit.from.y));
    // Côté choisi à la main : enregistré avec les positions, sous la clé du lien.
    const chosen = Map_.mapLayout(map, metrics, {'#ports': {[intoSum.key]: {to: 'right', from: 'bottom'}}});
    const manual = Map_.mapLinks(map, chosen, metrics).find((l) => l.key === intoSum.key);
    assert.equal(manual.to.side, 'right');
    assert.equal(manual.from.side, 'bottom');
    assert.equal(manual.to.x, chosen.positions[intoSum.target].x + chosen.positions[intoSum.target].w);
    assert.ok(manual.path.startsWith('M '));
    // Point glissé : côté le plus proche, position calée au quart.
    assert.deepEqual(Map_.snapPort(5, 30, 200, 132), {side: 'left', at: 0.25});
    assert.deepEqual(Map_.snapPort(190, 120, 200, 132), {side: 'right', at: 0.75});
    assert.deepEqual(Map_.snapPort(100, 2, 200, 132), {side: 'top', at: 0.5});
    const placed = Map_.mapLayout(map, metrics, {'#ports': {[intoSum.key]: {to: 'top', toAt: 0.25}}});
    const dropped = Map_.mapLinks(map, placed, metrics).find((l) => l.key === intoSum.key);
    const box = placed.positions[intoSum.target];
    assert.deepEqual([dropped.to.x, dropped.to.y, dropped.to.side], [box.x + 0.25 * box.w, box.y, 'top']);
});

test('rangement automatique : bandes parallèles entre répartiteur et somme, aucun chevauchement', () => {
    const s = split('m', 3, {'m-b1': [step('lo'), step('lo2')], 'm-b2': [step('mid')]});
    const lanes = [master([step('m-eq'), ...s.steps, step('m-vol')]), ...s.lanes];
    const map = Map_.laneMap(lanes, 'master', defaults);
    const layout = Map_.mapLayout(map, metrics, {});
    const p = layout.positions;
    const sum = map.nodes.find((n) => n.kind === 'sum').id;
    assert.equal(p[sum].y, p['m-split'].y, 'barres alignées');
    assert.equal(p[sum].h, p['m-split'].h);
    assert.equal(p.lo.y, p['m-eq'].y, 'bande 1 sur la ligne de la chaîne');
    assert.ok(p.mid.y > p.lo.y, 'une rangée par bande, dans l’ordre');
    assert.ok(p.lo.x > p['m-split'].x && p.lo2.x > p.lo.x && p[sum].x > p.lo2.x && p['m-vol'].x > p[sum].x, 'de gauche à droite');
    const boxes = Object.values(p);
    for (let i = 0; i < boxes.length; i++)
        for (let j = i + 1; j < boxes.length; j++) {
            const a = boxes[i], b = boxes[j];
            assert.ok(a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y, 'blocs disjoints');
        }
    // Cadres de bande disjoints, empilés dans l’ordre des bandes.
    const f = ['m-b1', 'm-b2', 'm-b3'].map((id) => layout.frames[id]);
    assert.ok(f[0].y + f[0].h <= f[1].y && f[1].y + f[1].h <= f[2].y);
    // Tous les liens de bande sont droits : aucun coude, aucun recouvrement.
    const links = Map_.mapLinks(map, layout, metrics);
    const bandLinks = links.filter((l) => l.sourceHandle !== 'out' || l.targetHandle !== 'in');
    assert.equal(bandLinks.length, 5);
    assert.ok(bandLinks.every((l) => l.from.y === l.to.y));
    // Bande vide : du répartiteur à la somme sur sa rangée.
    const empty = links.find((l) => l.source === 'm-split' && l.target === sum);
    assert.deepEqual([empty.from.side, empty.to.side], ['right', 'left']);
});

test('pistes : une verticale par signal dans un écart, tronc commun pour un même départ', () => {
    const a = source_('a', [step('a-in'), step('a-eq'), step('a-mix')]);
    a.destinations = [{kind: 'lane', laneId: 'master'}, {kind: 'lane', laneId: 'cue'}, {kind: 'lane', laneId: 'bus'}];
    const cue = {...master([]), id: 'cue', name: 'Cue', outputId: 'cue'};
    const bus = {id: 'bus', kind: 'bus', name: 'Bus', revision: 1, steps: [], destinations: [{kind: 'lane', laneId: 'master'}]};
    const lanes = [a, master(), cue, bus];
    const map = Map_.laneMap(lanes, 'a', defaults);
    const layout = Map_.mapLayout(map, metrics);
    const links = Map_.mapLinks(map, layout, metrics);
    // Les trois envois partent du Mix : une seule verticale (tronc).
    const sends = links.filter((l) => l.source === 'a-mix');
    assert.equal(sends.length, 3);
    const vertical = (l) => l.points.find((q, i) => i > 0 && q[0] === l.points[i - 1][0] && q[1] !== l.points[i - 1][1]);
    const xs = new Set(sends.filter((l) => l.from.y !== l.to.y).map((l) => vertical(l)[0]));
    assert.equal(xs.size, 1, 'tronc commun');
    // Deux bandes déplacées plus bas, dans la même colonne : leurs liens coudent dans le même écart, chacun sa verticale.
    const s = split('m', 2, {'m-b1': [step('lo')], 'm-b2': [step('mid')]});
    const banded = [master([step('m-eq'), ...s.steps, step('m-vol')]), ...s.lanes];
    const bmap = Map_.laneMap(banded, 'master', defaults);
    const base = Map_.mapLayout(bmap, metrics).positions;
    const moved = Map_.mapLayout(bmap, metrics, {'m-split': {x: base['m-split'].x, y: base['m-split'].y},
        lo: {x: base.lo.x + 120, y: base.lo.y + 40}, mid: {x: base.mid.x + 120, y: base.mid.y + 90}});
    const bent = Map_.mapLinks(bmap, moved, metrics).filter((l) => l.from.y !== l.to.y && l.from.side === 'right' && l.to.side === 'left');
    const bySignal = new Map();
    for (const l of bent) bySignal.set(l.source + ':' + l.sourceHandle, vertical(l)[0]);
    assert.ok(bySignal.size >= 2);
    assert.equal(new Set(bySignal.values()).size, bySignal.size, 'aucune verticale partagée entre signaux différents');
    assert.ok(bent.every((l) => l.path.includes('Q')), 'coudes arrondis');
});

test('barres : somme placée si son répartiteur contourné est masqué, bornes après une bande remontée', () => {
    const s = split('m', 2, {'m-b1': [step('lo')], 'm-b2': [step('mid')]});
    s.steps[0].bypass = true;
    const lanes = [master([step('m-eq'), ...s.steps, step('m-vol')]), ...s.lanes];
    const map = Map_.laneMap(lanes, 'master', {...defaults, hidden: {[Map_.hiddenKey('master', 'm-split')]: true}});
    const sum = map.nodes.find((n) => n.kind === 'sum');
    assert.ok(sum && !map.nodes.some((n) => n.id === 'm-split'), 'répartiteur masqué, somme active');
    const layout = Map_.mapLayout(map, metrics);
    const box = layout.positions[sum.id];
    assert.ok(box && box.w > 0 && box.h > 0, 'la somme a une place');
    assert.ok(box.x > layout.positions['m-eq'].x && layout.positions['m-vol'].x > box.x);
    const links = Map_.mapLinks(map, layout, metrics);
    assert.ok(links.some((l) => l.target === sum.id) && links.some((l) => l.source === sum.id), 'chaîne reliée');
    // Bande 1 glissée sous la bande 2 : les barres couvrent toujours leurs poignées.
    const t = split('n', 2, {'n-b1': [step('lo')], 'n-b2': [step('mid')]});
    const nmap = Map_.laneMap([master([step('m-eq'), ...t.steps, step('m-vol')]), ...t.lanes], 'master', defaults);
    const base = Map_.mapLayout(nmap, metrics).positions;
    const moved = Map_.mapLayout(nmap, metrics, {lo: {x: base.lo.x, y: base.mid.y + 300}}).positions;
    const nsum = nmap.nodes.find((n) => n.kind === 'sum').id;
    for (const id of ['n-split', nsum]) {
        const bar = moved[id];
        assert.ok(bar.h > 0, id + ' de hauteur positive');
        assert.ok(bar.mids.every((y) => y >= bar.y && y <= bar.y + bar.h), id + ' couvre ses poignées');
        assert.ok(bar.mids[0] > bar.mids[1], 'les poignées gardent l’ordre des bandes');
    }
});

test('répartiteur à 3 bandes : cadres qui épousent leurs nœuds, poignées numérotées, liens arrondis', () => {
    const s = split('m', 3, {'m-b1': [step('lo')]});
    const lanes = [master([step('m-eq'), ...s.steps, step('m-vol')]), ...s.lanes];
    const map = Map_.laneMap(lanes, 'master', defaults);
    assert.equal(map.bands.length, 3);
    const layout = Map_.mapLayout(map, metrics);
    const f = layout.frames;
    const lo = layout.positions.lo;
    assert.ok(lo.x >= f['m-b1'].x && lo.y >= f['m-b1'].y && lo.x + lo.w <= f['m-b1'].x + f['m-b1'].w);
    // Barre : couvre les trois rangées, une poignée par rangée.
    const bar = layout.positions['m-split'];
    assert.equal(bar.mids.length, 3);
    assert.ok(bar.y <= bar.mids[0] && bar.y + bar.h >= bar.mids[2]);
    assert.ok(bar.mids[0] < bar.mids[1] && bar.mids[1] < bar.mids[2]);
    // Le nœud d'une bande déplacé : son cadre le suit ; une bande vide suit son répartiteur.
    const moved = Map_.mapLayout(map, metrics, {lo: {x: 1000, y: 600}, 'm-split': {x: 50, y: 300}});
    assert.ok(moved.frames['m-b1'].x <= 1000 && moved.frames['m-b1'].x + moved.frames['m-b1'].w >= 1000 + metrics.nodeWidth);
    assert.notEqual(moved.frames['m-b2'].x, f['m-b2'].x);
    assert.equal(moved.positions['m-split'].x, 50);
    assert.ok(moved.positions['m-split'].mids.includes(600 + metrics.nodeHeaderHeight / 2), 'la barre suit la rangée déplacée');
    const links = Map_.mapLinks(map, layout, metrics);
    assert.ok(links.every((l) => l.path.startsWith('M ') && Number.isFinite(l.mid.x)));
    const toLo = Map_.mapLinks(map, moved, metrics).find((l) => l.target === 'lo');
    assert.deepEqual([toLo.from.y, toLo.to.y], [600 + metrics.nodeHeaderHeight / 2, 600 + metrics.nodeHeaderHeight / 2], 'la rangée déplacée reste droite');
    // Le lien qui rejoint la somme appartient au couloir de la bande (insertion en fin de bande).
    assert.equal(links.find((l) => l.source === 'lo').owner, 'm-b1');
    assert.equal(links.find((l) => l.sourceHandle === 'band-2').owner, 'm-b2');
});

test('« Insérer ici » : étapes cachées traversées, cachées ailleurs, bibliothèque à la bonne place', () => {
    const lane = engineSource('k');
    lane.library = [{type: 'processing', stage: 'compressor', label: 'Compresseur', after: ['k-input', 'k-eq', 'k-hp', 'k-lp', 'k-pitch']},
        {type: 'processing', stage: 'limiter', label: 'Limiteur', after: ['k-input'], reason: ''},
        {type: 'vst3', label: 'VST3', after: ['k-eq'], reason: 'Aucun effet prêt'}];
    const lanes = [lane, master()];
    const map = Map_.laneMap(lanes, 'k', defaults);
    const link = Map_.mapLinks(map, Map_.mapLayout(map, metrics), metrics).find((l) => l.source === 'k-eq' && l.target === 'k-mix');
    const choices = Map_.insertionChoices(lanes, link, defaults);
    assert.deepEqual(choices.here.map((s) => s.id), ['k-hp', 'k-lp', 'k-pitch', 'k-bandCompressor']);
    assert.deepEqual(choices.elsewhere.map((c) => [c.step.id, c.before]), [['k-smoothing', 'k-eq'], ['k-inputCompressor', 'k-eq']]);
    const lib = Object.fromEntries(choices.library.map((c) => [c.entry.label, [c.after, c.reason]]));
    assert.deepEqual(lib.Compresseur, ['k-pitch', ''], 'le plus tard possible avant la cible');
    assert.deepEqual(lib.Limiteur, [undefined, 'notHere']);
    assert.deepEqual(lib.VST3, ['k-eq', 'Aucun effet prêt']);
});

test('carte commune : transits successifs, entrées parallèles et cadre déplacé', () => {
    const s = split('m', 2, {'m-b1': [step('lo', {bypass: true})]});
    const bus = {id: 'bus', kind: 'bus', name: 'Bus', revision: 1, steps: [step('b-comp')], destinations: [{kind: 'lane', laneId: 'master'}]};
    const cue = {id: 'cue', kind: 'output', outputId: 'cue', name: 'Cue', revision: 1, steps: [], destinations: []};
    const a = engineSource('a');
    a.destinations = [{kind: 'lane', laneId: 'cue'}, {kind: 'lane', laneId: 'master', mute: true}, {kind: 'lane', laneId: 'bus'}];
    const lanes = [a, bus, master([step('m-eq'), ...s.steps]), ...s.lanes, cue];
    assert.deepEqual(Map_.stepCounts(lanes, 'a'), {active: 3, bypassed: 6});
    assert.deepEqual(Map_.stepCounts(lanes, 'master'), {active: 1, bypassed: 1});
    const b = engineSource('b');
    const next = {...bus, id: 'next'};
    bus.destinations = [{kind: 'lane', laneId: 'next'}];
    const roots = [lanes[2], next, a, bus, b, cue];
    const sizes = roots.map(() => ({w:100, h:50}));
    const layout = Map_.sessionLayout(roots, sizes, 10, {cue: {x: 777, y: 42}});
    // Colonnes par rôle, de gauche à droite ; l'écart grandit avec les liens qui le traversent.
    assert.equal(layout.a.x, 0);
    assert.equal(layout.b.x, 0);
    assert.ok(layout.bus.x >= 110 && layout.next.x >= layout.bus.x + 110 && layout.master.x >= layout.next.x + 110);
    assert.ok(layout.bus.x > 110, 'a → bus et a → master traversent le premier écart');
    // Une colonne sans chevauchement ; rien au-dessus de l'origine.
    assert.ok(Math.abs(layout.a.y - layout.b.y) >= 60);
    assert.ok(Math.min(...Object.values(layout).map((q) => q.y)) >= 0);
    assert.deepEqual(layout.cue, {x:777, y:42});
    // Ordre : a, relié à trois couloirs, et b, relié au seul Master, gardent un ordre stable d'un appel à l'autre.
    assert.deepEqual(Map_.sessionOrder(roots), Map_.sessionOrder(roots));
    // Liens : un par piste, aucun ne traverse un cadre qui n'est pas le sien.
    const frames = roots.map((l) => Object.assign({id: l.id}, layout[l.id], {w: 100, h: 50}));
    const at = (id) => frames.find((f) => f.id === id);
    const pairs = [['a', 'cue'], ['a', 'master'], ['a', 'bus'], ['b', 'master'], ['bus', 'next'], ['next', 'master']];
    const links = Map_.sessionLinks(pairs.map(([f, t]) => ({id: f + '→' + t, from: {x: at(f).x + 100, y: at(f).y + 25}, to: {x: at(t).x, y: at(t).y + 25}})), frames, metrics);
    for (const l of links) {
        assert.ok(l.path.startsWith('M '));
        const [from, to] = l.id.split('→');
        for (let i = 1; i < l.points.length; i++) {
            const [x0, y0] = l.points[i - 1], [x1, y1] = l.points[i];
            for (const f of frames) {
                if (f.id === from || f.id === to) continue;
                const inside = Math.max(x0, x1) > f.x + 0.5 && Math.min(x0, x1) < f.x + f.w - 0.5 && Math.max(y0, y1) > f.y + 0.5 && Math.min(y0, y1) < f.y + f.h - 0.5;
                assert.ok(!inside, l.id + ' traverse ' + f.id);
            }
        }
    }
    const verticals = links.flatMap((l) => l.points.slice(1).filter((q, i) => q[0] === l.points[i][0] && q[1] !== l.points[i][1]).map((q) => q[0]));
    assert.equal(new Set(verticals).size, verticals.length, 'une verticale par lien');
});

test('vue d’ensemble : lien vers une cible placée à gauche, temps de calcul borné', () => {
    const frames = [{id: 'a', x: 0, y: 0, w: 100, h: 100}, {id: 'b', x: 0, y: 200, w: 100, h: 100}];
    const [back] = Map_.sessionLinks([{id: 'a→b', from: {x: 90, y: 50}, to: {x: 10, y: 250}}], frames, metrics);
    for (let i = 1; i < back.points.length; i++) {
        const [x0, y0] = back.points[i - 1], [x1, y1] = back.points[i];
        if (x0 !== x1) continue;
        for (const f of frames)
            assert.ok(!(x0 > f.x + 0.5 && x0 < f.x + f.w - 0.5 && Math.max(y0, y1) > f.y + 0.5 && Math.min(y0, y1) < f.y + f.h - 0.5),
                'verticale hors des cadres : ' + JSON.stringify(back.points));
    }
    assert.ok(back.points[1][0] >= 90 && back.points.at(-2)[0] <= 10, 'sortie à droite, entrée par la gauche');
    // Huit sources vers Master en contournant un bus intermédiaire : le faisceau du couloir reste hors du bus.
    const passing = [{id: 'bus', x: 400, y: 0, w: 200, h: 1000}, {id: 'master', x: 800, y: 0, w: 200, h: 400},
        ...Array.from({length: 8}, (_, i) => ({id: 'p' + i, x: 0, y: i * 50, w: 200, h: 40}))];
    const detours = Map_.sessionLinks(Array.from({length: 8}, (_, i) => ({id: 'p' + i + '→master',
        from: {x: 200, y: i * 50 + 20}, to: {x: 800, y: 40 + i * 40}})), passing, metrics);
    const bus = passing[0];
    for (const l of detours)
        for (let i = 1; i < l.points.length; i++) {
            const [x0, y0] = l.points[i - 1], [x1, y1] = l.points[i];
            assert.ok(!(Math.max(x0, x1) > bus.x + 0.5 && Math.min(x0, x1) < bus.x + bus.w - 0.5
                        && Math.max(y0, y1) > bus.y + 0.5 && Math.min(y0, y1) < bus.y + bus.h - 0.5),
                l.id + ' traverse le bus : ' + JSON.stringify(l.points));
        }
    // 32 sources vers Master et Cue : le calcul reste rapide (recalculé pendant le déplacement d’un cadre).
    const n = 32;
    const roots = [...Array.from({length: n}, (_, i) => ({id: 's' + i, kind: 'source', destinations: [{kind: 'lane', laneId: 'master'}, {kind: 'lane', laneId: 'cue'}]})),
        {id: 'master', kind: 'output', outputId: 'master', destinations: []}, {id: 'cue', kind: 'output', outputId: 'cue', destinations: []}];
    const sizes = roots.map((l) => l.kind === 'source' ? {w: 300, h: 140} : {w: 300, h: 60 + 24 * n});
    const layout = Map_.sessionLayout(roots, sizes, 10, {});
    const boxes = roots.map((l, i) => Object.assign({id: l.id}, layout[l.id], sizes[i]));
    const at = (id) => boxes.find((f) => f.id === id);
    const links = roots.slice(0, n).flatMap((l, i) => ['master', 'cue'].map((t, k) => ({id: l.id + '→' + t,
        from: {x: at(l.id).x + 300, y: at(l.id).y + 40 + 30 * k}, to: {x: at(t).x, y: at(t).y + 30 + 24 * i}})));
    const start = performance.now();
    assert.equal(Map_.sessionLinks(links, boxes, metrics).length, 2 * n);
    assert.ok(performance.now() - start < 500, 'routage en moins de 500 ms');
});

test('lien parti d’un renvoi en retrait du bord : trajet direct quand la voie est libre', () => {
    const frames = [{id: 'a', x: 0, y: 500, w: 300, h: 100}, {id: 'bus', x: 400, y: 0, w: 200, h: 200}, {id: 'cue', x: 800, y: 0, w: 300, h: 600}];
    const [link] = Map_.sessionLinks([{id: 'a→cue', from: {x: 290, y: 550}, to: {x: 810, y: 300}}], frames, metrics);
    assert.equal(link.points.length, 4, 'un seul coude, devant la cible');
    assert.ok(link.points[1][0] > 600 && link.points[1][0] < 800, 'la verticale reste entre le transit et la cible');
});

test('rangement : sources, transit et sorties centrés les uns face aux autres', () => {
    const to = (...ids) => ids.map((laneId) => ({kind: 'lane', laneId}));
    const roots = [...Array.from({length: 10}, (_, i) => ({id: 's' + i, kind: 'source', destinations: i < 4 ? to('bus', 'cue') : to('cue', 'master')})),
        {id: 'bus', kind: 'bus', destinations: to('master')}, {id: 'master', kind: 'output', destinations: []}, {id: 'cue', kind: 'output', destinations: []}];
    const heights = {source: 230, bus: 330, output: 600};
    const layout = Map_.sessionLayout(roots, roots.map((l) => ({w: 900, h: heights[l.kind]})), 48, {});
    const middle = (kind) => {
        const boxes = roots.filter((l) => l.kind === kind).map((l) => layout[l.id].y);
        return (Math.min(...boxes) + Math.max(...boxes) + heights[kind]) / 2;
    };
    assert.ok(Math.abs(middle('source') - middle('output')) < heights.source, 'sorties à mi-hauteur des sources');
    assert.ok(layout.bus.y >= layout.s0.y && layout.bus.y + heights.bus <= layout.s3.y + heights.source, 'transit face à ses quatre sources');
});

test('couloir posé sur un autre : les voisins s’écartent chacun de leur côté', () => {
    const lanes = ['a', 'b', 'c', 'd'].map((id) => ({id, kind: 'source', destinations: [{kind: 'lane', laneId: 'm'}]})).concat({id: 'm', kind: 'output', destinations: []});
    const sizes = lanes.map(() => ({w: 900, h: 230})), gap = 48;
    const {x} = Map_.sessionLayout(lanes, sizes, gap, {}).c;
    // Entre a et b, en mordant de 18 px sur l’intervalle de a : a reste au-dessus.
    for (const y of [260, 100]) {
        const layout = Map_.sessionLayout(lanes, sizes, gap, {c: {x, y}});
        assert.equal(layout.c.y, y, 'la position choisie est gardée');
        const order = ['a', 'c', 'b', 'd'].map((id) => layout[id].y);
        for (let i = 1; i < order.length; i++) assert.ok(order[i] >= order[i - 1] + 230 + gap, 'ordre et intervalle gardés');
    }
});

test('mise à jour par couloir : révision connue ignorée, couloir retiré, destinations relues', () => {
    const lanes = [source_('a'), source_('b'), master()];
    assert.equal(Map_.mergeLane(lanes, lanes[0]).changed, false);
    assert.equal(Map_.mergeLane(lanes, Object.assign({}, lanes[0], {revision: 0, name: 'x'})).changed, false);
    const renamed = Map_.mergeLane(lanes, Object.assign({}, lanes[0], {revision: 2, steps: [step('a-in')]}));
    assert.equal(renamed.changed, true);
    assert.equal(renamed.lanes[1], lanes[1]);
    const bus = {id: 'bus', kind: 'bus', name: 'Bus', revision: 1, steps: [], destinations: [{kind: 'lane', laneId: 'master'}]};
    assert.deepEqual(Map_.mergeLane(lanes, bus).lanes.map((l) => l.id), ['a', 'b', 'bus', 'master']);
    const moved = Object.assign({}, lanes[0], {revision: 2, destinations: [{kind: 'lane', laneId: 'bus'}]});
    assert.deepEqual(Map_.relatedLanes(lanes[0], moved).sort(), ['bus', 'master']);
    // Un transit créé, retiré ou réacheminé change les destinations proposées aux autres couloirs, pas un nom.
    assert.equal(Map_.targetsChanged(null, bus), true);
    assert.equal(Map_.targetsChanged(bus, null), true);
    assert.equal(Map_.targetsChanged(bus, Object.assign({}, bus, {destinations: []})), true);
    assert.equal(Map_.targetsChanged(bus, Object.assign({}, bus, {name: 'Aaa', revision: 2})), false);
    assert.equal(Map_.targetsChanged(lanes[0], moved), false);
    // Une liste complète partie avant la relecture d'un couloir ne ramène ni son ancien état, ni un couloir retiré.
    const newer = Object.assign({}, lanes[0], {revision: lanes[0].revision + 1, name: 'Récent'});
    const kept = Map_.keepReread(lanes, [newer, ...lanes.slice(1).filter((l) => l.id !== 'b')], ['a', 'b']);
    assert.equal(kept.lanes.find((l) => l.id === 'a').name, 'Récent');
    assert.equal(kept.lanes.some((l) => l.id === 'b'), false);
    assert.equal(kept.ordered, true);
    const ahead = lanes.map((l) => l.id === 'a' ? Object.assign({}, l, {revision: 9}) : l);
    assert.equal(Map_.keepReread(ahead, lanes, ['a']).lanes.find((l) => l.id === 'a').revision, 9);
    // Même révision, destinations proposées différentes : la liste complète reste, et une nouvelle lecture tranche.
    const offered = lanes.map((l) => l.id === 'a' ? Object.assign({}, l, {destinationTargets: ['bus']}) : l);
    const equal = Map_.keepReread(offered, lanes, ['a']);
    assert.deepEqual(equal.lanes.find((l) => l.id === 'a').destinationTargets, ['bus']);
    assert.equal(equal.ordered, false);
    assert.deepEqual(Map_.removeLane(lanes, 'b').lanes.map((l) => l.id), ['a', 'master']);
    const s = split('a', 2);
    const nested = [source_('a', s.steps), ...s.lanes, master()];
    assert.equal(Map_.rootId(nested, 'a-b2'), 'a');
});

test('ajuster le zoom : seulement réduire ce qui ne tient pas', () => {
    assert.equal(Map_.fitZoom(2000, 1000, 1000, 1000, 0.3, 1), 0.5);
    assert.equal(Map_.fitZoom(10000, 1000, 1000, 1000, 0.3, 1), 0.3);
    assert.equal(Map_.fitZoom(100, 100, 1000, 1000, 0.3, 1), 1);
});

test('couloir vide : les étages absents du moteur ne sont ni dessinés ni comptés, « Insérer ici » les propose', () => {
    const absent = (id) => step(id, {bypass: true, canBypass: true, inserted: false});
    const lane = source_('v', [step('v-input'), absent('v-smoothing'), absent('v-eq'), fixedOff('v-pitch'), step('v-mix')]);
    const map = Map_.laneMap([lane, master()], 'v', defaults);
    // L'étape contournée mais présente (pitch) reste une étape cachée ; les absentes ne sont ni nœuds ni étapes cachées.
    assert.deepEqual(map.nodes.filter((n) => n.step).map((n) => n.id), ['v-input', 'v-mix']);
    assert.equal(map.hiddenCount, 1);
    const link = map.edges.find((e) => e.source === 'v-input');
    assert.deepEqual(link.skipped, ['v-pitch']);
    assert.deepEqual(link.absent, ['v-smoothing', 'v-eq']);
    const choices = Map_.insertionChoices([lane, master()], link, defaults);
    assert.deepEqual(choices.insertHere.map((s) => s.id), ['v-smoothing', 'v-eq']);
    assert.deepEqual(choices.insertElsewhere, []);
    assert.deepEqual(choices.elsewhere, []);
    assert.deepEqual(Map_.stepCounts([lane], 'v'), {active: 2, bypassed: 1});
    // Même révélées, les étapes absentes restent hors de la carte.
    const shown = Map_.laneMap([lane, master()], 'v', {...defaults, showHidden: true});
    assert.ok(!shown.nodes.some((n) => n.id === 'v-eq'));
    assert.equal(Map_.isAbsent(absent('x')), true);
    assert.equal(Map_.isAbsent(fixedOff('x')), false);
});

test('mesure du spectre : un nœud traversé après l’étape, « Mesurer le spectre ici » sur le lien', () => {
    const lane = source_('s', [step('s-input'), step('s-eq'), step('s-mix')]);
    const plain = Map_.laneMap([lane, master()], 's', defaults);
    const link = plain.edges.find((e) => e.source === 's-eq');
    const choices = Map_.insertionChoices([lane, master()], link, defaults);
    assert.equal(choices.spectrumPoint, 's@s-eq');
    const map = Map_.laneMap([lane, master()], 's', {...defaults, spectrumPoints: {'s@s-eq': true}});
    const probe = map.nodes.find((n) => n.kind === 'spectrum');
    assert.deepEqual([probe.id, probe.after, probe.owner], ['s@s-eq', 's-eq', 's']);
    assert.ok(map.edges.some((e) => e.source === 's-eq' && e.target === 's@s-eq'));
    assert.ok(map.edges.some((e) => e.source === 's@s-eq' && e.target === 's-mix'));
    const fromProbe = map.edges.find((e) => e.source === 's@s-eq');
    const anchor = Map_.insertionChoices([lane, master()], fromProbe, defaults);
    assert.equal(anchor.spectrumPoint, 's@s-eq');
    assert.deepEqual([...anchor.candidates], ['s-eq']);
    const {steps, lanes} = split('b', 2);
    const bus = {id: 'b', kind: 'bus', name: 'Bus', revision: 1, steps, destinations: [{kind: 'lane', laneId: 'master'}]};
    const bandMap = Map_.laneMap([bus, ...lanes, master()], 'b', defaults);
    const fromSplit = bandMap.edges.find((e) => e.source === 'b-split');
    const all = [bus, ...lanes, master()];
    const entry = Map_.insertionChoices(all, fromSplit, defaults);
    assert.equal(entry.spectrumPoint, 'b-b1@entry');
    assert.deepEqual([...entry.candidates], [null]);
    const links = Map_.mapLinks(bandMap, Map_.mapLayout(bandMap, metrics), metrics);
    const spots = Map_.insertionLinks(bandMap, links).filter(l => l.source === 'b-split');
    assert.equal(spots.length, 2);
    assert.ok(Math.hypot(spots[0].mid.x - spots[1].mid.x, spots[0].mid.y - spots[1].mid.y) > 24);
    const point = 'b-b2@entry';
    const decorated = Map_.laneMap(all, 'b', {...defaults, notes:{[point]:'test'}, spectrumPoints:{[point]:'history'}});
    assert.ok(decorated.edges.some(e => e.source === point + '#note' && e.target === point));
    const edge = decorated.edges.find(e => e.source === point);
    assert.equal(edge.owner, 'b-b2');
    assert.deepEqual([...Map_.insertionChoices(all, edge, defaults).candidates], [null]);
});

test('masquer un traitement laisse la note et les mesures sur le lien, à la bonne position', () => {
    const lane = source_('s', [step('in'), fixedOff('eq'), step('mix')]);
    for (const hidden of [{hideBypassedFixed: true}, {hidden: {'s/eq': true}}]) {
        const opts = {...hidden, notes: {'s@eq': 'Repère'}, spectrumPoints: {'s@eq': true}};
        const map = Map_.laneMap([lane, master()], 's', opts);
        assert.ok(!map.nodes.some(n => n.id === 'eq'));
        const incoming = map.edges.find(e => e.target === 's@eq#note');
        assert.equal(incoming.kind, 'bypass');
        assert.deepEqual([...incoming.skipped], ['eq']);
        assert.ok(map.edges.some(e => e.source === 's@eq#note' && e.target === 's@eq'));
        const outgoing = map.edges.find(e => e.source === 's@eq');
        assert.deepEqual([...Map_.insertionChoices([lane], outgoing, opts).candidates], ['eq']);
        const revealed = Map_.laneMap([lane, master()], 's', {...opts, showHidden: true});
        assert.ok(revealed.nodes.some(n => n.id === 'eq' && n.hidden));
    }
});

test('répartiteur parallèle : branches sans rôle de fréquence, marquées copie avec leur niveau', () => {
    const {steps, lanes} = split('a', 2);
    steps[0].mode = 'copy';
    lanes[1].levelDb = -6;
    const owner = source_('a', [step('a-in'), ...steps, step('a-mix')]);
    const group = Map_.describeGroup([owner, ...lanes, master()], owner, {});
    assert.deepEqual(group.bands.map((b) => [b.number, b.role, b.copy, b.levelDb]), [[1, '', true, 0], [2, '', true, -6]]);
    const node = group.nodes.find((n) => n.id === 'a-split');
    assert.deepEqual(node.bandHandles.map((h) => h.role), ['', '']);
});

test('routage : les envois restent groupés après déplacement, rangement et changement de destination', () => {
    const source = source_('a');
    source.destinations.push({kind: 'lane', laneId: 'cue', mute: true});
    const cue = {...master([]), id: 'cue', name: 'Cue', outputId: 'cue'};
    const lanes = [source, master(), cue];
    const map = Map_.laneMap(lanes, 'a', defaults);
    const old = {'a#to#master': {x: 730, y: 120}, 'a#to#cue': {x: 660, y: 444}};
    const block = Map_.mapLayout(map, metrics, old);
    assert.equal(block.routing.x, 730);
    assert.equal(block.routing.y, 120);
    const saved = {'#routing': {x: 930, y: 80}};
    for (const placement of [old, saved, {}]) {
        const {routing, positions, height} = Map_.mapLayout(map, metrics, placement);
        const first = positions['a#to#master'], second = positions['a#to#cue'];
        assert.equal(first.x, routing.x);
        assert.equal(second.x, routing.x);
        assert.equal(first.y, routing.y + metrics.nodeHeaderHeight);
        assert.equal(second.y, first.y + first.h);
        assert.ok(height >= second.y + second.h);
    }
    source.destinations.shift();
    const remaining = Map_.mapLayout(Map_.laneMap(lanes, 'a', defaults), metrics, saved);
    assert.equal(remaining.routing.x, 930);
    assert.equal(remaining.routing.y, 80);
    assert.equal(Map_.mapLayout(Map_.laneMap(lanes, 'master', defaults), metrics).routing, null);
});

test('transit isolé et cadres agrandis : aucun faux port physique ni recouvrement du placement automatique', () => {
    const source = source_('a', [step('a-in')], {destinations: []});
    const bus = {id: 'bus', kind: 'bus', name: 'Isolé', steps: [], destinations: []};
    const roots = [source, bus, master()];
    for (const lane of [source, bus]) {
        const map = Map_.laneMap(roots, lane.id, defaults);
        assert.equal(map.outputs.length, 1);
        assert.equal(map.outputs[0].kind, 'disconnected');
        assert.equal(map.outputs[0].destinations.length, 0);
        const layout = Map_.mapLayout(map, metrics, {});
        assert.ok(layout.positions[lane.id + '#disconnected']);
        assert.ok(Map_.mapLinks(map, layout, metrics).length > 0);
    }
    const order = Map_.sessionOrder(roots);
    assert.equal(order.bus.column, 1);
    assert.equal(order.master.column, 2);
    const wired = {...source, destinations: [{kind: 'lane', laneId: bus.id}]};
    assert.equal(Map_.sessionOrder([wired, bus, roots[2]]).bus.column, order.bus.column);
    const sizes = [{w: 100, h: 60}, {w: 300, h: 240}, {w: 100, h: 100}];
    const saved = {bus: {x: 0, y: 0, w: 300, h: 240}};
    const layout = Map_.sessionLayout(roots, sizes, 10, saved);
    assert.deepEqual(layout.bus, {x: 0, y: 0});
    assert.ok(layout.a.y >= 250 || layout.a.y + 60 <= -10, 'écarté du cadre posé, d’un côté ou de l’autre');
    const auto = Map_.sessionLayout(roots, sizes, 10, {bus: {w: 300, h: 240}});
    assert.ok(Number.isFinite(auto.bus.x) && Number.isFinite(auto.bus.y));
    for (const positions of [layout, auto]) {
        const boxes = roots.map((l, i) => ({...positions[l.id], ...sizes[i]}));
        for (let i = 0; i < boxes.length; i++)
            for (let j = i + 1; j < boxes.length; j++) {
                const a = boxes[i], b = boxes[j];
                assert.ok(a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y);
            }
    }
});


test('circuit : entrée et sortie neutres, transit et deux choix Faust distincts', () => {
    const route = id => ({kind: 'lane', laneId: id, channelMap: [{from: 1, to: 1}, {from: 2, to: 2}]});
    const low = {type: 'effect', selection: 'faust.lowend', label: 'Low End', after: [null]};
    const eq = {type: 'effect', selection: 'output.eq', label: 'Égaliseur', after: [null]};
    const entry = {id: 'entry', kind: 'entry', name: 'Entrée hôte', width: 2, revision: 1, steps: [], destinations: [route('transit')]};
    const transit = {id: 'transit', kind: 'bus', width: 2, revision: 1, steps: [], destinations: [route('exit')], library: [low, eq]};
    const exit = {id: 'exit', kind: 'exit', name: 'Sortie hôte', width: 2, revision: 1, steps: [], destinations: []};
    const lanes = [entry, transit, exit];
    const inputMap = Map_.laneMap(lanes, 'entry', defaults);
    assert.deepEqual(inputMap.inputs.map(n => n.kind), ['source']);
    assert.equal(inputMap.outputs[0].target, 'transit');
    const exitMap = Map_.laneMap(lanes, 'exit', defaults);
    assert.deepEqual(exitMap.outputs.map(n => [n.kind, n.width]), [['exit', 2]]);
    assert.equal(exitMap.outputs[0].firstChannel, undefined);
    assert.ok(Map_.isIo(exitMap.outputs[0]));
    assert.deepEqual(exitMap.inputs.map(n => n.lane), ['transit']);
    const order = Map_.sessionOrder(lanes);
    assert.ok(order.entry.column < order.transit.column && order.transit.column < order.exit.column);
    const transitMap = Map_.laneMap(lanes, 'transit', defaults);
    const choices = Map_.insertionChoices(lanes, transitMap.edges[0], defaults).library;
    assert.equal(choices.find(c => Map_.sameOffer(c.entry, eq)).entry.selection, 'output.eq');
    assert.equal(choices.find(c => Map_.sameOffer(c.entry, low)).entry.selection, 'faust.lowend');
    assert.equal(Map_.sameOffer(low, eq), false);
    const standalone = Map_.laneMap([entry, transit, {...exit, firstChannel: 11}], 'exit', defaults);
    assert.equal(standalone.outputs[0].firstChannel, 11);
});
