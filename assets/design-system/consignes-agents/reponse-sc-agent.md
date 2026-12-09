# Consigne agent · Réponse en fréquence mesurée par SuperCollider

À faire **maintenant** (décision du 5 décembre 2026), avant ou en même temps que `mesures-agent.md`. Remplace la correction M3 de `verification-mesures-agent.md`.

## Le besoin

La courbe « Réponse en fréquence » n'est pas fournie par SuperCollider : l'interface la **recalcule**. `desktop/src/CurveMath.cpp` (`filterResponse`, `eqResponse`, `crossoverResponse`, `highPassResponse`) applique des formules de biquad à partir des métadonnées `response` du catalogue (`engine/src/contract/synthdef-catalog.js`), et `desktop/qml/graphs/ChainResponse.js` assemble le tout. Résultat :

- deux vérités : le son que produit SC, et une approximation dessinée par Qt ;
- des modèles seulement approchés (`RHPF`, `RLPF` : `approximate: true`) ;
- les variantes (traitements personnalisés) ne sont pas dessinées du tout (« modèle inconnu ») ;
- chaque nouveau modèle d'étage exige une formule de plus dans le client.

**Principe : c'est SuperCollider qui donne la courbe.** Le moteur mesure la réponse impulsionnelle de la chaîne réelle de la cible, avec les SynthDefs réellement chargées (variantes comprises) et les réglages en cours, puis en tire la réponse en fréquence. L'interface ne fait que la dessiner.

## Ce que tu ne fais pas

- Tu ne modifies pas les SynthDefs de traitement ni le son de la chaîne en direct : la mesure ne doit jamais s'entendre ni toucher les bus de sortie.
- Tu n'ajoutes pas de nouvelle formule de filtre, ni côté client ni côté moteur.
- Pas de push ni de merge sans accord.

## 1 · Contrat

```
GET  /api/sources/{id}/response?points=160
GET  /api/outputs/{id}/response?points=160          (id = master | cue)
POST /api/sources/{id}/response/preview              { "overrides": { "<étage>": { "<réglage>": valeur } }, "points": 160 }
POST /api/outputs/{id}/response/preview
```

Réponse (`ChainResponse`) :

```json
{
  "target": "src-6",
  "revision": 42,
  "sampleRate": 48000,
  "method": "impulse",
  "points": [ { "hz": 20.0, "mid": -24.1 }, { "hz": 20.9, "mid": -23.4 } ],
  "marks": [
    { "kind": "cutoff", "hz": 80, "db": -3.0, "stage": "hp" },
    { "kind": "peak", "hz": 3000, "db": 4.0, "stage": "eq" }
  ],
  "stages": [ { "stage": "hp", "label": "Passe-haut", "summary": "80 Hz", "neutral": false } ],
  "excluded": [ { "stage": "limiter", "reason": "nonLinear" } ],
  "neutral": false
}
```

- `points` : 32 à 512 points répartis en logarithme de 20 Hz à 20 kHz ; `mid` toujours, `side` pour Master et Cue.
- `marks` : points remarquables calculés par le moteur sur la courbe mesurée (coupures à −3 dB, sommets et creux de plus de 1 dB), avec l'étage responsable quand il est identifiable.
- `stages`, `neutral` : résumé de la chaîne, qui alimente la ligne de contexte et l'état « Chaîne neutre » de `mesures-agent.md`.
- `excluded` : étages non linéaires (compresseur, limiteur, écrêteur) contournés pendant la mesure, que l'interface cite sous le graphe (« Compresseur et limiteur non pris en compte : traitements dynamiques »).
- `revision` : révision du traitement de la cible ; le client ignore une réponse plus ancienne que celle qu'il affiche.
- Erreurs : `409 ENGINE_NOT_RUNNING`, `404` cible inconnue, `422` réglage d'aperçu invalide.
- Le moteur publie aussi l'événement `response.changed { target, revision }` sur le WebSocket existant après chaque changement de traitement, pour que le client relise la courbe sans interroger en boucle.

