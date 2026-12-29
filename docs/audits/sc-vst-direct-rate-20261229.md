# SC-VST Direct — qualification à 44,1 et 96 kHz

La PR #320 a admis 19 Direct sur 68 comparaisons de référence à 48 kHz,
avec Faust 2.79.3. Ce rapport complète ce périmètre : il ne modifie ni le catalogue,
ni la traduction, ni les options de fabrication. Il ne concerne pas les 9 Acid,
les 12 équivalences SC-DSP ou les 9 refus Direct de #320.

## Protocole et provenance

- SCMixer `ff289f8e0cbe53baa277662cb6f64341fb6f518f`, SC-VST
  `bc1a4dfa30bc1822dfb346172d1579d138941b46`, FaustCollision
  `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`.
- Les 19 fichiers SC-VST originaux, SynthDefs compilés par le compilateur Direct
  officiel (sclang 3.13.0) et sources régénérées par le traducteur commun
  correspondent tous aux SHA256 de `sc-vst-direct-native.json` et du catalogue.
  Le décodeur de presets d’origine fournit les 16 slots ; aucun bus transport
  n’est ajouté aux effets Direct.
- Vrai scsynth 3.13.0 NRT, Faust officiel 2.95.5, g++ 14.2 `-O2 -std=c++17`,
  `-ftz 2`, précision interne `-single` sauf Coupe-bande (`-double` déjà déclarée).
  96 000 trames stéréo, 1500 blocs de 64 par scénario, mêmes stimulus, passages
  aux extrêmes, calendriers et métriques que le banc Direct : seuls le taux
  d’échantillonnage et la version de compilateur changent par rapport à #320.
  Les 64 premières trames sont ignorées par la métrique amont, comme auparavant.
- Première préparation locale à partir d’une ancienne copie du banc : le compilateur
  demandait le transport Acid et sclang interprétait des défauts négatifs comme
  options. Ces erreurs de préparation ne sont pas des échecs DSP : le code
  actuel contient déjà `with_transport=False`, le séparateur CLI `--` et
  `faust_precision`. Seuls les cinq effets dont les défauts sont négatifs ont
  été rejoués après correction locale. Aucun changement de script dans cette PR.
  Contrôle avec le banc exact de main (`--scenario all`) à 96 kHz : les six
  scénarios Quantification/Transposeur produisent des PCM SC, sorties Faust et
  calendriers identiques bit pour bit, ainsi que les mêmes scores. Les fichiers
  WAV complets diffèrent par leurs métadonnées ; aucune identité d’octets WAV
  n’est revendiquée.
- Les 68 comparaisons par fréquence sont le même ensemble que #320 : une
  référence statique, balayage physique individuel de chaque macro, combinaison
  seulement pour les effets à plusieurs macros. Pas de doublon statique positionné
  ni de calendrier de phase pour Direct. Tous les rendus sont finis ; les deux
  scénarios Filtre et niveau à gain initial nul sont silencieux des deux côtés
  à chaque taux, donc leur succès ne suffit pas à qualifier le filtrage.

## Résultats sur l’épingle actuelle

**129/136** comparaisons valides aux deux taux supplémentaires (66/68 à 44,1 kHz,
63/68 à 96 kHz). 16/19 effets passent tous ces scénarios ; trois restent non
conformes. Aucun seuil n’a changé.

