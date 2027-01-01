// Atelier des circuits. Ce fichier dessine ; il ne décide d'aucun état.
// - `moteur` ne reçoit que des réponses et des événements du moteur.
// - `vue` ne contient que la navigation, les saisies en cours et le brouillon de composition, jamais un résultat.
// - Chaque commande passe par `agir`, seul appelant de l'API en écriture.
import { Api, Refus } from './api.js';
import { disposer } from './graphe.js';

const api = await Api.ouvrir();
const OP = {
  liste: 'GET /api/models',
  session: 'POST /api/presets/{id}/session',
  creer: 'createCircuit',
  lire: 'readCircuit',
  modele: 'getModelsById',
  parametres: 'getParameters',
  primitives: 'listFaustPrimitives',
  compositions: 'listFaustCompositions',
  publierComposition: 'publishFaustComposition',
  definition: 'readComponentDefinition',
  inserer: 'insertCircuitComponent',
  regler: 'editCircuitComponent',
  retirer: 'removeCircuitComponent',
  disposition: 'putModelsByIdLayout',
  publierPresentation: 'publishComponentPresentation',
  appliquer: 'applyComponentPresentation',
};

const moteur = { relie: false, liste: [], circuit: null, maquette: null, proposition: null, presentations: new Map() };
const vue = {
  espace: 'circuit',
  choix: null,
  insertion: 'effect',
  recherche: '',
  saisies: {},
  confirmer: false,
  refus: null,
  avis: '',
  journal: false,
  operations: false,
  famille: null,
  panneau: null,
  composition: null,
  brouillon: null,
  cadres: {},
};
let enVol = null;
const attendus = new Set();
const recus = new Set();

// ─── Échanges ───────────────────────────────────────────────────────────────

const cleVersion = (m) => m.revision + '/' + m.layoutRevision;

function agir(operationId, parametres, corps, recevoir) {
  const precedent = enVol;
  const tour = (async () => {
    if (precedent && !(await precedent)) return false;
    vue.refus = null;
    vue.avis = '';
    rendre();
    try {
      const lus = typeof parametres === 'function' ? parametres() : parametres;
      await recevoir(await api.executer(operationId, lus, corps?.()));
      return true;
    } catch (erreur) {
      if (!(erreur instanceof Refus)) throw erreur;
      vue.refus = erreur;
      return false;
    }
  })();
  enVol = tour;
  tour.finally(() => {
    if (enVol === tour) enVol = null;
    concilier();
    rendre();
  });
  return tour;
}

function recevoirCircuit(circuit) {
  if (circuit.revision !== moteur.circuit.revision)
    attendus.add(cleVersion({ revision: circuit.revision, layoutRevision: moteur.maquette.layoutRevision }));
  moteur.circuit = circuit;
  vue.saisies = {};
  vue.confirmer = false;
}

function recevoirMaquette(maquette) {
  if (maquette.layoutRevision !== moteur.maquette.layoutRevision) attendus.add(cleVersion(maquette));
  moteur.maquette = maquette;
  vue.panneau = null;
}

// Un événement attendu confirme notre propre commande. Un autre annonce un changement venu d'ailleurs : on lit le document.
function concilier() {
  for (const cle of recus) if (attendus.delete(cle)) recus.delete(cle);
  if (enVol || !recus.size) return;
  recus.clear();
  ouvrirDocument(moteur.circuit.id, 'Circuit modifié depuis une autre fenêtre : version courante affichée.');
}

function evenement(type, fait) {
  if (type === 'models.changed' && fait.id === moteur.circuit?.id && !fait.removed) {
    recus.add(cleVersion(fait.maquette));
    concilier();
  }
  if (type === 'componentPresentations.changed') {
    const connues = moteur.presentations.get(fait.definition.id) ?? [];
    moteur.presentations.set(fait.definition.id, [...connues, fait.presentation]);
    rendre();
  }
}

function ouvrirDocument(id, avis = '') {
  return agir(OP.lire, { id }, undefined, async (circuit) => {
    const modele = await api.executer(OP.modele, { id });
    moteur.circuit = circuit;
    moteur.maquette = modele.maquette;
    moteur.proposition = modele.proposal;
    moteur.presentations = new Map(circuit.componentDefinitions.map((d) => [d.id, d.presentations]));
    attendus.clear();
    recus.clear();
    vue.avis = avis;
    vue.saisies = {};
    vue.panneau = null;
    if (!trouver(vue.choix?.id)) vue.choix = null;
    history.replaceState(null, '', '#' + id);
  });
}

const creer = (nom) =>
  agir(
    OP.creer,
    {},
    () => ({ name: nom, template: 'vst3Circuit', draft: true }),
    (circuit) => queueMicrotask(() => ouvrirDocument(circuit.id)),
  );
const session = (id, action, suite) => agir(OP.session, { id }, () => ({ action }), suite);
const inserer = (corps) => {
  const avant = new Set(composants().map((c) => c.id));
  return agir(
    OP.inserer,
    { id: moteur.circuit.id },
    () => ({ revision: moteur.circuit.revision, after: vue.choix.port, ...corps }),
    (circuit) => {
      recevoirCircuit(circuit);
      const neuf = composants().find((c) => !avant.has(c.id) && !c.sum);
      vue.choix = { id: neuf.id };
    },
  );
};
const regler = (componentId, corps) =>
  agir(
    OP.regler,
    { id: moteur.circuit.id, componentId },
    () => ({ revision: moteur.circuit.revision, ...corps }),
    recevoirCircuit,
  );
const retirer = (componentId) =>
  agir(
    OP.retirer,
    () => ({ id: moteur.circuit.id, componentId, revision: moteur.circuit.revision }),
    undefined,
    (circuit) => {
      recevoirCircuit(circuit);
      vue.choix = null;
    },
  );
const versions = () => ({ revision: moteur.circuit.revision, layoutRevision: moteur.maquette.layoutRevision });

// ─── Lecture du document ────────────────────────────────────────────────────

const composants = () => moteur.circuit?.processingGraph.components ?? [];
const trouver = (id) => composants().find((c) => c.id === id);
const definition = (c) => moteur.circuit.componentDefinitions.find((d) => d.id === c.definition.id);
const arrivees = (id) => moteur.circuit.processingGraph.connections.filter((c) => c.destination.objectId === id);
const nombre = (v) => v.toLocaleString('fr-FR', { maximumFractionDigits: 4 });
const hertz = (v) => (v >= 1000 ? nombre(v / 1000) + ' kHz' : nombre(v) + ' Hz');
const court = (revision) => (revision ? revision.slice(0, 8) : 'aucune');
const fiches = () => Object.values(moteur.parametres.source.lp.scDsp);

function nomPort(splitter, portId) {
  const rang = splitter.splitter.bands.findIndex((b) => b.portId === portId);
  const bande = splitter.splitter.bands[rang];
  return splitter.splitter.mode === 'copy' ? 'Copie ' + (rang + 1) : hertz(bande.fromHz) + ' à ' + hertz(bande.toHz);
}
// Points en amont sur la même branche, du plus proche à l'origine de la branche.
function amont(port) {
  const points = [];
  for (let point = port; point;) {
    points.push(point);
    const source = trouver(point.objectId);
    if (!source || source.splitter || source.sum) break;
    point = origine(source.id);
  }
  return points;
}
const origine = (id) => arrivees(id).find((c) => c.operation === 'series')?.source;
function branche(id) {
  const depart = origine(id) && amont(origine(id)).at(-1);
  const source = depart && trouver(depart.objectId);
  return source?.splitter ? nomPort(source, depart.portId) : '';
}
// Étapes comprises entre le point sec et la sortie traitée : le lien sec passe sous elles.
const traverses = ({ wet, dry }) =>
  amont(wet)
    .slice(
      0,
      amont(wet).findIndex((p) => p.objectId === dry.objectId && p.portId === dry.portId),
    )
    .map((p) => p.objectId);
