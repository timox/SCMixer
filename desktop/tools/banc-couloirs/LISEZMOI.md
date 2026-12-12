# Banc de la vue Couloirs

Fait tourner la vraie `LaneView` (Qt Quick, hors écran) sous Linux ou macOS, contre le moteur en mode simulé (faux sclang, sans SuperCollider). Il sert à voir le rendu et à vérifier des parcours avant la CI Windows. Il ne remplace pas `tst_processing.qml`.

## Préparer

```sh
pip install PySide6-Essentials         # Qt 6.12, comme la CI
(cd engine && npm ci)
desktop/tools/banc-couloirs/prepare.sh  # liens vers SCMixer.Theme et SCMixer.Style
```

## Lancer

```sh
node desktop/tools/banc-couloirs/demo-engine.mjs &      # moteur de démonstration, écrit .banc/
python3 desktop/tools/banc-couloirs/banc.py desktop/tools/banc-couloirs/exemple.json
```

Les captures arrivent dans `desktop/tools/banc-couloirs/.banc/captures/`. Le fichier d'étapes est une liste :

| Clé                             | Effet                                                                                                                                   |
| ------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `js`                            | expression évaluée dans la fenêtre (`view` est la `LaneView`, `find(item, nom)` cherche un objet) ; `"print": true` affiche le résultat |
| `click`, `dclick`, `hover`      | `[x, y]` ou `[x, y, "right"]` en pixels de la fenêtre (1440 × 900)                                                                      |
| `drag`                          | `[x1, y1, x2, y2]`                                                                                                                      |
| `clickjs`, `dclickjs`, `dragjs` | expression qui rend ces coordonnées (par exemple au centre d'un objet nommé)                                                            |
| `wait`                          | attente avant l'étape suivante, en ms                                                                                                   |
| `shot`                          | nom de la capture                                                                                                                       |

Les réglages de la vue (`Settings`) sont effacés à chaque lancement, sauf avec `--keep-settings` en dernier argument. `NotesStore` et `WorkspaceSettings` (module C++ `SCMixer.Settings`) sont remplacés par des bouchons.
