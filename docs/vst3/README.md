# Effets VST3 dans SCMixer

Un insert applique un effet à des canaux choisis dans le couloir. Les autres canaux poursuivent leur trajet. Chaque instance a ses propres réglages.

- [Bibliothèque de la carte et vérification des 84 traitements](audit-bibliotheque.md)
- [Écouter le circuit avec deux lecteurs de fichiers](ecoute.md)
- [Trouver un effet et modifier ses paramètres](interface.md)
- [Piloter le réglage d’un autre traitement dans un circuit VST3](liaisons.md)
- [Repérer une bande et y placer une mesure](../guide-couloirs.md)
- [Contrat HTTP du catalogue et des inserts](../../engine/openapi.yaml)
- [Qualification de VSTPlugin sous Windows](qualification-hote.md)
- [Test de représentation des connexions dans Qt](qualification-interface.md)

## Suite Timox SC

Sous Linux amd64, installez les trois paquets depuis le [dépôt Timox](https://timox.github.io/apt/) avec le canal unstable configuré.

    sudo apt install timox-sc-probe timox-sc-analyzer timox-sc-fx-direct

SCMixer analyse ~/.vst3, /usr/local/lib/vst3 et /usr/lib/vst3. L’extension VSTPlugin 0.6.2 avec son processus isolé est construite dans le paquet SCMixer Linux. Sous Windows, installez le paquet Direct ou TimoxVasio SC FX incluant Probe et Analyzer. Les dossiers VST3 utilisateur et système sont déjà analysés.

Relancez l’analyse du catalogue VST3 après installation. Sur une source stéréo, insérez **Timox SC Probe**, ouvrez son éditeur et chargez un effet de confiance. Vous pouvez aussi placer **Timox SC Analyzer** avant et après un effet existant. Sélectionnez un bus libre, puis sa lettre dans Modulation de **Timox SC FX Direct** sur une autre source. Les processus isolés doivent partager le même espace de mémoire locale.

Sur un couloir de quatre canaux, sélectionnez par exemple la paire 3–4 pour un insert stéréo. Les canaux 1–2 poursuivent leur trajet. La largeur traitée dépend des entrées et sorties déclarées par le module. Probe héberge un seul effet stéréo et requiert de le resélectionner à la réouverture d’une session pour rappeler son état.

Pour contrôler l’installation depuis les sources, définissez SCMIXER_SC_VST_TEST_DIR avec le dossier contenant les trois bundles, et SCMIXER_VST_EXTENSION avec la racine de l’extension VSTPlugin, puis lancez `node --test engine/tests/vst-catalog.test.js`.