const titres = { splitter: 'Répartiteur', sum: 'Somme', selector: 'Wet/Dry' };
function titre(c) {
  if (c.splitter) return titres.splitter;
  if (c.sum) return titres.sum;
  if (c.wetDry) return titres.selector;
  return definition(c).name;
}
function nomPoint(point) {
  const c = trouver(point.objectId);
  if (c?.splitter) return nomPort(c, point.portId);
  if (c) return 'Sortie de ' + titre(c);
  return moteur.circuit.processingGraph.routing.find((r) => r.id === point.objectId)?.name ?? 'Entrée du circuit';
}
// Le retrait d'un répartiteur emporte ses branches : tout ce qui se trouve avant sa somme.
function emportes(splitter) {
  const vus = new Set();
  const suivre = (id) => {
    for (const { source, destination } of moteur.circuit.processingGraph.connections) {
      const c = trouver(destination.objectId);
      if (source.objectId !== id || !c || vus.has(c.id)) continue;
      vus.add(c.id);
      if (c.sum?.splitterId !== splitter.id) suivre(c.id);
    }
  };
  suivre(splitter.id);
  return [...vus].map(trouver);
}

const compter = (noms) => [...new Set(noms)].map((n) => noms.filter((x) => x === n).length + ' × ' + n).join(', ');

// ─── Éléments d'interface ───────────────────────────────────────────────────

// Aucun bouton ni champ ne peut exister sans dire ce qu'il est : une commande du contrat ou une saisie locale.
function h(balise, proprietes, ...enfants) {
  if (['button', 'input', 'select'].includes(balise) && !proprietes['data-operation'] && !proprietes['data-vue'])
    throw new Error('Commande sans opération du contrat : ' + JSON.stringify(proprietes));
  const svg = ['svg', 'path', 'circle', 'line', 'rect', 'g'].includes(balise);
  const e = svg ? document.createElementNS('http://www.w3.org/2000/svg', balise) : document.createElement(balise);
  for (const [nom, valeur] of Object.entries(proprietes ?? {})) {
    if (valeur === undefined || valeur === null || valeur === false) continue;
    if (nom.startsWith('on')) e.addEventListener(nom.slice(2), valeur);
    else if (nom === 'value' || nom === 'checked') e[nom] = valeur;
    else e.setAttribute(nom, valeur === true ? '' : valeur);
  }
  e.append(...enfants.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));
  return e;
}
// Navigation ou saisie locale : aucun effet sur le moteur.
const lien = (libelle, onclick, props = {}) =>
  h('button', { type: 'button', 'data-vue': true, 'data-cle': props.cle ?? libelle, onclick, ...props }, libelle);
// Commande : inutilisable si le moteur n'est pas relié ou si le contrat ne publie pas l'opération.
function commande(operationId, libelle, onclick, props = {}) {
  const connue = api.connait(operationId);
  return h(
    'button',
    {
      type: 'button',
      'data-operation': operationId,
      'data-cle': props.cle ?? operationId + libelle,
      title: connue ? undefined : 'Opération absente du contrat : ' + operationId,
      onclick,
      ...props,
      disabled: props.disabled || !connue || !moteur.relie || !!enVol,
    },
    libelle,
  );
}
const champ = (libelle, controle, note) => h('label', { class: 'champ' }, h('span', {}, libelle), controle, note);
const maj = (cle) => (e) => (vue.saisies[cle] = e.target.value);
const texte = (cle, defaut, props = {}) =>
  h('input', {
    type: 'text',
    'data-vue': true,
    'data-cle': cle,
    value: vue.saisies[cle] ?? defaut,
    oninput: maj(cle),
    ...props,
  });
const onglets = (nom, choix, actif, choisir) =>
  h(
    'div',
    { class: 'segments', role: 'group', 'aria-label': nom },
    choix.map(([id, libelle]) => lien(libelle, () => choisir(id), { 'aria-pressed': String(id === actif) })),
  );
const aller = (modif) => () => {
  Object.assign(vue, { avis: '' }, modif);
  rendre();
};

function reglage(c, p, aide) {
  const cle = c.id + '.' + p.id;
  const confirme = c.parameterValues[p.id];
  const envoyer = (e) => {
    const valeur = e.target.valueAsNumber;
    if (Number.isNaN(valeur) || valeur === confirme) {
      delete vue.saisies[cle];
      return rendre();
    }
    regler(c.id, { values: { [p.id]: valeur } });
  };
  const bornes = { min: p.min, max: p.max, step: p.step ?? 'any', value: vue.saisies[cle] ?? confirme };
  const inerte = !moteur.relie || !!enVol;
  // Une plage de plus d'un million de pas ne se règle pas à la souris : champ seul.
  const curseur = !p.step || (p.max - p.min) / p.step <= 1e6;
  const suivre = (e) => {
    vue.saisies[cle] = e.target.value;
    const bloc = e.target.closest('.reglage');
    bloc.querySelectorAll('input').forEach((i) => i !== e.target && (i.value = e.target.value));
    bloc.classList.add('demande');
  };
  const commun = {
    'data-operation': OP.regler,
    'aria-label': p.id,
    oninput: suivre,
    onchange: envoyer,
    disabled: inerte,
  };
  return h(
    'div',
    { class: 'reglage' + (vue.saisies[cle] !== undefined ? ' demande' : ''), 'data-operation': OP.regler, title: aide },
    h('span', { class: 'nom' }, p.libelle ?? p.id),
    h('input', { type: 'number', 'data-cle': cle, ...bornes, ...commun }),
    h('span', { class: 'unite' }, p.unit),
    curseur && h('input', { type: 'range', 'data-cle': cle + '~', ...bornes, ...commun }),
    h(
      'span',
      { class: 'note' },
      `Confirmé : ${nombre(confirme)} ${p.unit}. Plage publiée : ${nombre(p.min)} à ${nombre(p.max)}.`,
    ),
  );
}

// ─── Graphe ─────────────────────────────────────────────────────────────────