## 2 · Mesure dans SuperCollider

1. **Chaîne copiée, isolée** : une copie de la chaîne de la cible (mêmes SynthDefs, variantes comprises, mêmes réglages ou réglages d'aperçu), en contournant les étages listés dans `excluded`.
2. **Excitation** : une impulsion de Dirac (un seul échantillon), à −20 dBFS. Pour une sortie : une mesure avec gauche = droite (`mid`) et une avec gauche = −droite (`side`).
3. **Capture** : 16 384 échantillons à la fréquence de la session (0,34 s à 48 kHz), enregistrés dans un tampon.
4. **Calcul** : FFT de la réponse (`Signal.fft` dans sclang, ou FFT dans le moteur Node), module en dB, normalisation par le niveau d'excitation, lissage en 1/24 d'octave, rééchantillonnage sur les `points` demandés.
5. **Deux façons de faire, à départager par un essai mesuré** :
   - **NRT (préférée)** : rendu hors temps réel (`Score.recordNRT`, scsynth `-N`) avec les SynthDefs compilées : aucun risque pour le son en direct. À mesurer : temps par calcul, disponibilité des SynthDefs compilées pour le rendu.
   - **Temps réel isolé** : groupe dédié en fin d'arbre sur le serveur en marche, bus audio privés, aucune connexion aux sorties, `RecordBuf`, puis libération. À retenir seulement si NRT est trop lent ; vérifier qu'aucun bus de sortie n'est touché et mesurer la charge CPU.
6. **Cache** par `(cible, revision, empreinte des réglages d'aperçu)`. Les aperçus arrivent au plus toutes les 150 ms (anti-rebond déjà présent côté client) ; une demande plus récente annule la précédente.
7. Objectif : moins de 250 ms par calcul sur la machine de référence. Tu relèves les temps réels et tu les écris dans le rapport.

## 3 · Côté client

1. `ResponsePanel` (et le graphe de Traitements) lisent `GET …/response` et, pendant un réglage, `POST …/response/preview`. Plus aucun calcul de réponse dans le QML.
2. Repères chiffrés, état « Chaîne neutre », résumé de la chaîne et liste des étages exclus viennent de la réponse.
3. **Suppressions**, une fois les tests de parité verts : `ChainResponse.js`, et dans `CurveMath` les fonctions de réponse en fréquence (`filterResponse`, `eqResponse`, `crossoverResponse`, `highPassResponse`, `cutoffHz`) ainsi que leurs tests ; les métadonnées `response` du catalogue qui ne servent plus. Les courbes de transfert statiques (`compressorCurve`, `limiterCurve`, `clipperCurve`) ne sont pas des réponses en fréquence : elles restent pour l'instant, à traiter de la même façon plus tard.

## 4 · Tests

- Moteur, avec scsynth : chaîne neutre plate à ±0,1 dB ; `BHiPass` 80 Hz : −3 dB à 80 Hz ±2 % ; `RHPF` mesuré sans drapeau d'approximation ; une **variante** modifiée donne une courbe différente de son traitement d'origine ; un aperçu ne modifie pas la chaîne en direct (réglages relus identiques) ; aucune écriture sur les bus de sortie pendant la mesure ; `409` moteur arrêté ; `revision` croissante ; cache touché au second appel.
- Parité de transition : sur les fixtures actuelles, écart entre la mesure et `CurveMath` relevé dans le rapport (attendu < 0,5 dB pour les biquads exacts) ; les écarts plus grands sont expliqués (ce sont les approximations qui disparaissent).
- Client : plus aucune référence à `ChainResponse.js` ni aux fonctions supprimées de `CurveMath` ; réponse plus ancienne ignorée ; état « Chaîne neutre » ; étages exclus affichés.

## 5 · Rapport attendu

Méthode retenue (NRT ou temps réel) avec les temps mesurés, écarts de parité, fichiers supprimés, routes ajoutées à `openapi.yaml` et schémas Zod.
