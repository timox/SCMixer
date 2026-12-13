# État vérifié des travaux SCMixer

Suivi actif au 13 décembre 2026, base main après la PR #67 (mise à jour des PR #49 à #67 ci-dessous ; l'état au 11 décembre, base 0d2559d, PR #48, est conservé). Les quatre plans de novembre sont archivés comme historiques : leurs 135 cases non cochées ne désignent pas 135 fonctions absentes.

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
| Réparation à version identique | Qualifiée sur runner Windows : installation, purge à version identique, réinstallation, fichier restauré, session conservée et VSTPlugin présent. [Workflow réussi](https://github.com/timox/SCMixer/actions/runs/48795394528), rapport `repair-report.json` dans les artefacts. |
| Restes des PR #51 à #56 | Répartiteur (virgule décimale, coupures dès 20 Hz) #58 ; couloir vide côté moteur (étages présents à la demande, égaliseur absent par défaut) #59/#60 ; Spectre posable sur n'importe quel lien #61 ; présentation Rangées retirée, carte et liste seules #62 ; Remplacer, Dupliquer, Renommer, niveau et fiche DSP d'envoi #63. |
| Pilotage par les événements | Lots 1 à 4 fusionnés ou en cours : catalogue et conventions `<objet>.changed` #64 ; mises à jour ciblées (V1, V10) #65 ; presets et catalogue VST3 sans relecture ni minuteur #66 ; routage lu par le moteur #67 ; enregistrement (V12) et surveillance de scsynth (V13) dans la PR du lot 4. Catalogue : [evenements.md](design/pilotage-evenements/evenements.md). |
| Nouvelle livraison | Installeur de contrôle 0.0.0 construit et qualifié par #48 ; sa version de test ne constitue pas une release utilisateur. |

## Réserves encore applicables

- Essai interactif de l’application installée et des éditeurs natifs VST3 sur un poste audio : non réalisé par ce banc ; les tests audio automatisés et la qualification d’installeur ont réussi.
- Les mesures CPU décrivent le poste et le pilote du banc, pas un engagement de latence ou d’xruns ASIO.
- Essai sur vrai moteur à 30 sources : à faire sur le poste Windows (pas de banc Linux, choix utilisateur).
- V11 : un changement fait dans l'interface TimoxVasio ne s'annonce pas tant que TimoxVasio ne publie pas d'événements de configuration ; V9 (variantes DSP) non traité.
- Virgule décimale encore à appliquer dans 8 vues (MasterOverview, ResponsePanel, EqPage, LimiterPage, CompressorView, BenchPanel, RecordBar, EngineTab).
- La compatibilité de tous les plug-ins commerciaux et de leurs éditeurs n’est pas garantie par deux modules de qualification.

## Recoupement des PR fusionnées

Audit des 47 PR présentes (#1 à #48, sans #2), de leurs commentaires et des discussions de revue au 11 décembre 2026 : aucune discussion de revue non résolue. Les descriptions historiques ne sont pas un suivi actuel.

| Mention historique | Verdict actuel |
|---|---|
| #16 : plan de couloir « non branché », suite 2b | Branché par #18, sorties #21, réglages #22 et bandes #23 ; fin du lot #26. |
| #18/#21 : anciens auxiliaires à retirer | Retraits #19/#26 ; les traitements de sortie sont ensuite séparés par #45. |
| #33 : lots de graphe suivants | #34 clôt explicitement cette étape ; le parcours arbre est ensuite abandonné par #45, conformément au choix utilisateur. |
| #35 : trois cases non cochées (introspection, CPU, capture) | Toutes couvertes par #48 et le rapport de qualification ; les chiffres CPU restent propres au banc déclaré. |
| #38 : assistant graphique non exercé | Désormais exercé sur runner dans le workflow réussi cité ci-dessus ; réparation réelle et conservation de session confirmées. |
| #11/#23/#28–#30/#33/#35 : tests locaux indisponibles ou en échec | CI Windows de #48 réussie, ainsi que 312 tests Qt Quick locaux ; ce ne sont plus des validations en attente. |
| #13 : Setup MSYS2 non installé | Installation et réparation isolées réussies sur runner dans #48 ; utilisation interactive du poste audio encore distincte. |
| #45/#48 : essais interactifs VST3 | Audio, rappel, huit canaux, gel/crash et reprise testés ; éditeurs natifs et parcours interactif sur installation utilisateur toujours non qualifiés. |
| #7/#12 | PR temporaires fermées sans fusion ; remplacées par les workflows actuels, aucun lot produit à récupérer. |

Preuves détaillées : [rapport](audits/qualification-restes-2026-12-11.md). Une ancienne réserve n’est considérée clôturée que dans le périmètre réellement vérifié.
