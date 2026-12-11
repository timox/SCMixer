# État vérifié des travaux SCMixer

Suivi actif au 11 décembre 2026, base main 326f18b. Les quatre plans de novembre sont archivés comme historiques : leurs 135 cases non cochées ne désignent pas 135 fonctions absentes.

| Travail | État et preuve |
|---|---|
| API, sessions, moteur, interface Qt | Implémentés ; PR #14 à #26 pour le modèle couloir, #39 à #44 pour le routage API 2.0, #45 à #47 pour la carte, les panneaux et les suppressions. CI Windows réussie sur #47. |
| Analyseur Master et enregistrement WAV | Implémentés et testés, dont tests SC réels dans la suite moteur ; anciens plans conservés comme historique. |
| Couloirs, bandes, somme, placement libre, zoom et panneaux | Fusionnés #45/#46. Le parcours d’arbre est abandonné. |
| Suppression de source | Correctif #47 fusionné ; état confirmé et protection contre réponses périmées. Incident du poste nettoyé ; cause historique non reproduite, aucune cause inventée. |
| Spectre : introspection | Corrigée sur cette branche : constructeur réel compilé en 1/2/3 canaux, 31 mesures, 62 BPF, 15 Hz et lissage RMS vérifiés. |
| Spectre : CPU et abonnements | Mesures réalisées 0/1/6/12 couloirs ; analyses hors écran retirées ; [rapport de qualification](audits/qualification-restes-2026-12-11.md). |
| Spectre : validation visuelle | Capture du nouveau modèle avec deux bandes, couleurs, plage et hachure ; connexion de sortie désormais non coupée par la colonne Spectre. |
| VST3 : distribution | Archive officielle 0.6.2 vérifiée, intégration par défaut au build local et au workflow ; licence et fichiers copiés vérifiés. |
| VST3 : essais audio | Six tests réels de sonde/supervision passent ; rappel de paramètres et matrice huit canaux qualifiés. Les éditeurs natifs sur le bureau utilisateur ne sont pas exercés. |
| Réparation à version identique | Automatisation intégrée au workflow, exécution réelle sur le runner encore en attente. Ne pas déclarer cette qualification terminée avant son rapport. |
| Nouvelle livraison | Installeur de contrôle à construire par la PR ; aucune nouvelle release publiée à ce stade. |

## Réserves encore applicables

- Attendre la qualification de réparation et le packaging complets sur runner Windows.
- Les mesures CPU décrivent le poste et le pilote du banc, pas un engagement de latence ou d’xruns ASIO.
- La compatibilité de tous les plug-ins commerciaux et de leurs éditeurs n’est pas garantie par deux modules de qualification.