| Direct | Seuil historique | 44,1 kHz (réussites / cas, pire score) | 96 kHz (réussites / cas, pire score) |
|---|---:|---:|---:|
| Chaine - Dub | waveform 0.0005 | 5/5 ; 0.000307303642 | 5/5 ; 0.000290296792 |
| Chaine - Voix | envelope 1 | 5/5 ; 0.0487960282 | 5/5 ; 0.0395489828 |
| Clip apres calcul | waveform 1e-06 | 2/2 ; 8.18957088e-08 | 2/2 ; 8.19934873e-08 |
| Compression anticipee | envelope 1 | 4/4 ; 0.07257422 | 4/4 ; 0.042753062 |
| Compression par ratio | envelope 1 | 4/4 ; 0.0446778681 | 4/4 ; 0.0405131728 |
| Coupe-bande | waveform 0.004 | 4/4 ; 8.1804891e-10 | 4/4 ; 1.44827118e-09 |
| Derive continue | waveform 0.0001 | 4/4 ; 1.03049938e-06 | 4/4 ; 1.05963685e-06 |
| Echo court | waveform 1e-05 | 4/4 ; 1.11754792e-06 | 4/4 ; 2.20023921e-06 |
| Filtre et niveau | waveform 0.0005 | 4/4 ; 0.000332128529 | 2/4 ; 0.00157779504 |
| Filtre suiveur | envelope 2.5 | 4/4 ; 0.275530389 | 4/4 ; 0.358557189 |
| Limiteur de cretes | waveform 1e-05 | 2/2 ; 0 | 2/2 ; 0 |
| Modulation en anneau | waveform 1e-06 | 4/4 ; 5.69404704e-08 | 4/4 ; 5.6267517e-08 |
| Panoramique mobile | waveform 1e-06 | 4/4 ; 0 | 4/4 ; 0 |
| Peigne resonnant | waveform 0.0001 | 4/4 ; 1.65635604e-05 | 4/4 ; 2.02577197e-05 |
| Quantification | waveform 1e-06 | 2/2 ; 5.99329292e-07 | 1/2 ; 0.000130629505 |
| Reduction cadence | waveform 1e-06 | 2/2 ; 0 | 2/2 ; 0 |
| Saturation compensee | waveform 1e-05 | 2/2 ; 2.08550902e-07 | 2/2 ; 2.07742339e-07 |
| Transposeur | waveform 1e-05 | 2/4 ; 0.719272687 | 2/4 ; 0.550504357 |
| Tremolo | waveform 1e-06 | 4/4 ; 1.20405653e-07 | 4/4 ; 1.20628163e-07 |

## Causes isolées et contre-épreuves, non intégrées

### Transposeur

Le DSP généré appelle `sc.pitchshift(4800, 16384, 0.00041666667675599456, ...)`
pour une fenêtre propriétaire de 0,1 s. La dérivation commune
`translator/derive.py::pitchshift` dépend de sa constante de traduction SR=48000.
Le constructeur SC 3.14.1 (DelayUGens.cpp, PitchShift_Ctor, L4983–5012) utilise
au contraire SAMPLERATE pour la taille et la pente des grains ainsi que du retard.
Rejouer la même dérivation, sans autre modification du programme ou de sc.lib,
à 44,1 kHz donne (4412, 16384, 0.00045330915600061417), à 96 kHz
(9600, 32768, 0.00020833333837799728). Les deux sorties statiques/à mix sec sont
exactes ; les deux scénarios mouillés divergents passent de 0,719272687 et
0,699026826 à 5,95931184e-8 et 5,81201831e-8 à 44,1 kHz, et de 0,550504357
et 0,547224201 à 5,80388001e-8 et 5,67258341e-8 à 96 kHz, seuil 1e-5.
Ce sont **des fabrications de diagnostic par taux**, pas un seul binaire multirate.
La capacité du retard fait partie du calcul à la compilation ; il faut résoudre
ce contrat dans le traducteur commun et qualifier le même binaire aux trois taux
avant tout épinglage. Pas de duplication de PitchShift ni de plafond inventé.

### Filtre et niveau