function cadrer(zone, fond, plan, nom) {
  const c = (vue.cadres[nom] ??= { auto: true });
  const poser = () => (fond.style.transform = `translate(${c.x}px,${c.y}px) scale(${c.z})`);
  const ajuster = () => {
    const { clientWidth: l, clientHeight: t } = zone;
    c.z = Math.min(1, l / plan.largeur, t / plan.hauteur);
    c.x = (l - plan.largeur * c.z) / 2;
    c.y = (t - plan.hauteur * c.z) / 2;
    poser();
  };
  const zoomer = (facteur, px = zone.clientWidth / 2, py = zone.clientHeight / 2) => {
    const z = Math.min(2, Math.max(0.25, c.z * facteur));
    Object.assign(c, { auto: false, x: px - ((px - c.x) * z) / c.z, y: py - ((py - c.y) * z) / c.z, z });
    poser();
  };
  zone.addEventListener(
    'wheel',
    (e) => {
      e.preventDefault();
      const r = zone.getBoundingClientRect();
      zoomer(Math.exp(-e.deltaY / 500), e.clientX - r.left, e.clientY - r.top);
    },
    { passive: false },
  );
  zone.addEventListener('pointerdown', (e) => {
    if (e.target.closest('button')) return;
    const de = { x: e.clientX - c.x, y: e.clientY - c.y };
    zone.setPointerCapture(e.pointerId);
    zone.onpointermove = (m) => {
      Object.assign(c, { auto: false, x: m.clientX - de.x, y: m.clientY - de.y });
      poser();
    };
    zone.onpointerup = () => (zone.onpointermove = null);
  });
  zone.append(
    h(
      'div',
      { class: 'zoom' },
      lien('−', () => zoomer(0.8), { 'aria-label': 'Réduire' }),
      lien('+', () => zoomer(1.25), { 'aria-label': 'Agrandir' }),
      lien('Ajuster', () => {
        c.auto = true;
        ajuster();
      }),
    ),
  );
  if (c.auto) ajuster();
  else poser();
}

function trait(l, a, b, obstacles) {
  const [x1, y1, x2, y2] = [a.x + a.l, a.y + l.dy, b.x, b.y + l.vy];
  if (!obstacles.length) {
    const m = Math.max(24, (x2 - x1) / 2);
    return `M${x1},${y1} C${x1 + m},${y1} ${x2 - m},${y2} ${x2},${y2}`;
  }
  // Lien qui saute une colonne (point sec) : passer sous les blocs traversés.
  const bas = Math.max(...obstacles.map((o) => o.y + o.h)) + 12;
  const [g, d] = [Math.min(...obstacles.map((o) => o.x)), Math.max(...obstacles.map((o) => o.x + o.l))];
  return `M${x1},${y1} C${x1 + 22},${y1} ${g - 22},${bas} ${g},${bas} L${d},${bas} C${d + 22},${bas} ${x2 - 22},${y2} ${x2},${y2}`;
}

function graphe(nom, noeuds, liens, dessiner) {
  const plan = disposer(noeuds, liens, { ecartX: 48, ecartY: 30, marge: 36 });
  const boites = noeuds.map((n) => ({ ...n, ...plan.places.get(n.id) }));
  const boite = new Map(boites.map((b) => [b.id, b]));
  const svg = h('svg', { width: plan.largeur, height: plan.hauteur, 'aria-hidden': true });
  for (const l of liens) {
    const [a, b] = [boite.get(l.de), boite.get(l.vers)];
    const pente = (x) => a.y + l.dy + ((b.y + l.vy - a.y - l.dy) * (x - a.x - a.l)) / (b.x - a.x - a.l);
    const obstacles = boites.filter((o) => {
      if (l.sous) return l.sous.includes(o.id);
      const y = pente(o.x + o.l / 2);
      return o.x > a.x + a.l && o.x + o.l < b.x && y > o.y - 8 && y < o.y + o.h + 8;
    });
    svg.append(h('path', { d: trait(l, a, b, obstacles), class: 'lien ' + (l.classe ?? '') }));
  }
  const fond = h('div', { class: 'fond' }, svg, boites.map(dessiner));
  const zone = h('div', { class: 'graphe', 'data-graphe': nom }, fond);
  queueMicrotask(() => cadrer(zone, fond, plan, nom));
  return zone;
}
const place = (n) => `left:${n.x}px;top:${n.y}px;width:${n.l}px;height:${n.h}px`;

function grapheCircuit() {
  const { input, output, processingGraph: g } = moteur.circuit;
  const TETE = 46;
  const noeuds = [
    { id: input.id, genre: 'source', nom: 'Entrée', sous: 'Hôte', l: 84, h: TETE },
    ...g.routing.map((r) => ({ id: r.id, genre: 'bus', nom: r.name, sous: 'Passage', l: 104, h: TETE, plus: ['out'] })),
    ...g.components.map((c) => {
      const base = { id: c.id, c, nom: titre(c), contourne: c.bypass };
      if (c.splitter) {
        const ports = c.splitter.bands.map((b) => b.portId);
        return {
          ...base,
          genre: 'bus',
          sous: ports.length + ' branches',
          l: 148,
          h: TETE + ports.length * 26,
          plus: ports,
        };
      }
      if (c.sum) return { ...base, genre: 'bus', sous: 'Des branches', l: 92, h: TETE, plus: ['out'] };
      if (c.wetDry)
        return {
          ...base,
          genre: 'bus',
          sous: nombre(c.parameterValues.wetPct) + ' % traité',
          l: 112,
          h: 58,
          plus: ['out'],
        };
      return {
        ...base,
        genre: 'traitement',
        sous: branche(c.id) || definition(c).nature,
        l: 164,
        h: TETE,
        plus: ['out'],
      };
    }),
    ...output.map((o) => ({ id: o.id, genre: 'sortie', nom: 'Sortie', sous: 'Hôte', l: 84, h: TETE })),
  ];
  const parId = new Map(noeuds.map((n) => [n.id, n]));
  const hauteurPort = (id, portId) => {
    const n = parId.get(id);
    const rang = n.c?.splitter ? n.plus.indexOf(portId) : -1;
    if (rang >= 0) return TETE + rang * 26 + 13;
    return n.c?.wetDry ? (portId === 'alternative' ? 46 : portId === 'out' ? 29 : 16) : TETE / 2;
  };
  const liens = g.connections.map((c) => ({
    de: c.source.objectId,
    vers: c.destination.objectId,
    dy: hauteurPort(c.source.objectId, c.source.portId),
    vy: hauteurPort(c.destination.objectId, c.destination.portId),
    ...(c.operation === 'wetDry' && { classe: 'sec', sous: traverses(trouver(c.destination.objectId).wetDry) }),
  }));
  return graphe('circuit', noeuds, liens, (n) => [
    h(
      n.c ? 'button' : 'div',
      {
        ...(n.c && {
          type: 'button',
          'data-vue': true,
          'data-cle': n.id,
          'aria-pressed': String(vue.choix?.id === n.id),
          onclick: aller({ choix: { id: n.id }, confirmer: false }),
        }),
        class: ['noeud', n.genre, n.contourne && 'contourne'].filter(Boolean).join(' '),
        style: place(n),
      },
      h('b', {}, n.nom),
      h('small', {}, n.contourne ? 'Contourné' : n.sous),
      n.c?.splitter && n.plus.map((p) => h('span', { class: 'port' }, nomPort(n.c, p))),
    ),
    (n.plus ?? []).map((portId) => {
      const port = vue.choix?.port;
      const actif = port?.objectId === n.id && port.portId === portId;
      return h(
        'button',
        {
          type: 'button',
          class: 'plus',
          'data-vue': true,
          'data-cle': n.id + '+' + portId,
          'aria-pressed': String(actif),
          'aria-label': 'Insérer après ' + nomPoint({ objectId: n.id, portId }),
          title: 'Insérer ici',
          style: `left:${n.x + n.l + 4}px;top:${n.y + hauteurPort(n.id, portId) - 12}px`,
          onclick: aller({ choix: { port: { objectId: n.id, portId } }, insertion: 'effect' }),
        },
        '+',
      );
    }),
  ]);
}

