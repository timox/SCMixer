# MaquetteSource

Maquette 6 de la section Propositions : dialogue « Modifier la source » par paires d'entrées nommées. Elle montre l'ordre de traitement, le sélecteur de paire, le nom par paire, la carte des entrées et le résumé. La source reste une seule tranche et une seule chaîne de traitement ; les paires sont identifiées par un identifiant interne stable, et les noms ne servent qu'à l'affichage.

**Carte des entrées, révision du 4 décembre 2026.** Avec les 256 entrées de TimoxVasio, la grille de 128 cases « 1–2, 3–4… » ne se lisait plus : 118 cases identiques en pointillé portaient le mot « libre » et noyaient les cases occupées. De plus, une paire qui commence sur un canal pair (traktor : 20–21, 22–23) chevauchait deux cases, d'où une case « d1, d2 » ambiguë. La carte devient :

- **Une ligne de libres au-dessus de la carte** : chaque plage libre est un bouton (« 11–14 · 4 canaux », « 19 · mono », « 24–256 · 233 canaux ») ; un clic ajoute la première paire de la plage. Puis le nombre de paires stéréo possibles. C'est la réponse directe à « où sont les canaux libres ? ».
- **Une carte canal par canal** : 8 lignes de 32 entrées, numéro de la première entrée en tête de ligne, repères tous les 4 canaux, fond `meterBg`. Elle tient sans défilement.
- **Le libre est un vide** : un simple point `line` par canal, sans contour ni texte. Les plages libres se voient comme des trous.
- **Les occupations sont des barres** posées sur leurs canaux exacts, quel que soit l'alignement : cette source en `accent` sur fond de sélection ; une autre source en `panel2`, avec un séparateur fin entre ses paires (mixxx 1–8, 4 paires) ; une paire partagée en `cautionBg` avec contour `warn`. Le nom est dans la barre s'il tient, et toujours en infobulle avec les canaux.
- **Survol d'un vide** : un cadre `ok` dessine la paire qui serait ajoutée, avec une infobulle (« 11–12 libre · clic : ajouter « Entrées 11–12 » à traktor »). Un clic l'ajoute.

Les avertissements restent ceux de la consigne : partage permis mais à éviter (bandeau avec bascule vers la paire libre la plus proche), nom par défaut en texte d'aide, nom en double signalé (« Aussi utilisé par… »).

Données d'exemple tirées de la capture du 4 décembre 2026 (source traktor, `src-11`). Consignes associées : `sources-paires-agent.md` et `carte-entrees-agent.md`.
