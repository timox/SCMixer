// Disposition seule : colonnes par plus long chemin, hauteurs centrées sur les voisins. Elle ne décide rien du son et
// n'enregistre rien ; nœuds et liens viennent du document du moteur.
export function disposer(noeuds, liens, { ecartX, ecartY, marge }) {
  const parId = new Map(noeuds.map((n) => [n.id, n]));
  const avant = new Map(noeuds.map((n) => [n.id, []]));
  const apres = new Map(noeuds.map((n) => [n.id, []]));
  for (const l of liens) {
    avant.get(l.de).push(l.vers);
    apres.get(l.vers).push(l.de);
  }
  const colonne = new Map();
  const profondeur = (id) => {
    if (!colonne.has(id)) colonne.set(id, apres.get(id).length ? 1 + Math.max(...apres.get(id).map(profondeur)) : 0);
    return colonne.get(id);
  };
  noeuds.forEach((n) => profondeur(n.id));
  const colonnes = [];
  for (const n of noeuds) (colonnes[colonne.get(n.id)] ??= []).push(n);
  const y = new Map();
  for (const c of colonnes) {
    let haut = 0;
    for (const n of c) {
      y.set(n.id, haut);
      haut += n.h + ecartY;
    }
  }
  const milieu = (id) => y.get(id) + parId.get(id).h / 2;
  const port = (l, bout) => y.get(l[bout]) + (bout === 'de' ? l.dy : l.vy);
  for (let passe = 0; passe < 12; passe++)
    for (const c of passe % 2 ? [...colonnes].reverse() : colonnes) {
      const voulu = new Map(
        c.map((n) => {
          const cotes =
            passe % 2
              ? liens.filter((l) => l.de === n.id).map((l) => port(l, 'vers') - l.dy)
              : liens.filter((l) => l.vers === n.id).map((l) => port(l, 'de') - l.vy);
          return [n.id, cotes.length ? cotes.reduce((a, b) => a + b, 0) / cotes.length : y.get(n.id)];
        }),
      );
      c.sort((a, b) => voulu.get(a.id) + a.h / 2 - voulu.get(b.id) - b.h / 2);
      const total = c.reduce((s, n) => s + n.h + ecartY, -ecartY);
      const centre = c.reduce((s, n) => s + voulu.get(n.id) + n.h / 2, 0) / c.length;
      let haut = centre - total / 2;
      for (const n of c) {
        y.set(n.id, haut);
        haut += n.h + ecartY;
      }
    }
  const minimum = Math.min(...noeuds.map((n) => y.get(n.id)));
  let x = marge;
  const places = new Map();
  for (const c of colonnes) {
    const large = Math.max(...c.map((n) => n.l));
    for (const n of c) places.set(n.id, { x: x + (large - n.l) / 2, y: y.get(n.id) - minimum + marge });
    x += large + ecartX;
  }
  return {
    places,
    milieu,
    largeur: x - ecartX + marge,
    hauteur: Math.max(...noeuds.map((n) => places.get(n.id).y + n.h)) + marge,
  };
}