// ─── Espace Circuit ─────────────────────────────────────────────────────────

const volet = (classe, titreVolet, ...contenu) =>
  h(
    'aside',
    { class: 'volet ' + classe, 'aria-label': titreVolet, 'data-defile': classe },
    h(
      'header',
      {},
      h('h2', {}, titreVolet),
      lien('×', aller({ choix: null }), { 'aria-label': 'Fermer', class: 'nu' }),
    ),
    contenu,
  );

function voletInsertion() {
  const { port } = vue.choix;
  const schema = (type) => api.schema('ComponentInsert').oneOf.find((s) => s.properties.type.const === type).properties;
  const formulaire = {
    effect() {
      const filtre = vue.recherche.toLowerCase();
      const groupes = new Map([
        ['Compositions publiées', moteur.compositions.map((d) => ({ id: d.id, label: d.name }))],
      ]);
      for (const f of fiches())
        if (!f.composition && !moteur.compositions.some((d) => d.id === f.id))
          groupes.set(f.category, [...(groupes.get(f.category) ?? []), f]);
      const listes = [...groupes]
        .map(([nom, entrees]) => [nom, entrees.filter((f) => (f.label + nom).toLowerCase().includes(filtre))])
        .filter(([, entrees]) => entrees.length);
      return [
        h('input', {
          type: 'search',
          placeholder: 'Rechercher un composant',
          'aria-label': 'Rechercher un composant',
          'data-vue': true,
          'data-cle': 'recherche',
          value: vue.recherche,
          oninput: (e) => aller({ recherche: e.target.value })(),
        }),
        listes.map(([nom, entrees]) => [
          h('h3', {}, nom),
          entrees.map((f) =>
            commande(OP.inserer, f.label, () => inserer({ type: 'effect', selection: f.variantId ?? f.id }), {
              class: 'ligne',
              title: f.summary,
              cle: 'inserer' + f.id,
            }),
          ),
        ]),
        !listes.length && h('p', { class: 'note' }, 'Aucun composant ne correspond.'),
      ];
    },
    splitter() {
      const copie = vue.saisies.mode === 'copy';
      const minimum = schema('splitter').bands.minimum;
      const exemple = api.exemple(OP.inserer, 'splitter').cuts.join(', ');
      const envoyer = () => {
        if (copie) return inserer({ type: 'splitter', mode: 'copy', bands: Number(vue.saisies.copies ?? minimum) });
        const cuts = (vue.saisies.coupures ?? exemple)
          .split(/[\s,;]+/)
          .filter(Boolean)
          .map(Number);
        return inserer({ type: 'splitter', mode: 'bands', bands: cuts.length + 1, cuts });
      };
      return [
        onglets(
          'Mode',
          [
            ['bands', 'Par bandes'],
            ['copy', 'Par copies'],
          ],
          copie ? 'copy' : 'bands',
          (mode) => {
            vue.saisies.mode = mode;
            rendre();
          },
        ),
        copie
          ? champ('Nombre de copies', texte('copies', minimum, { type: 'number', min: minimum }))
          : champ(
              'Fréquences de coupure (Hz)',
              texte('coupures', exemple),
              h(
                'small',
                {},
                'Valeurs d’exemple du contrat. Après insertion, aucune opération ne permet de les modifier.',
              ),
            ),
        commande(OP.inserer, 'Insérer le répartiteur', envoyer, { class: 'principal' }),
      ];
    },
    wetDry() {
      const points = amont(port).slice(1);
      if (!points.length)
        return h(
          'p',
          { class: 'note' },
          'Placez d’abord un traitement sur cette branche : le dosage compare sa sortie au signal d’origine.',
        );
      const { minimum, maximum } = schema('wetDry').wetPct;
      const rang = vue.saisies.sec ?? points.length - 1;
      return [
        champ(
          'Signal sec',
          h(
            'select',
            { 'data-vue': true, 'data-cle': 'sec', onchange: maj('sec') },
            points.map((p, i) => h('option', { value: i, selected: i === Number(rang) }, nomPoint(p))),
          ),
        ),
        champ('Part traitée (%)', texte('dosage', maximum, { type: 'number', min: minimum, max: maximum })),
        commande(
          OP.inserer,
          'Insérer le dosage',
          () =>
            inserer({
              type: 'wetDry',
              dry: points[vue.saisies.sec ?? rang],
              wetPct: Number(vue.saisies.dosage ?? maximum),
            }),
          { class: 'principal' },
        ),
      ];
    },
  };
  return volet(
    'gauche',
    'Insérer',
    h('p', { class: 'contexte' }, 'Après : ', h('b', {}, nomPoint(port))),
    onglets(
      'Type de composant',
      [
        ['effect', 'Traitement'],
        ['splitter', 'Répartiteur'],
        ['wetDry', 'Wet/Dry'],
      ],
      vue.insertion,
      (insertion) => aller({ insertion })(),
    ),
    formulaire[vue.insertion](),
  );
}

function voletComposant(c) {
  const d = definition(c);
  const fiche = fiches().find((f) => (f.variantId ?? f.id) === d.id);
  const aide = (id) => fiche?.parameters.find((p) => p.name === id)?.help;
  const dosage = c.wetDry && api.schema('ComponentInsert').oneOf.find((s) => s.properties.type.const === 'wetDry');
  const perdus = c.splitter ? emportes(c) : [];
  const parametres = dosage
    ? [{ id: 'wetPct', libelle: 'Part traitée', unit: '%', min: 0, max: dosage.properties.wetPct.maximum, step: 1 }]
    : d.parameters.filter((p) => c.parameterValues[p.id] !== undefined);
  return volet(
    'droite',
    titre(c),
    branche(c.id) && !c.sum && h('p', { class: 'contexte' }, 'Branche : ', h('b', {}, branche(c.id))),
    c.sum
      ? h('p', { class: 'note' }, 'La somme réunit les branches de son répartiteur. Elle se retire avec lui.')
      : h(
          'div',
          { class: 'segments', role: 'group', 'aria-label': 'État' },
          [
            [false, 'Actif'],
            [true, 'Contourné'],
          ].map(([bypass, nom]) =>
            commande(OP.regler, nom, () => bypass !== c.bypass && regler(c.id, { bypass }), {
              'aria-pressed': String(c.bypass === bypass),
            }),
          ),
        ),
    c.wetDry &&
      h('p', { class: 'note' }, 'Sec : ' + nomPoint(c.wetDry.dry) + '. Traité : ' + nomPoint(c.wetDry.wet) + '.'),
    c.splitter && [
      h('h3', {}, c.splitter.mode === 'copy' ? 'Copies' : 'Bandes'),
      c.splitter.bands.map((b) => h('p', { class: 'ligneFixe' }, nomPort(c, b.portId))),
      h('p', { class: 'note' }, 'Fixées à l’insertion : aucune opération de l’API ne les modifie.'),
    ],
    parametres.length > 0 && h('h3', {}, 'Réglages de cette instance'),
    parametres.map((p) => reglage(c, p, aide(p.id))),
    c.presentation &&
      lien('Ouvrir son panneau', () => ouvrirPresentation(c.presentation.family, c.id), { class: 'second' }),
    d.implementation.kind === 'faust' || fiche
      ? h(
          'details',
          { 'data-vue': true },
          h('summary', { 'data-cle': 'fiche' }, 'Fiche DSP'),
          h('p', {}, d.transformation?.description ?? fiche?.summary),
          h('p', { class: 'note' }, 'Définition ' + court(d.revision)),
        )
      : null,
    !c.sum &&
      h(
        'footer',
        {},
        vue.confirmer && [
          h(
            'p',
            { class: 'alerte' },
            perdus.length
              ? 'Retire aussi : ' + compter(perdus.map(titre)) + '. Le retrait ne s’annule pas.'
              : 'Ses réglages seront perdus. Le retrait ne s’annule pas.',
          ),
          lien('Garder', aller({ confirmer: false })),
          commande(OP.retirer, 'Retirer', () => retirer(c.id), { class: 'danger' }),
        ],
        !vue.confirmer && lien('Retirer…', aller({ confirmer: true }), { class: 'second' }),
      ),
  );
}

