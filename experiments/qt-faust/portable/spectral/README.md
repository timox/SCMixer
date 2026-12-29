# SC-VST Acid dans SCMixer

Les commandes sont celles de la fiche du DSP dans `engine/src/contract/faust-dsp.json`. Le programme FAUST de la fiche émet les huit commandes physiques, puis les trois signaux du transport SC-VST. Le générateur vérifie les onze sorties et construit un insert stéréo avec `Acid.h`. Chaque cible compile les noyaux FAUST communs une fois si elle contient un effet spectral. Chaque instance a ses propres tampons, son propre générateur aléatoire et un plan PFFFT partagé entre ses deux canaux.

Le moteur lit les commandes au début de chaque bloc de 64 échantillons. En autonome, le transport externe est absent et le tempo vient du réglage bpm. En mode hôte, le signal de transport reste obligatoire. La fenêtre sinus de 1 024 points avance de 512 échantillons. Le tampon de sortie ajoute 64 échantillons au rendu du pilote SuperCollider. La réponse des opérations spectrales dépend du signal et des réglages. La commutation de bypass et les branches parallèles suivent le mixage existant, sans compensation de latence.

## Sources

- [SC-VST](https://github.com/timox/SC-VST/tree/bc1a4dfa30bc1822dfb346172d1579d138941b46/examples/direct) fournit les six définitions Acid 19 à 24.
- [FFTW 3.3.10](https://www.fftw.org/fftw-3.3.10.tar.gz) calcule la FFT directe réelle en place avec le plan ESTIMATE de scsynth Linux. Le module partage un plan en lecture seule et chaque instance possède son tampon aligné. Le script spectral_fft.py vérifie le SHA-256 avant compilation statique avec CMake. Les exports spectraux incluent l’archive des sources et sa licence GPL. Le premier build nécessite un accès à fftw.org ou l’archive vérifiée dans win-bench/spectral-fft.
- [PFFFT](https://github.com/marton78/pffft/tree/c136dfb36314058c8e2fcbca5cd5a113b083ea26) fournit la transformée inverse réelle simple précision. Le sous-ensemble C nécessaire est regroupé dans `pffft/`, avec les en-têtes publics à côté des sources et les espaces de fin de ligne retirés. Voir `pffft/LICENSE.txt`.
- Les conversions polaires approchées et le générateur RGen viennent des en-têtes de [SuperCollider 3.13.0](https://github.com/supercollider/supercollider/tree/Version-3.13.0/include). Voir `sc/COPYING`. Éclats utilise la graine 7213 du banc de comparaison.
- Les noyaux utilisent les bibliothèques de la révision FaustCollision déjà sélectionnée par SCMixer. Dans les archives autonomes, les sources FAUST sont regroupées dans `sources/faust`.

Les mesures des six effets après retrait des 64 échantillons de tampon sont dans `docs/audits/sc-vst-eight.json`. Les comparaisons de forme d’onde et les mesures de temps de calcul sur machine virtuelle ne garantissent pas une identité avec scsynth ou une échéance temps réel sur matériel audio.