Le LPF officiel SC réalise état/coefficients en double, le port sc.lpf en simple
précision sur cette définition (même famille de cause que le rapport #336).
Contre-épreuve sur la **source exacte inchangée**, avec l’option officielle
`-double` seulement pour cet effet, déjà utilisée pour Coupe-bande. À 96 kHz,
gain seul et conjoint 0,00157779504/0,00156928774 → 8,07468198e-8/8,13689102e-8
(seuil 0,0005). 12/12 sur les trois taux, pire 8,20918702e-8. Les quatre cas
48 kHz ont été rendus de nouveau avec le même compilateur 2.95.5 pour contrôler
le changement proposé, sans modifier la campagne historique 2.79.3. Cela
n’autorise pas un changement global de précision ; la modulation, les identités
et la fabrication hôte restent à vérifier sur l’option retenue.

### Quantification

À 96 kHz un échantillon divergent, frame 59882 canal droit, entrée
0,13899452984333038, SC 0,13637202978134155 contre Faust 0,14161701500415802
(écart 0,005244985, score global 0,000130629505 > 1e-6). Le bloc 935 est en
transition. SC 3.14.1 BinaryOpUGens.cpp L4210–4222 (`round_ak`) accumule
`xb += slope` et conserve la valeur atteinte. Le traducteur interpole le
contrôle avec `sc.kr2ar`, qui calcule depuis la cible précédente sans cet
état accumulé. Les deux instructions sources générées par Round utilisent
localement la primitive **déjà existante** `sc.kacc` via la sélection du
port dans codegen, uniquement sur l’entrée kr de l’opérateur round à taux ar.
Aucun calcul de quantification changé, pas de nouveau UGen. Six comparaisons
(deux par taux) deviennent exactement identiques à scsynth, y compris toutes
les trames hors métrique ; celles à 48 kHz sont nouvelles pour cette proposition
et confirment l’absence de régression de ces deux scénarios. Il reste à qualifier
les cas amont des deux orientations ar/kr et kr/ar, les démarrages, ainsi que
les autres utilisateurs de Round. Ne pas remplacer globalement kr2ar.

## Bilan et limites

Les 20 contre-épreuves à 44,1/96 kHz sur les trois effets réutilisent les mêmes
20 références NRT, entrées et calendriers (dont 7 échecs de l’épingle). Elles
passent toutes. Les six contrôles supplémentaires à 48 kHz (Filtre et niveau et
Quantification) passent avant et après. Il en résulte 136/136 seulement **sur
les candidats locaux distincts**, dont un dépend encore du taux à la compilation.
Ce n’est ni une qualification du catalogue installé, ni une régression amont
complète, ni une preuve de coût CPU, d’automation hôte ou de conformité VST3.
Le catalogue conserve les 30 entrées natives (9 Acid + 19 Direct + 2 Low End) ;
aucun nouvel effet ni aucune option n’est admis. Pas de changement de source
propriétaire, pas de commit FaustCollision, pas de publication de binaire.

Les scores individuels, SHA256 des sources, PCM SC, sorties Faust, calendriers,
entrées et des contre-épreuves sont consignés dans
[`sc-vst-direct-rate-20261229.json`](sc-vst-direct-rate-20261229.json).
Empreinte SHA256 du JSON :
`94c0e0f142efd8564e0fc759786f44544c4537f820c802f24fa7106315571d5d`.

Les campagnes ont été exécutées dans le dossier local `direct-rate-proof` :
`sources.json`, `direct-compiled.json`, `44100.json`, `96000.json`,
`*-negative.json`, `48000.json`, `96000-canonical.json`,
`pitch-candidate.py`, `compare-candidates.py`, `quant-candidate.py` et
leurs sorties. Les candidats réutilisent l’architecture C++ de rendu amont et
les mêmes fonctions Faust ; aucun code de diagnostic n’est ajouté au moteur.


## Complément du 29 décembre — Round et PitchShift à fréquence initialisée

Contre-épreuves locales sur FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`,
SC-VST `bc1a4dfa30bc1822dfb346172d1579d138941b46`, SCMixer main
`dec0b34bb58db5fdcdef4eeb7b6fd46177617530`. Les PR #342 (précision ciblée de
Filtre et niveau) et #343 (liaisons Direct de maquette) sont déjà fusionnées.
Ce complément est un rapport, **aucune modification de la traduction embarquée**.

### Round : sélection déclarative de la rampe existante

Dans le candidat du traducteur commun, `codegen.py::arg` lit les champs existants
`kr_interpolate` et `kr_wrap` dans l'entrée de l'opérateur (`rec`) avant ceux
de sa classe (`e`). Pour le seul opérateur round, `kr_interpolate = false` et
`kr_wrap = { a = "sc.kacc", b = "sc.kacc" }`. Les entrées constantes et audio
ainsi que la sortie kr ne changent pas ; aucun changement du calcul qround.
SC 3.14.1 BinaryOpUGens.cpp L4210–4237 : round_ak **et** round_ka conservent
l'accumulateur après les 64 additions de pente. Le cas mixte couvre x audio et
pas kr (A2K et LFPulse), x kr et pas audio (A2K et Line), puis les deux orientations
avec constante ; cinq signaux du banc amont, trois réglages de fréquence,
démarrage immédiat et différé de huit blocs. SC 3.13 NRT / Faust 2.95.5 / g++14.2
-O2 48 kHz 64 frames, métrique amont (64 premières frames exclues).

| Cas | Ancien | Candidat |
|---|---:|---:|
| Round historique ar/ar + kr/kr | 10/10 | 10/10, source générée identique |
| Mixte, seuil 1e-6 de Round (diagnostic par canal) | 124/180 canaux, 10/30 jobs | 180/180, 30/30, score maximal 0 |
| Mixte, seuil 1e-5 du graphe (Line) | 10/30 jobs | 30/30, score maximal 0 |

Les 60 sorties avec entrée constante sont identiques entre les deux versions,
ainsi que les rendus ar/ar et kr/kr. Les scores maximaux des quatre autres voies
avant correction sont 0,00144728 ; 0,00168430 ; 0,0000857243 ; 0,00387430.
Le code généré des 18 autres Direct est strictement identique ; celui de
Quantification est exactement le candidat déjà testé en six scénarios ci-dessus.
Aucun nouveau rendu de ces six cas inchangés. SHA256 des 30 résultats mixtes :
`f4488c14ae341004619190453a4312bd5b1aa54333e0f442bfdf1694e5c45ef2`.

### PitchShift : un seul code, pas une fabrication par taux

Le candidat réutilise la fonction `sc.pitchshift` actuelle, ses quatre têtes, ses
interpolations et sa mémoire. L'argument constant de fenêtre propriétaire est
transmis par la table au lieu des trois constantes dérivées à 48 kHz.
Le calcul de PitchShift_Ctor (DelayUGens.cpp L4983–5012) est transféré à
l'initialisation, avec les primitives existantes du traducteur
`tmul` (troncature d'un produit double), `tceil` et la fonction officielle
Faust `ma.np2`. Pour une fenêtre w et sr = `ma.SR`, on obtient
`fs = (int(tmul(max(w,3/sr),sr))+2) & -4`,
`N = ma.np2(int(tceil(max(w,3/sr),3*sr))+3+blocksize)`,
`slope = 2/float(fs)`. Le délai est borné à la compilation par le même calcul
avec 192000 Hz, limite **déjà existante** de `ma.SR` (platform.lib L48–70 et
sc.lib dlymax), et l'adresse lue reste masquée par N-1 au taux courant. La
mémoire est donc dimensionnée au maximum pris en charge par cette bibliothèque,
pas une nouvelle restriction de réglage. Aucun taux hors de ce contrat n'est
qualifié.

Le calcul initial de stage en float `int(n/q)` peut manquer un changement de
tête après 16 777 733 frames à 44,1 kHz (q=1103, 380,447 s).
Même calendrier que SC, avec `ba.period(q)` et
`ba.pulse_countup_loop(3,1)` officiels ; la première frame est prise avec
`1'` et non le compteur global. La première version de ce changement de
calendrier inversait le sélecteur d'initialisation ; les six rendus mouillés
échouaient, corrigés en sélectionnant l'état initial quand `1' == 0`.
Le probe des deux expressions d'horloge effectivement compilées vérifie
18 000 000 frames à chaque taux, 16 319 / 14 999 / 7 499 changements de
tête aux indices et stages attendus, **zéro erreur**. Ce probe ne constitue
pas un rendu audio long.

Le même exécutable C++ généré par Faust 2.95.5, compilé g++14.2 -O2
-ffp-contract=off (SHA256
`fe6908e6968ba51f50c089705fe0f5404cf398f79ee34d8ad2b569f7201355b6`
pour la version précédant la correction d'horloge ; le résultat définitif est
identifié par ses empreintes de sources et de sorties ci-dessous), est initialisé
aux trois taux pour le banc Direct. Les huit références 44,1/96 kHz sont
réutilisées ; quatre nouvelles comparaisons 48 kHz avec le même banc et le
Faust actuel confirment l'absence de changement.

| Taux | Cas conformes (seuil 1e-5) | Pire score après |
|---|---:|---:|
| 44,1 kHz | 4/4 | 5,95931184e-8 |
| 48 kHz | 4/4 | 6,01182519e-8 |
| 96 kHz | 4/4 | 5,80388001e-8 |

Les huit sorties 44,1/96 sont bit-identiques aux contre-épreuves antérieures
par taux ; les quatre sorties 48 sont bit-identiques à l'épingle pour ce
nouveau rendu. Le cas amont case_PitchShift historique (cinq fenêtres/ratios,
dont ratio mobile kr/ar, cinq signaux) passe 5/5 jobs et 25/25 voies à 48 kHz,
sorties ancien/candidat bit-identiques. SHA256 de la bibliothèque locale
`cc20df2d8e3599b2c0a8c2b46ff2463ba15c76e00ca80315d90f015ef8a39f7e`,
du DSP `a1a0e2f3f8947f0d9a0d6f8683286ed757222efa632b21f94fca0cac2c5a88f6`,
des 12 résultats (SHA des entrées, références, calendriers et rendus)
`52d5dc8a37a5bde4318b3922a787b62304a2bed7b6827a8193ff1e178b16aae0`.
Le résultat amont 25 voies a pour SHA256
`6fed065d87ed893f941baeba2891b4143cf4612ceded30952f27ae9a493e58b3`.

### Coût et limites

Même outil Faust officiel measure_dsp_real<float> (taux de banc 48000),
g++14.2 -O3 -ffp-contract=off, CPU logique 2, blocs 64, 50 000 blocs
d'échauffement puis 50 000 mesurés, trois passages en ordre alterné,
signal synthétique du banc. Médianes des trois médianes, en µs/bloc
DSP isolé (fixe / contrôle aléatoire) et taille de la classe compilée :

| Effet | Ancien fixe / mobile | Candidat fixe / mobile | Octets ancien → candidat |
|---|---:|---:|---:|
| Quantification | 0,270 / 0,351 | 0,451 / 0,451 | 552 → 56 |
| Transposeur | 2,644 / 2,634 | 2,794 / 2,804 | 263 344 → 1 049 864 |

Le coût absolu augmente pour les deux candidats. Le banc Quantification
présente une variabilité notable (médianes individuelles ancien fixe
0,270/0,461/0,270 µs). La mémoire du Transposeur augmente d'environ 768 Kio
par instance stéréo, principalement par la capacité statique du délai au taux
maximal. Il n'y a ni nouvelle optimisation sélectionnée ni garantie de temps
réel. Aucune mesure de callback ou de charge d'un graphe complet.
Données locales `direct-rate-proof/round-regression` (defs, check.py,
check-catalogue.py, results.json, bench.log) et `direct-rate-proof/pitch-runtime`
(prepare.py, correction d'horloge explicite ci-dessus, check.py,
results-44100.json, upstream.py, clock.dsp, clock.log, bench-final.log).
Les tests amont complets, les autres fenêtres aux taux non historiques, la
modulation et les artefacts SDK restent à qualifier ; ni commit de
FaustCollision, ni épinglage, ni modification de catalogue, ni admission
supplémentaire. Les corrections doivent rester chez le propriétaire du
traducteur, pas une copie de sc.lib dans SCMixer.