function espaceCircuit() {
  const c = trouver(vue.choix?.id);
  const point = moteur.circuit.processingGraph.routing[0];
  return [
    vue.choix?.port && voletInsertion(),
    h(
      'main',
      {},
      grapheCircuit(),
      !composants().length &&
        !vue.choix &&
        h(
          'div',
          { class: 'accueil bas' },
          h('p', {}, 'Ce circuit laisse passer le signal sans le traiter.'),
          point &&
            lien('Insérer un premier composant', aller({ choix: { port: { objectId: point.id, portId: 'out' } } }), {
              class: 'principal',
            }),
        ),
    ),
    c && voletComposant(c),
  ];
}

// ─── Espace Composant ───────────────────────────────────────────────────────

const TYPES = { ms: 'ms', samples: 'échant.', positiveSamples: 'échant. > 0', boolean: 'oui/non', audio: 'audio' };
const primitive = (symbol) => moteur.primitives.find((p) => p.symbol === symbol);
const refId = (r) => ('parameter' in r ? 'p:' + r.parameter : 'input' in r ? 'i:' + r.input : 'n:' + r.node);
const sources = (doc) => [
  ...doc.parameters.map((p) => ({ ref: { parameter: p.id }, nom: p.id, type: p.unit })),
  ...Array.from({ length: doc.inputs }, (_, i) => ({ ref: { input: i }, nom: 'Canal ' + (i + 1), type: 'audio' })),
  ...doc.nodes.map((n) => ({ ref: { node: n.id }, nom: n.id, type: primitive(n.primitive).output })),
];

function grapheComposition(doc) {
  const s = new Map(sources(doc).map((x) => [refId(x.ref), x]));
  const noeuds = [
    ...[...s].map(([id, x]) => {
      const n = id.startsWith('n:') && doc.nodes.find((y) => y.id === x.nom);
      const entrees = n ? Object.entries(primitive(n.primitive).inputs) : [];
      return {
        id,
        nom: x.nom,
        sous: n ? n.primitive : TYPES[x.type],
        type: x.type,
        entrees,
        n,
        l: n ? 150 : 92,
        h: 42 + entrees.length * 20,
      };
    }),
    ...doc.outputs.map((_, i) => ({
      id: 'o:' + i,
      nom: 'Sortie ' + (i + 1),
      sous: 'audio',
      type: 'audio',
      entrees: [],
      l: 92,
      h: 42,
    })),
  ];
  const lier = (r, vers, vy) => r && { de: refId(r), vers, dy: 21, vy, classe: 't-' + s.get(refId(r)).type };
  const liens = [
    ...doc.nodes.flatMap((n) =>
      Object.keys(primitive(n.primitive).inputs).map((port, i) => lier(n.inputs[port], 'n:' + n.id, 52 + i * 20)),
    ),
    ...doc.outputs.map((r, i) => lier(r, 'o:' + i, 21)),
  ].filter(Boolean);
  return graphe('composition', noeuds, liens, (n) =>
    h(
      'button',
      {
        type: 'button',
        'data-vue': true,
        'data-cle': n.id,
        class: 'noeud composition t-' + n.type,
        style: place(n),
        'aria-pressed': String(vue.noeud === n.id),
        onclick: aller({ noeud: n.id }),
      },
      h('b', {}, n.nom),
      h('small', {}, n.sous),
      n.entrees.map(([port, type]) =>
        h('span', { class: 'port' + (n.n.inputs[port] ? '' : ' libre') }, port + ' · ' + TYPES[type]),
      ),
    ),
  );
}

// Un graphe bouclé ne se dispose pas de gauche à droite : il s'affiche en liste, et le moteur reste seul juge.
function boucle(doc) {
  const etat = new Map();
  const visiter = (id) => {
    if (etat.get(id) === 1) return true;
    if (etat.get(id) === 2) return false;
    etat.set(id, 1);
    const n = doc.nodes.find((x) => x.id === id);
    const trouve = Object.values(n.inputs).some((r) => r?.node && visiter(r.node));
    etat.set(id, 2);
    return trouve;
  };
  return doc.nodes.some((n) => visiter(n.id));
}

const modifier = (edition) => {
  edition(vue.brouillon);
  rendre();
};
const selecteurSource = (doc, type, ref, choisir, cle) =>
  h(
    'select',
    {
      'data-vue': true,
      'data-cle': cle,
      disabled: doc !== vue.brouillon,
      onchange: (e) => modifier(() => choisir(JSON.parse(e.target.value))),
    },
    !ref && h('option', { value: 'null', selected: true }, 'À raccorder'),
    sources(doc)
      .filter((x) => x.type === type)
      .map((x) => h('option', { value: JSON.stringify(x.ref), selected: ref && refId(ref) === refId(x.ref) }, x.nom)),
  );

function voletNoeud(doc) {
  const [genre, id] = (vue.noeud ?? '').split(':');
  const edite = doc === vue.brouillon;
  const n = genre === 'n' && doc.nodes.find((x) => x.id === id);
  const p = genre === 'p' && doc.parameters.find((x) => x.id === id);
  if (n)
    return [
      h('h3', {}, n.id + ' · ' + n.primitive),
      Object.entries(primitive(n.primitive).inputs).map(([port, type]) =>
        champ(
          port + ' (' + TYPES[type] + ')',
          selecteurSource(doc, type, n.inputs[port], (r) => (n.inputs[port] = r), port),
        ),
      ),
      edite &&
        lien('Retirer du brouillon', () =>
          modifier((b) => {
            b.nodes = b.nodes.filter((x) => x !== n);
            const vider = (r) => (r?.node === n.id ? undefined : r);
            for (const x of b.nodes) for (const port in x.inputs) x.inputs[port] = vider(x.inputs[port]);
            b.outputs = b.outputs.map(vider);
            vue.noeud = null;
          }),
        ),
    ];
  if (p)
    return [
      h('h3', {}, 'Paramètre ' + p.id),
      ['min', 'max', 'default', 'step'].map((cle) =>
        champ(
          { min: 'Minimum', max: 'Maximum', default: 'Valeur initiale', step: 'Pas' }[cle] + ' (' + p.unit + ')',
          h('input', {
            type: 'number',
            step: 'any',
            'data-vue': true,
            'data-cle': 'p' + cle,
            value: p[cle],
            disabled: !edite,
            onchange: (e) => modifier(() => (p[cle] = e.target.valueAsNumber)),
          }),
        ),
      ),
    ];
  return [
    h('h3', {}, 'Sorties'),
    doc.outputs.map((r, i) =>
      champ(
        'Canal ' + (i + 1),
        selecteurSource(doc, 'audio', r, (x) => (vue.brouillon.outputs[i] = x), 'sortie' + i),
      ),
    ),
    h('p', { class: 'note' }, 'Choisissez un bloc pour voir ses raccordements.'),
  ];
}

