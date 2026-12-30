# Bibliothèque des circuits VST3

## Retrouver les commandes

Dans une carte neuve, créez un transit entre l’entrée et la sortie. Sur une carte existante, la sélection par défaut privilégie le premier transit, sauf si une sélection a été mémorisée. Quand un port est sélectionné, la bibliothèque explique où placer les effets et permet de choisir un transit.

- **De-esser** figure dans la catégorie Dynamics. La recherche reconnaît aussi « deesser » et « dé-esseur ».
- **Pad X/Y** se trouve sous Commandes. Posez-le sur une liaison du transit ou de la branche et choisissez deux réglages continus. Les affectations restent locales au poste et sont reprises à la réouverture de la session enregistrée.

## Règles vérifiées

La bibliothèque de la carte est calculée pour le couloir sélectionné. Les ports d’entrée et de sortie servent au routage. La règle des outils de carte ne conservait que la note en circuit, ce qui excluait le pad. Le correctif rétablit le pad et prend en charge les valeurs Faust.

Le moteur vérifie l’identité des effets exportables et la largeur du bus. Les 44 variantes SC-DSP du catalogue portent toutes l’autorisation VST3. Les 38 effets Faust du catalogue ont deux entrées et deux sorties. L’égaliseur stéréo et le compresseur à sidechain externe complètent la liste.

Les étapes génériques du mixeur (passe-haut, passe-bas, lissage, transposition, compresseur multibande, écrêteur, signal de test, lecteur et enregistreur), variantes personnelles et inserts VST3 tiers ne sont pas repris tels quels par le générateur du circuit VST3. Certains traitements équivalents existent dans les catalogues ci-dessous. Les lecteurs de simulation de l’hôte et du sidechain servent à l’écoute de développement. Les mesures en direct, le tempo et les sondes dépendent du moteur du mixeur. La note et le pad sont des outils de carte et ne sont pas comptés parmi les DSP.

## Résultats sur transit stéréo

Test reproductible depuis le dossier engine avec `node --test tests/vst-library.test.js`. Chaque offre est insérée dans une copie distincte du même circuit de référence contenant LowEnd Boost. Le test compare les identifiants aux catalogues et vérifie que le moteur renvoie le graphe portable. Il ne valide ni le rendu sonore individuel ni la compilation de 84 plugins. Le format mono historique ne peut pas servir de base à cette carte stéréo.

| Traitement | Catégorie du catalogue | Insertion et graphe |
|---|---|---|
| Compresseur d’entrée · sidechain externe | Traitements | OK |
| SC-DSP - GFX LPF | Filters | OK |
| SC-DSP - GFX HPF | Filters | OK |
| SC-DSP - GFX RLPF | Filters | OK |
| SC-DSP - GFX RHPF | Filters | OK |
| SC-DSP - GFX Soft | Saturation | OK |
| SC-DSP - GFX Tanh | Saturation | OK |
| SC-DSP - Sleet DC | Dynamics | OK |
| SC-DSP - Sleet Ring | Modulation | OK |
| SC-DSP - Sleet Bitcrush | Lo-fi | OK |
| SC-DSP - Sleet Shaper | Saturation | OK |
| SC-DSP - Band Pass | Filters | OK |
| SC-DSP - Notch | Filters | OK |
| SC-DSP - Parametric Bell | Filters | OK |
| SC-DSP - Low Shelf | Filters | OK |
| SC-DSP - High Shelf | Filters | OK |
| SC-DSP - Ladder | Filters | OK |
| SC-DSP - Hard Clip | Saturation | OK |
| SC-DSP - Compressor | Dynamics | OK |
| SC-DSP - Expander | Dynamics | OK |
| SC-DSP - Tremolo | Modulation | OK |
| SC-DSP - Three Formants | Filters | OK |
| SC-DSP - Cubic Drive | Saturation | OK |
| SC-DSP - DJ EQ 4 | Filters | OK |
| SC-DSP - DJ VCF | Filters | OK |
| SC-DSP - DJ Crossfader | Gain | OK |
| SC-DSP - DJ Monitor | Gain | OK |
| SC-DSP - Delay | Space | OK |
| SC-DSP - Reverb | Space | OK |
| SC-DSP - Chorus | Modulation | OK |
| SC-DSP - Phaser | Modulation | OK |
| SC-DSP - Auto Pan | Modulation | OK |
| SC-DSP - Gate | Dynamics | OK |
| SC-DSP - De-esser | Dynamics | OK |
| SC-DSP - Frequency Shifter | Modulation | OK |
| SC-DSP - Resonz | Filters | OK |
| SC-DSP - Stereo Width | Space | OK |
| SC-DSP - Mix3 Warm Channel | Filters | OK |
| SC-DSP - Mix3 Warm Master | Filters | OK |
| SC-DSP - Mix3 Orbit Manual | Filters | OK |
| SC-DSP - Mix3 Orbit Web | Filters | OK |
| SC-DSP - Mix3 CR1604 | Filters | OK |
| SC-DSP - Volume seul | Gain | OK |
| SC-DSP - Filtre numérique | Filters | OK |
| SC-DSP - Maximiseur | Dynamics | OK |
| Égaliseur | Traitements | OK |
| Low End | Dynamics | OK |
| LowEnd Boost Extended | EQ | OK |
| Acid - 01 Morsure | Acid | OK |
| Acid - 03 Trance Gate | Acid | OK |
| Acid - 04 Repli | Acid | OK |
| Acid - 05 Dub acide | Acid | OK |
| Acid - 11 Squelch | Acid | OK |
| Acid - 13 Corde | Acid | OK |
| Acid - 14 Metal | Acid | OK |
| Acid - 17 Pixels | Acid | OK |
| Acid - 18 Hangar | Acid | OK |
| Direct - Chaine - Dub | Direct | OK |
| Direct - Chaine - Voix | Direct | OK |
| Direct - Clip apres calcul | Direct | OK |
| Direct - Compression anticipee | Direct | OK |
| Direct - Compression par ratio | Direct | OK |
| Direct - Coupe-bande | Direct | OK |
| Direct - Derive continue | Direct | OK |
| Direct - Echo court | Direct | OK |
| Direct - Filtre et niveau | Direct | OK |
| Direct - Filtre suiveur | Direct | OK |
| Direct - Limiteur de cretes | Direct | OK |
| Direct - Modulation en anneau | Direct | OK |
| Direct - Panoramique mobile | Direct | OK |
| Direct - Peigne resonnant | Direct | OK |
| Direct - Quantification | Direct | OK |
| Direct - Reduction cadence | Direct | OK |
| Direct - Saturation compensee | Direct | OK |
| Direct - Transposeur | Direct | OK |
| Direct - Tremolo | Direct | OK |
| Direct - Passe-bas quatre poles | Direct | OK |
| Acid - 16 Prisme | Acid | OK |
| Acid - 19 Banquise | Acid | OK |
| Acid - 20 Eclats | Acid | OK |
| Acid - 21 Portail | Acid | OK |
| Acid - 22 Peigne | Acid | OK |
| Acid - 23 Brume | Acid | OK |
| Acid - 24 Silhouette | Acid | OK |