const libre = (base, pris) => {
  let n = 1;
  while (pris.includes(base + n)) n++;
  return base + n;
};
const copier = (doc) => aller({ brouillon: structuredClone(doc), composition: null, noeud: null, avis: '' });

function espaceComposant() {
  const publiee = moteur.compositions.find((d) => d.id === vue.composition);
  const doc = publiee?.composition ?? vue.brouillon;
  const edite = doc && !publiee;
  const vide = {
    name: 'Composition',
    description: 'À décrire',
    inputs: 2,
    parameters: [],
    nodes: [],
    outputs: [undefined, undefined],
  };
  const publier = () =>
    agir(
      OP.publierComposition,
      {},
      () => vue.brouillon,
      (d) => {
        if (!moteur.compositions.some((x) => x.id === d.id)) moteur.compositions = [...moteur.compositions, d];
        Object.assign(vue, {
          composition: d.id,
          brouillon: null,
          avis: d.name + ' est publiée et disponible dans l’insertion.',
        });
      },
    );
  return [
    h(
      'aside',
      { class: 'volet gauche', 'aria-label': 'Compositions', 'data-defile': 'compositions' },
      h('header', {}, h('h2', {}, 'Compositions')),
      h('h3', {}, 'Publiées'),
      moteur.compositions.map((d) =>
        lien(d.name, aller({ composition: d.id, noeud: null }), {
          class: 'ligne',
          'aria-pressed': String(d === publiee),
          cle: d.id,
        }),
      ),
      !moteur.compositions.length && h('p', { class: 'note' }, 'Aucune composition publiée.'),
      h('h3', {}, 'Brouillon'),
      vue.brouillon &&
        lien(vue.brouillon.name, aller({ composition: null, noeud: null }), {
          class: 'ligne',
          'aria-pressed': String(!!edite),
          cle: 'brouillon',
        }),
      lien('Nouveau, vide', copier(vide), { class: 'ligne' }),
      lien('Nouveau, depuis l’exemple du contrat', copier(api.exemple(OP.publierComposition, 'microSilences')), {
        class: 'ligne',
      }),
      edite && [
        h('h3', {}, 'Ajouter au brouillon'),
        lien(
          'Paramètre',
          () =>
            modifier((b) => {
              const id = libre(
                'p',
                b.parameters.map((p) => p.id),
              );
              b.parameters.push({ id, unit: 'ms', min: 0, max: 1000, default: 0, step: 0.001 });
              vue.noeud = 'p:' + id;
            }),
          { class: 'ligne' },
        ),
        moteur.primitives.map((p) =>
          lien(
            p.symbol,
            () =>
              modifier((b) => {
                const id = libre(
                  p.symbol,
                  b.nodes.map((n) => n.id),
                );
                b.nodes.push({ id, primitive: p.symbol, inputs: {} });
                vue.noeud = 'n:' + id;
              }),
            {
              class: 'ligne',
              title:
                Object.values(p.inputs)
                  .map((t) => TYPES[t])
                  .join(' + ') +
                ' → ' +
                TYPES[p.output],
            },
          ),
        ),
      ],
    ),
    h(
      'main',
      {},
      doc
        ? [
            h(
              'div',
              { class: 'statut ' + (edite ? 'brouillon' : '') },
              edite
                ? 'Brouillon de cette fenêtre : il n’existe pas pour le moteur avant sa publication.'
                : 'Définition publiée, non modifiable. Une copie modifiée devient une autre définition.',
            ),
            boucle(doc)
              ? h(
                  'div',
                  { class: 'accueil' },
                  h('p', {}, 'Ce brouillon contient une boucle. Il ne peut pas être dessiné de gauche à droite.'),
                  h(
                    'div',
                    { class: 'puces' },
                    doc.nodes.map((n) =>
                      lien(n.id, aller({ noeud: 'n:' + n.id }), {
                        class: 'second',
                        'aria-pressed': String(vue.noeud === 'n:' + n.id),
                      }),
                    ),
                  ),
                )
              : grapheComposition(doc),
          ]
        : h('div', { class: 'accueil' }, h('p', {}, 'Choisissez une composition publiée ou commencez un brouillon.')),
    ),
    doc &&
      h(
        'aside',
        { class: 'volet droite', 'aria-label': 'Composition', 'data-defile': 'noeud' },
        h('header', {}, h('h2', {}, doc.name)),
        edite &&
          ['name', 'description'].map((cle) =>
            champ(
              cle === 'name' ? 'Nom (lettres, chiffres, _)' : 'Description',
              h('input', {
                type: 'text',
                'data-vue': true,
                'data-cle': cle,
                value: doc[cle],
                onchange: (e) => modifier((b) => (b[cle] = e.target.value)),
              }),
            ),
          ),
        publiee && h('p', { class: 'note' }, doc.description),
        voletNoeud(doc),
        h(
          'footer',
          {},
          edite
            ? commande(OP.publierComposition, 'Publier la composition', publier, { class: 'principal' })
            : lien('Copier en brouillon', copier(doc), { class: 'second' }),
        ),
      ),
  ];
}

// ─── Espace Présentation ────────────────────────────────────────────────────

function ouvrirPresentation(famille, instance) {
  agir(OP.modele, { id: moteur.circuit.id }, undefined, (modele) => {
    moteur.maquette = modele.maquette;
    moteur.proposition = modele.proposal;
    Object.assign(vue, { espace: 'presentation', famille, instance, panneau: null });
  });
}
const disposition = () => (moteur.maquette.layoutRevision ? moteur.maquette.layout : moteur.proposition);

function forme(nom, part) {
  const a = (-225 + 270 * part) * (Math.PI / 180);
  const point = (r, angle) => [24 + r * Math.cos(angle), 24 + r * Math.sin(angle)].map((v) => v.toFixed(1)).join(',');
  const arc = (r, fin) =>
    `M${point(r, (-225 * Math.PI) / 180)} A${r},${r} 0 ${fin > 2 / 3 ? 1 : 0} 1 ${point(r, ((-225 + 270 * fin) * Math.PI) / 180)}`;
  const svg = (...e) => h('svg', { viewBox: '0 0 48 48', 'aria-hidden': true, class: 'forme' }, ...e);
  const barre = (x, y, l, t, c) => h('rect', { x, y, width: l, height: t, rx: 2, class: c });
  if (nom === 'slider') return svg(barre(3, 21, 42, 6, 'piste'), barre(3, 21, 42 * part, 6, 'plein'));
  if (nom === 'column') return svg(barre(18, 3, 12, 42, 'piste'), barre(18, 45 - 42 * part, 12, 42 * part, 'plein'));
  if (nom === 'drag') return svg(barre(3, 14, 42, 20, 'piste'));
  const epais = nom === 'arc' || nom === 'halo' ? ' epais' : '';
  return svg(
    h('path', { d: arc(19, 1), class: 'anneau' + epais, 'stroke-dasharray': nom === 'dots' ? '1 5' : null }),
    part > 0 && h('path', { d: arc(19, part), class: 'valeur' + epais }),
    !epais && nom !== 'needle' && h('circle', { cx: 24, cy: 24, r: 13, class: 'corps' }),
    !epais &&
      h('path', {
        d: `M${point(nom === 'needle' ? 0 : 6, a)} L${point(nom === 'needle' ? 17 : 12, a)}`,
        class: 'aiguille',
      }),
  );
}

function espacePresentation() {
  const familles = new Map();
  for (const c of composants())
    if (c.presentation) familles.set(c.presentation.family, [...(familles.get(c.presentation.family) ?? []), c]);
  const famille = familles.has(vue.famille) ? vue.famille : familles.keys().next().value;
  if (!famille)
    return h(
      'main',
      {},
      h(
        'div',
        { class: 'accueil' },
        h('p', {}, 'Aucun composant de ce circuit ne possède de panneau.'),
        lien('Revenir au circuit', aller({ espace: 'circuit' }), { class: 'second' }),
      ),
    );
  const instances = familles.get(famille);
  const instance = instances.find((c) => c.id === vue.instance) ?? instances[0];
  const d = definition(instance);
  const doc = vue.panneau ?? disposition();
  const style = doc.interface?.dsp?.[famille] ?? {};
  const schemaPanneau = api.schema('ConsoleLayout').properties.interface;
  const bricks = schemaPanneau.$ref ? api.schema(schemaPanneau.$ref.split('/').at(-1)) : schemaPanneau;
  const champsPanneau = bricks.properties.dsp.additionalProperties.properties;
  const cle = (p) => famille + '.' + p.id;
  const ranges = [...(style.order ?? [])].map((k) => d.parameters.find((p) => cle(p) === k)).filter(Boolean);
  const reglages = [...ranges, ...d.parameters.filter((p) => !ranges.includes(p))].filter(
    (p) => instance.parameterValues[p.id] !== undefined,
  );
  const masques = doc.interface?.constants ?? [];
  const formeDe = (p) => doc.interface?.shapes?.[cle(p)] ?? style.knob ?? doc.interface?.knob ?? 'classic';
  const colonnes = style.columns ?? 4;
  const editer = (edition) => {
    vue.panneau ??= structuredClone(disposition());
    const i = (vue.panneau.interface ??= {});
    edition(((i.dsp ??= {})[famille] ??= {}), i);
    rendre();
  };
  const deplacer = (rang, pas) =>
    editer((s) => {
      const ordre = reglages.map(cle);
      ordre.splice(rang + pas, 0, ...ordre.splice(rang, 1));
      s.order = ordre;
    });
  const modifie = !!vue.panneau;
  const publications = moteur.presentations.get(d.id) ?? [];
  const parametresRoute = { id: moteur.circuit.id, componentId: instance.id };
  return [
    h(
      'aside',
      { class: 'volet gauche', 'aria-label': 'Panneaux', 'data-defile': 'familles' },
      h('header', {}, h('h2', {}, 'Panneaux')),
      [...familles].map(([f, liste]) =>
        lien(definition(liste[0]).name, aller({ famille: f, panneau: null }), {
          class: 'ligne',
          'aria-pressed': String(f === famille),
          cle: f,
        }),
      ),
      h('h3', {}, 'Présentations publiées'),
      publications.map((p) =>
        h(
          'div',
          { class: 'rang' },
          h('span', {}, p.name),
          commande(
            OP.appliquer,
            'Appliquer',
            () =>
              agir(
                OP.appliquer,
                parametresRoute,
                () => ({ ...versions(), presentationId: p.id }),
                (m) => {
                  recevoirMaquette(m);
                  vue.avis = 'Présentation « ' + p.name + ' » appliquée.';
                },
              ),
            { cle: p.id, disabled: modifie },
          ),
        ),
      ),
      !publications.length && h('p', { class: 'note' }, 'Aucune pour ce composant.'),
    ),
    h(
      'main',
      { class: 'scene' },
      h(
        'section',
        { class: 'panneau', 'aria-label': 'Aperçu du panneau' },
        h('h2', {}, style.label ?? d.name),
        h(
          'div',
          { class: 'grille', style: `grid-template-columns:repeat(${colonnes},96px)` },
          reglages
            .filter((p) => !masques.includes(cle(p)))
            .map((p) =>
              h(
                'div',
                { class: 'commandeApercu' },
                h('span', {}, doc.interface?.labels?.[cle(p)] ?? p.id),
                forme(formeDe(p), (instance.parameterValues[p.id] - p.min) / (p.max - p.min)),
                h('b', {}, nombre(instance.parameterValues[p.id]) + ' ' + p.unit),
              ),
            ),
        ),
      ),
      h(
        'p',
        { class: 'note' },
        instances.length > 1
          ? `Ce panneau est commun aux ${instances.length} instances de ${d.name}. Valeurs montrées : ${branche(instance.id) || 'première instance'}.`
          : 'Aperçu en lecture seule : les valeurs se règlent dans le circuit.',
      ),
    ),
    h(
      'aside',
      { class: 'volet droite', 'aria-label': 'Disposition', 'data-defile': 'disposition' },
      h('header', {}, h('h2', {}, 'Disposition')),
      champ(
        'Titre du panneau',
        h('input', {
          type: 'text',
          'data-vue': true,
          'data-cle': 'titrePanneau',
          maxlength: champsPanneau.label.maxLength,
          value: style.label ?? d.name,
          onchange: (e) => editer((s) => (s.label = e.target.value)),
        }),
      ),
      champ(
        'Colonnes',
        h('input', {
          type: 'number',
          'data-vue': true,
          'data-cle': 'colonnes',
          min: champsPanneau.columns.minimum,
          max: champsPanneau.columns.maximum,
          value: colonnes,
          onchange: (e) => editer((s) => (s.columns = e.target.valueAsNumber)),
        }),
      ),
      h('h3', {}, 'Réglages'),
      reglages.map((p, i) =>
        h(
          'div',
          { class: 'rangReglage' },
          h(
            'label',
            {},
            h('input', {
              type: 'checkbox',
              'data-vue': true,
              'data-cle': 'expose' + p.id,
              checked: !masques.includes(cle(p)),
              onchange: () =>
                editer((_, interfaceMaquette) => {
                  interfaceMaquette.constants = masques.includes(cle(p))
                    ? masques.filter((k) => k !== cle(p))
                    : [...masques, cle(p)];
                }),
            }),
            p.id,
          ),
          h(
            'select',
            {
              'aria-label': 'Forme de ' + p.id,
              'data-vue': true,
              'data-cle': 'forme' + p.id,
              onchange: (e) => editer((_, j) => ((j.shapes ??= {})[cle(p)] = e.target.value)),
            },
            champsPanneau.knob.enum.map((f) => h('option', { value: f, selected: f === formeDe(p) }, f)),
          ),
          lien('↑', () => deplacer(i, -1), { 'aria-label': 'Monter ' + p.id, disabled: i === 0, class: 'nu' }),
          lien('↓', () => deplacer(i, 1), {
            'aria-label': 'Descendre ' + p.id,
            disabled: i === reglages.length - 1,
            class: 'nu',
          }),
        ),
      ),
      h(
        'p',
        { class: 'note' },
        'Un réglage décoché est figé dans le plugin à sa valeur actuelle. L’API ne sait pas encore le masquer sans le figer.',
      ),
      h(
        'footer',
        {},
        modifie
          ? [
              h('p', { class: 'note' }, 'Modifications de cette fenêtre, non enregistrées.'),
              lien('Abandonner', aller({ panneau: null })),
              commande(
                OP.disposition,
                'Enregistrer',
                () =>
                  agir(
                    OP.disposition,
                    { id: moteur.circuit.id },
                    () => ({ ...versions(), layout: vue.panneau, icon: moteur.maquette.icon }),
                    recevoirMaquette,
                  ),
                { class: 'principal' },
              ),
            ]
          : moteur.maquette.layoutRevision
            ? [
                champ('Nom de la présentation', texte('presentation', style.label ?? d.name)),
                commande(
                  OP.publierPresentation,
                  'Publier cette présentation',
                  () =>
                    agir(
                      OP.publierPresentation,
                      parametresRoute,
                      () => ({ ...versions(), name: vue.saisies.presentation ?? style.label ?? d.name }),
                      (p) => (vue.avis = 'Présentation « ' + p.name + ' » publiée.'),
                    ),
                  { class: 'second' },
                ),
              ]
            : h('p', { class: 'note' }, 'Enregistrez une première disposition avant de la publier.'),
      ),
    ),
  ];
}

// ─── Cadre général ──────────────────────────────────────────────────────────

function accueil() {
  const nom = () => vue.saisies.nomCircuit ?? api.exemple(OP.creer, 'emptyCircuit').name;
  return h(
    'main',
    {},
    h(
      'div',
      { class: 'accueil' },
      h('h1', {}, 'Circuits'),
      h(
        'p',
        {},
        'Un circuit est le contenu d’un futur plugin ou d’une application autonome. Le modifier ne change pas la session de mixage en cours.',
      ),
      h(
        'div',
        { class: 'rang' },
        texte('nomCircuit', nom(), { 'aria-label': 'Nom du circuit' }),
        commande(OP.creer, 'Créer un circuit', () => creer(nom()), { class: 'principal' }),
      ),
      moteur.liste.some((m) => m.circuit) && h('h3', {}, 'Enregistrés'),
      moteur.liste
        .filter((m) => m.circuit)
        .map((m) =>
          commande(OP.session, m.name, () => session(m.id, 'open', (o) => queueMicrotask(() => ouvrirDocument(o.id))), {
            class: 'ligne',
            cle: m.id,
          }),
        ),
    ),
  );
}

function bandeau() {
  const c = moteur.circuit;
  return h(
    'header',
    { class: 'bandeau' },
    lien('Circuits', fermer, { class: 'nu' }),
    c && [
      h('strong', {}, c.name),
      h(
        'code',
        { title: 'Version confirmée par le moteur, jointe à chaque commande : ' + c.revision },
        court(c.revision),
      ),
      onglets(
        'Espace',
        [
          ['circuit', 'Circuit'],
          ['composant', 'Composant'],
          ['presentation', 'Présentation'],
        ],
        vue.espace,
        (espace) => (espace === 'presentation' ? ouvrirPresentation(vue.famille, vue.instance) : aller({ espace })()),
      ),
    ],
    h('span', { class: 'ressort' }),
    lien('Opérations', aller({ operations: !vue.operations }), { class: 'nu', 'aria-pressed': String(vue.operations) }),
    lien('Journal', aller({ journal: !vue.journal }), { class: 'nu', 'aria-pressed': String(vue.journal) }),
    h(
      'span',
      { class: 'etat ' + (moteur.relie ? 'relie' : 'coupe') },
      enVol ? 'Envoi…' : moteur.relie ? 'Moteur relié' : 'Moteur coupé',
    ),
    c &&
      commande(OP.session, 'Enregistrer', () => session(c.id, 'save', () => (vue.avis = 'Circuit enregistré.')), {
        class: 'second',
      }),
  );
}
function fermer() {
  moteur.circuit = null;
  vue.choix = null;
  history.replaceState(null, '', location.pathname);
  agir(OP.liste, {}, undefined, (liste) => (moteur.liste = liste));
}

function message() {
  const r = vue.refus;
  if (r)
    return h(
      'div',
      { class: 'message refus', role: 'alert' },
      h('b', {}, r.statut === 409 ? 'Refusé : conflit' : 'Refusé par le moteur'),
      h('span', {}, r.message),
      h('code', {}, r.operation + ' · ' + r.statut),
      r.code === 'MODEL_LAYOUT_CHANGED' &&
        moteur.circuit &&
        lien('Relire le circuit', () => ouvrirDocument(moteur.circuit.id), { class: 'second' }),
      lien('×', aller({ refus: null }), { class: 'nu', 'aria-label': 'Fermer le message' }),
    );
  return h('div', { class: 'message' + (vue.avis ? '' : ' absent'), role: 'status' }, vue.avis);
}

const journal = () =>
  h(
    'section',
    { class: 'journal', 'aria-label': 'Journal des opérations', 'data-defile': 'journal' },
    h(
      'table',
      {},
      h(
        'thead',
        {},
        h(
          'tr',
          {},
          ['Opération', 'Adresse', 'Réponse', 'Durée', 'Version jointe'].map((t) => h('th', {}, t)),
        ),
      ),
      h(
        'tbody',
        {},
        api.journal.map((l) =>
          h(
            'tr',
            { class: l.statut >= 400 ? 'ko' : '' },
            [l.operationId, l.requete, l.statut, l.ms + ' ms', l.revision ? court(l.revision) : ''].map((v) =>
              h('td', {}, v),
            ),
          ),
        ),
      ),
    ),
  );

// Un clic en cours garde ses éléments : le dessin attend la fin de l'appui.
let appui = false;
let differe = false;
addEventListener('pointerdown', () => (appui = true), true);
for (const fin of ['pointerup', 'pointercancel'])
  addEventListener(
    fin,
    () =>
      setTimeout(() => {
        appui = false;
        if (differe) rendre();
      }),
    true,
  );

function rendre() {
  differe = appui;
  if (appui) return;
  const app = document.getElementById('app');
  const actif = document.activeElement?.dataset?.cle;
  const defile = new Map([...app.querySelectorAll('[data-defile]')].map((e) => [e.dataset.defile, e.scrollTop]));
  const espaces = { circuit: espaceCircuit, composant: espaceComposant, presentation: espacePresentation };
  document.body.classList.toggle('operations', vue.operations);
  app.replaceChildren(
    bandeau(),
    h('div', { class: 'espace' }, moteur.circuit ? espaces[vue.espace]() : accueil()),
    message(),
    ...(vue.journal ? [journal()] : []),
  );
  for (const e of app.querySelectorAll('[data-defile]')) e.scrollTop = defile.get(e.dataset.defile) ?? 0;
  if (actif) [...app.querySelectorAll('[data-cle]')].find((e) => e.dataset.cle === actif)?.focus();
}
addEventListener('resize', rendre);

rendre();
await agir(OP.parametres, {}, undefined, async (parametres) => {
  moteur.parametres = parametres;
  moteur.primitives = await api.executer(OP.primitives);
  moteur.compositions = await api.executer(OP.compositions);
  moteur.liste = await api.executer(OP.liste);
});
api.ecouter(evenement, (relie) => {
  moteur.relie = relie;
  rendre();
});
if (location.hash) ouvrirDocument(location.hash.slice(1));
