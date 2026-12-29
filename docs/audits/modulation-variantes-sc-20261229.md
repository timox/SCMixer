# Modulation des variantes SC traduites — qualification du 29 décembre 2026

Référence de code : `005063f22bb9f71b0662e4e536055cef844cfeb5` (SCMixer #334). Le catalogue natif de cette référence contient **30** DSP Faust (9 Acid, 19 Direct, 2 LowEnd). Les 44 variantes SC de la liste positive VST3 sont un autre ensemble ; une acceptation par `HostContent` ne prouve ni compilation ni fidélité. Le raccord de leur modulation au contrat hôte est actuellement refusé : aucun des essais ci-dessous ne change ce contrat, le générateur, un DSP propriétaire, le catalogue, les épingles ni les seuils. Les deux correctifs du traducteur restent des contre-épreuves locales.

## Méthode et résultats par variante

Vrais exports `hostModel` / `portableModel` à deux voies, SC 3.13, traducteur épinglé `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`, Faust officiel 2.95.5 Linux, g++ 14.2 `-O2 -ffp-contract=off`. Les métadonnées de contrôle proviennent de `ops[].controls` et des valeurs originales générées. Sélection des cibles numériques (`mxVarN`) uniquement ; `shape` et `design` de DigitalFilter sont structurels. Le modificateur `modulatedNativeFaust()` existant enveloppe la source générée originale ; pas de nouvelle implémentation DSP. Le pas continu est utilisé pour le **banc**, pas comme modification des métadonnées enregistrées. Les 12 variantes optimisées conservent les 134 sections générées par `native_biquads.lower`, `share_eq_branches` et `bind`, avec le même `NativeBiquad.h` et `-sts`.

Comparaison locale : même classe Faust originale pilotée par échantillon via l'oracle officiel `os.osc(17)` / `an.amp_follower_ar(0.01,0.1)`, profondeur ±8 % de l'étendue, toutes les cibles numériques par variante (Volume seul et Compressor vérifiés séparément), 1500 blocs de 64 à 44,1/48/96 kHz, entrée auxiliaire nulle/active/nulle, profondeur initiale nulle puis positive/négative/retour à zéro. Débit de signal synthétique stéréo, sans fichier musical ni périphérique. Comparaison des partitions 17+1+29+17 et 64, erreur max absolue et seuil 1e-5 ; énergies finies et effet de modulation non nul requis. Il s’agit d'une **équivalence de l'implantation de modulation**, pas d'une qualification générale du port SC→Faust ni d'un essai VST3. Toutes les partitions comparables sont exactement égales.

| Variante | Cibles | Sections | Cas conformes sur 6 (épingle actuelle) | Erreur max locale |
|---|---:|---:|---:|---:|
| `scmixer.volume` (plage 0–8) | 1 | 0 | 6 | 0 |
| `scmixer.compress` | 4 | 0 | 6 | 0 |
| `gfx.lpf` | 2 | 0 | 6 | 0 |
| `gfx.hpf` | 2 | 0 | 6 | 0 |
| `gfx.rlpf` | 3 | 0 | 6 | 0 |
| `gfx.rhpf` | 3 | 0 | 6 | 0 |
| `gfx.soft` | 2 | 0 | 6 | 0 |
| `gfx.tanh` | 2 | 0 | 6 | 0 |
| `sleet.dc` | 1 | 0 | 6 | 0 |
| `sleet.ring` | 1 | 0 | 6 | 0 |
| `sleet.bitcrush` | 1 | 0 | 6 | 0 |
| `sleet.shaper` | 1 | 0 | 6 | 0 |
| `scmixer.band` | 2 | 0 | 0 | 0.0012049675 |
| `scmixer.notch` | 2 | 0 | 6 | 0 |
| `scmixer.bell` | 3 | 2 | 6 | 0 |
| `scmixer.low` | 2 | 2 | 6 | 0 |
| `scmixer.high` | 2 | 2 | 6 | 0 |
| `scmixer.ladder` | 2 | 0 | 6 | 5.06639481e-07 |
| `scmixer.clip` | 1 | 0 | 6 | 0 |
| `scmixer.expand` | 4 | 0 | 6 (stimulus faible) | 0 |
| `scmixer.tremolo` | 2 | 0 | 6 | 0 |
| `scmixer.formants` | 3 | 0 | 6 | 0 |
| `scmixer.cubic` | 1 | 0 | 6 | 0 |
| `scmixer.djeq` | 4 | 8 | 6 | 0 |
| `scmixer.djvcf` | 7 | 4 | 6 | 0 |
| `scmixer.djcross` | 3 | 0 | 6 | 0 |
| `scmixer.djmonitor` | 2 | 0 | 6 | 0 |
| `scmixer.delay` | 3 | 0 | 6 | 0 |
| `scmixer.reverb` | 3 | 0 | 6 | 0 |
| `scmixer.chorus` | 4 | 0 | 6 | 0 |
| `scmixer.phaser` | 5 | 6 | 6 | 0 |
| `scmixer.autopan` | 2 | 0 | 6 | 0 |
| `scmixer.gate` | 4 | 0 | 6 | 0 |
| `scmixer.deesser` | 5 | 0 | 6 | 0 |
| `scmixer.freqshift` | 2 | 0 | 6 | 0 |
| `scmixer.resonz` | 3 | 0 | 6 | 0 |
| `scmixer.width` | 1 | 0 | 6 | 0 |
| `scmixer.mixwarmchannel` | 6 | 24 | 6 | 0 |
| `scmixer.mixwarmmaster` | 6 | 18 | 6 | 0 |
| `scmixer.mixorbitmanual` | 6 | 24 | 6 | 0 |
| `scmixer.mixorbitweb` | 6 | 24 | 6 | 0 |
| `scmixer.mixcr1604` | 6 | 12 | 6 | 0 |
| `scmixer.digitalFilter` | 4 | 8 | 6 | 1.49011612e-07 |
| `scmixer.maximizer` | 5 | 0 | Compilation refusée | — |

**Bilan de l'oracle Faust sur l'épingle actuelle : 42/44 variantes**, dont une nouvelle vérification simultanée des quatre commandes du Compressor (erreur exactement nulle). Expander est exact avec le signal au-dessus du seuil mais sans modulation effective ; l’essai faible (.001/.008/.03) est effectivement modulé et passe les six comparaisons. Band échoue lorsque les deux cibles bougent ensemble ; Maximizer échoue dès la compilation de la source originale. Les essais NRT supplémentaires ci-dessous montrent que quatre variantes GFX franchissent aussi leur seuil historique SC/Faust lors de certains balayages — ne pas confondre 42/44 avec une admission complète.

## Deux causes numériques isolées

### Maximizer (`scmixer.maximizer`)

FaustCollision génère la source `20b8d0f52230ecdbc95b48191be88175eae8d6a0e2849e2f7cd7601e42a53893` (SHA256). Le temps zéro explicite de `sc.lagud` est admis dans SuperCollider. L'expression `dec60(t)` / `dec60k(t)` contient déjà une sortie nulle pour t=0 ; le dénominateur nul dans l'autre branche fait échouer le repli de constantes Faust. Contre-épreuve locale : choisir un dénominateur non nul uniquement dans la branche non sélectionnée à t=0 (`select2(t == 0, t, 1.0) * SR` ou `srk`). Pas d'epsilon, de compensation, de bridage ou de seconde DSP. SHA256 sc.lib candidat `2d1e35ecd2de60369cd215c14d900fab93b5f9966c06aac7ce157788e6735cd5`.

- Cas amont `case_LagUD_zero`, 15/15 rendus SC/Faust conformes après correction, pire 7,624132e-5 (seuil .0003). Avant : échec de compilation. 30 sorties historiques `case_LagUD` et `case_Lag_kr` bit-identiques et conformes.
- Vrai SynthDef Maximizer stéréo original : 11/11 rendus NRT 48 kHz/64 (réglages défaut et bornes individuelles), score max 4,807633e-6 (seuil .0003). L'effet explicitement choisi conserve son action, aucune protection ajoutée ailleurs.
- Cinq commandes modulées simultanément, les six comparaisons LFO/enveloppe à trois taux sont maintenant exactement égales à l'oracle, partitions et neutralité initiale 0. Le candidat ne change pas la source DSP et ne qualifie pas encore un binaire hôte.

### Band (`scmixer.band`)

Fréquence seule ou largeur seule : 12/12 comparaisons initiales exactes. Ensemble : 0/6 conformes, pire .0012049675. Le C++ Faust normalisé réassocie `tan((pi/SR * f) * bw)` en `tan((pi/SR * bw) * f)` lorsque les deux signaux sont modulés. Désactiver globalement la normalisation n'est pas compatible avec le comportement original (erreur .0144882202 en comparant la variante NO_NORM à la version originale normalisée).

Contre-épreuve ciblée dans `bpfc`, circuit existant du traducteur : `t = tan(fmul(float(ma.PI / ma.SR), f) * bw)`, avec le `fmul` déjà fourni par sc.lib. La barrière d'arrondi conserve l'ordre de la multiplication originale ; pas de modification de l'équation du filtre. SHA256 sc.lib candidat `a1d9637c2f90bad1f77509df8364deee09d83ad61a92c334446d5d8069d67889`. Les six comparaisons au candidat original **et à l'original normalisé de l'épingle actuelle** ont erreur, découpage et profondeur initiale exactement 0. Aucune option globale ajoutée. Formants (trois cibles) requalifié sur ce candidat : 6/6 erreur 0 contre sa propre classe originale.

Régression amont : 15/15 `case_BPF`, toutes sorties bit-identiques ; 25/25 `case_MidEQ`, cinq sorties bit-identiques et 20 différentes, pire 0,000380109 inchangé à l'arrondi près (seuil 0,0008). La composition locale précédemment qualifiée des correctifs Acid réutilise `bpfc` dans Gorge (y compris constructeur) : **36/36** rendus Gorge à 44,1/48/96 kHz sur les mêmes références et calendriers, trois sorties bit-identiques, pire .00044538450 à 96 kHz (seuil .0025). Les 16 autres sources traduites de la campagne Acid n'appellent ni BPF, ni MidEQ, ni BPF constructeur ; il ne s'agit pas d'une nouvelle qualification des 16. Pas de nouvelle admission, le lot amont #1–5 demeure ouvert et la correction supplémentaire ne peut pas être embarquée en fork divergent.

Mesure ciblée Band : outil Faust officiel `measure_dsp_real<float>`, g++ 14.2 `-O3 -ffp-contract=off -mfma`, 48k64, 50k blocs échauffement puis 50k mesurés, trois passages alternés par version, CPU logique 2, runner partagé EPYC 9V74, profondeurs ±8 % de l'étendue, auxiliaire alimenté. Médianes en µs/bloc : original 0,590893→0,590892, LFO 1,532293→1,562360, enveloppe 1,562356→1,562355. Pas de gain revendiqué, coût LFO +~2 % sur ce runner, pas une borne RT.

## Contre-épreuve SuperCollider des crêtes et des seuils

Un calendrier des valeurs effectives calculées par l'oracle Faust au premier échantillon de chacun des 1500 blocs a piloté le **vrai SynthDef** original dans scsynth NRT 3.13. Les commandes `n_set` sont horodatées au milieu du bloc cible, convention NRT déjà qualifiée. Même signal, même durée et taux, fichiers Float32, aucun limiteur, seuil historique du traducteur par effet. La métrique est `tests.compare.score` par canal ; ci-dessous le pire canal par taux/source. La comparaison de la position de crête est aussi conservée. Ce sont des rendus de référence synthétiques et non une qualification matérielle.

| Effet | LFO 44,1 / 48 / 96 kHz | Enveloppe 44,1 / 48 / 96 kHz | Seuil SC | Cas conformes /6 | Crête max SC / Faust |
|---|---|---|---:|---:|---:|
| Band (candidat) | 0.001809082 / 0.001741362 / 0.002102787 | 0.0003306913 / 0.0003049237 / 0.0002517645 | 0.0025 | 6 | 62.3707 / 62.3753 |
| gfx.lpf | 0.01266899 / 0.002375256 / 0.00743088 | 0.0001323882 / 4.655373e-05 / 0.0001267641 | 0.0005 | 3 | 168.053 / 166.809 |
| gfx.hpf | 0.00963256 / 0.0007339539 / 0.006726587 | 0.0005259562 / 0.000119371 / 0.0001448199 | 0.0003 | 2 | 122.852 / 121.959 |
| gfx.rlpf | 0.002504175 / 0.008598605 / 0.0399303 | 0.001537443 / 0.006344403 / 0.04786069 | 0.034 | 4 | 12.6191 / 12.7643 |
| gfx.rhpf | 0.002892535 / 0.02961297 / 0.1191846 | 0.000508558 / 0.001474574 / 0.04623052 | 0.01 | 3 | 1935.4 / 1939.56 |

Band : 6/6 sous seuil, crêtes aux mêmes échantillons, notamment 62,37070/62,37531 (44,1k) et 39,57281/39,48900 (96k). GFX LPF / HPF / RLPF / RHPF : **12/24** sous leur seuil, les maxima RHPF dépassent 1935 (SC) et 1939 (Faust). Les crêtes ne sont pas un plafond ni une erreur que l'on masque par un limiteur ; elles existent dans le traitement SC d'origine. Leurs amplitudes diffèrent au-delà des seuils dans douze cas. L'oracle Faust exact ne suffit donc pas à valider ces quatre effets en modulation forte. La stabilité/continuité et la fidélité aux transitions de ces filtres restent à examiner, sans réduire les domaines de réglage par principe. CLIP reste strictement informatif. GFX Soft et Tanh originaux conservés, uniquement gain aval choisi par l'utilisateur.

## Empreintes des preuves locales

Commentaires de preuve : [#334 — inventaire](https://github.com/timox/SCMixer/pull/334#issuecomment-8169482543), [#334 — sections optimisées](https://github.com/timox/SCMixer/pull/334#issuecomment-8169547778), [#334 — premiers Volume/Compressor](https://github.com/timox/SCMixer/pull/334#issuecomment-8169210277). Fichiers bruts dans le workspace de qualification (chemins relatifs), SHA256 :

| Fichier | SHA256 |
|---|---|
| `translated-modulation-inventory/inventory.json` | `c445f451824d8b6d9ccd7547af5d0e99bce66fd40c0252ae1cd293a5ec7870a9` |
| `translated-modulation-inventory/results.json` | `c27daac0abb673db361ffb50fbf5ae8e559a1d495f9cae69c5ba9d1ea8f38f64` |
| `translated-modulation-inventory/biquad-pilot/remaining.json` | `5c877a9cafcb0b9e26dec078b7c6ccd1ee94aaec321140d1001194d6c3d37ec2` |
| `zero-lag-proof/results.json` | `b204f8f55400a4c3b2bec58b17bbc8d922c240e102db5f27536495aa774739c8` |
| `zero-lag-proof/max-results.json` | `1854d8cb3c7eb48f4c4d733c1fa67d2ac5af2f3ec973aa5bf9a5a67c09ddac5e` |
| `modulation-residual-proof/results.json` | `65b3ac6fb0f81e6d9193f49ec5bd54237bce23ac1c91df4d3a449a31404c0d57` |
| `modulation-residual-proof/compressor-results.json` | `272e349fd879b3e278f2aef25bddec48b32026072962b354119ed8c613edd663` |
| `modulation-residual-proof/band-run.log` | `78756d3627b63310dec118e83f461fabe8b2d7f1d6148de68e92678ec98fcb50` |
| `modulation-residual-proof/band-nrt/results.json` | `0ea6b1c16c41edc8972c09106fcc9c7cb65739e1adbb160c739e5ec1aec4f193` |
| `modulation-residual-proof/bpf-regression/results.json` | `a1dad1d42305bd05383d8322ef5598e7cadb1abf3f5c7005dcf4b976dd238e69` |
| `modulation-residual-proof/formants-results.json` | `6f1f96f260958f88c0e28f2048162f25239f253f8eb8ad1373ffdd53b242ab3f` |
| `modulation-residual-proof/gorge/results.json` | `ede5babe8a14790534bc99b73db1f1df9ab53d32e5123e4fc5618861eedf99d0` |
| `modulation-residual-proof/bench/results.json` | `1354b806f98f7693732613a7141e24432cc8e2ef605e49d34c6a8b03735327ea` |
| `modulation-residual-proof/filter-nrt-0/results.json` | `a2e8b8f7b94eaa1cde28b50e1fa17f04ee84fbede0587ef878373aa131d46693` |
| `modulation-residual-proof/filter-nrt-1/results.json` | `70843d60e5e682aa9520cb59c9be9f1a6535e3ac9b352a783b3aa84ae291f228` |
| `modulation-residual-proof/filter-nrt-2/results.json` | `35321e1bf81edc628376451bdbd65de5a7d822228dda1d44063881b3bd3fd405` |
| `modulation-residual-proof/filter-nrt-3/results.json` | `7bd8c0cd0d8c53409d5f4a4e02049cc3cdcf12cedc39ce2c0feacd5a335a9679` |

Le rapport ne copie aucun programme DSP dans le dépôt. La prochaine étape est l'acceptation/qualification des corrections communes dans le traducteur, puis un raccordement API/maquette/fabrication qui réutilise les zones existantes et vérifie leur identité. Le refus de création de PR amont supplémentaire ne doit pas être contourné. En attendant, aucune nouvelle admission ou élargissement du contrat de modulation n'est déduit de ces résultats. Aucun VST3 livré ni test Renoise ; aucune révision publiée.


## 29 décembre — cadence des contrôles des variantes traduites

Les précédents essais sur l'oracle Faust par échantillon ne suffisent pas à préserver la cadence des contrôles SuperCollider. Le vrai export Volume seul (domaine explicitement choisi 0–8×, source SHA256 `1a7eb188cd7728ee7d3a8aca09abde65f2b6bd204d42224bfa0d60d59d205111`) contient `sc.kr2ar(ctl_mxVar0)` ; cette fonction existante suppose une cible constante sur son bloc de contrôle de 64 frames. Une cible nativement modulée à fréquence audio enfreint cette hypothèse. Dans le port SC, les opérations audio/control-rate interpolent la cible précédente vers la courante (SuperCollider 3.14.1, `BinaryOpUGens.cpp`, `mul_ak`, L1746–1764 et 1867–1882). Le candidat local emploie uniquement la primitive existante `sc.a2k` **après** les bornes du circuit de modulation natif, à la frontière des contrôles traduits à cadence de contrôle : valeur de base + profondeur signée, bornes canoniques inchangées, puis maintien de la valeur au premier échantillon du bloc. Pas de modification de `sc.kr2ar`, du traducteur, des DSP source, de leur domaine ou des sources natives. La bibliothèque commune `sc.lib` utilisée est identique dans chaque cas (SHA256 `dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892`, FaustCollision épinglé df1fc95).

Sources exportées de SCMixer #334 (`005063f22bb9f71b0662e4e536055cef844cfeb5`), sclang/scsynth 3.13, Faust officiel 2.95.5, C++17 `-O2 -ffp-contract=off` ; 1500 blocs de 64 à 44,1/48/96 kHz, LFO17 Hz et enveloppe 10/100 ms, toutes les cibles de chaque effet, profondeur ±8 % du domaine réel puis zéro, auxiliaire absent/actif/nul. Stimuli synthétiques Float32 et vrai SynthDef non modifié, calendrier NRT au milieu du bloc cible selon protocole précédent. Même métrique et seuil par effet. Volume et Compresseur : les six calendriers et les six entrées de chaque effet sont byte-identiques avant/après, les mêmes références NRT sont réutilisées. Les neuf autres variantes sont nouvelles comparaisons SC de ce candidat seulement, pas de verdict avant/après à leur sujet.

| Variante | Conformes sur 6 | Score pire canal | Seuil historique | Erreur abs. max |
|---|---:|---:|---:|---:|
| Volume seul | 6 | 1.7631584e-07 | 0.0003 | 5.96046448e-07 |
| Compresseur (métrique enveloppe) | 6 | 0.199871904 | 1.0 | 0.353309125 |
| gfx.soft | 6 | 1.53128315e-07 | 0.0003 | 8.94069672e-07 |
| gfx.tanh | 6 | 1.73063508e-07 | 0.0003 | 3.12924385e-07 |
| sleet.ring | 6 | 5.051177e-08 | 0.0003 | 2.38418579e-07 |
| sleet.shaper | 6 | 7.04809867e-07 | 0.0003 | 1.31130219e-06 |
| scmixer.clip | 6 | 0 | 0.0003 | 0 |
| scmixer.cubic | 6 | 7.36104714e-08 | 0.0003 | 4.17232513e-07 |
| scmixer.djcross | 6 | 8.6625945e-08 | 0.0003 | 2.98023224e-07 |
| scmixer.djmonitor | 6 | 8.8905837e-08 | 0.0003 | 2.98023224e-07 |
| scmixer.width | 6 | 1.61942786e-07 | 0.0003 | 5.36441803e-07 |


Volume : **0/6 → 6/6** waveform (seuil 0,0003), pire score 0,0294221833 → 1,7631584e−7. Le Compresseur (source SHA256 `985be97c3c9dd1011f3f40efcabb68889f749b627f1af52d69478ad4404f4a7c`) passe déjà sa métrique historique d'enveloppe avant maintien, scores et sorties inchangés après maintien ; erreur absolue maximale 0,353309125, il ne s'agit pas d'une équivalence waveform. Les dix variantes évaluées en waveform passent 60/60 (pire Soft/Tanh/Ring/Shaper/Clip/Cubic/DJCross/DJMonitor/Width : 7,04809867e−7). Les 66 essais du candidat sont exactement identiques à l'oracle de la classe originale pilotée par valeurs maintenues, partitions 64 vs 17+1+29+17 et neutralité initiale (profondeur nulle) : erreur 0 ; toutes sorties finies et énergies non nulles. Aucune compensation interne GFX supprimée ; leur gain aval reste seul réglable conformément à l'arbitrage.

La prochaine étape doit conserver le **contrat de cadence de chaque contrôle**, réutiliser le même générateur de modulation natif après traduction, sans générateur concurrent ni modifier le contrat des 30 DSP natifs. Les voies optimisées et les autres variantes/UGen ne sont pas qualifiées par ce lot, notamment les quatre filtres GFX et les divergences déjà rapportées. Ni nouveau contrat API/maquette, ni épingle, ni admission, ni SDK, ni profil de coût. Ne pas introduire de temporisation, retry ou traitement de substitution. Les fichiers de génération sont partagés avec #332 : pas de modification concurrente pendant que son propriétaire travaille.

Fichiers de preuve locaux :

| Fichier | SHA256 |
|---|---|
| `translated-native-nrt-proof/case-0/results.json` | `23863e96add999f120795dd68eefdd107abca653a5911c165b8ec9fa67522151` |
| `translated-native-nrt-proof/case-1/results.json` | `7b7db961f34822b6b060fc996c8a90d541c41f259df687ac34a8b9aee41b1ac8` |
| `translated-native-nrt-proof/held-0/results.json` | `bf5140cb136e9b671c93cc1d034c48768f23fc4b25d1c3aefb40a32408e9e91e` |
| `translated-native-nrt-proof/held-1/results.json` | `f6b891d7721553e52ddb9ac18265df25e8d19f7621ddf7d1d00e9dc70a45cbf8` |
| `translated-native-nrt-proof/held-inventory-4/results.json` | `7660de71ee11c087c641456ef47a6c21177ff0f50794c4d17ed29e3095552d0b` |
| `translated-native-nrt-proof/held-inventory-5/results.json` | `20a14e99c58b1b112d95180311949821f865cbc6da992a7281d6cc6b9ce1b03d` |
| `translated-native-nrt-proof/held-inventory-7/results.json` | `0762cf2af52033e90d987b41acac146535d3d9a6aa49a83898dc8e93b26f8358` |
| `translated-native-nrt-proof/held-inventory-9/results.json` | `bbabb0a5aa4e44831fd764baa38c5d5102b2fdea6f3bf47d21b22909692a5023` |
| `translated-native-nrt-proof/held-inventory-16/results.json` | `c0174a2d2cd2697c7d882bc78239b44927d0f2b996ab49ee5f6cf606fa017178` |
| `translated-native-nrt-proof/held-inventory-20/results.json` | `5ecb108a550af94412006c6c1701b39807b92732b65210104372d83dab8f0938` |
| `translated-native-nrt-proof/held-inventory-23/results.json` | `17128670a7aeb4ef9019863ec21707b1ce1f0547b4083e6097be985d25c18f33` |
| `translated-native-nrt-proof/held-inventory-24/results.json` | `88c087cd514a9487ebdc2d657c583245fda3f5813074fd07b15e5a0207c3f24f` |
| `translated-native-nrt-proof/held-inventory-34/results.json` | `c4d3f66fbfc9ef8b7eed389484cc52a8b304a1b1958cd250a5858dc7a8a88750` |


## 29 décembre — 15 variantes traduites supplémentaires, références SC réelles

Même banc que la section précédente, mêmes sources issues de l'export SCMixer `005063f22bb9f71b0662e4e536055cef844cfeb5` et du traducteur commun `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`, scsynth 3.13 NRT, Faust officiel 2.95.5, C++17 -O2 -ffp-contract=off. Le modificateur local maintient la valeur canonique via `sc.a2k` après les bornes, sans changer le DSP propriétaire. Six rendus par variante (LFO 17 Hz et enveloppe 10/100 ms, 44,1/48/96 kHz, 1500 blocs de 64, profondeur signée ±8 % du domaine, pas de discrétisation supplémentaire dans ce diagnostic). Les mêmes calendriers et entrées servent aux contre-épreuves ; le NRT applique les commandes au milieu du bloc prévu. Aucun seuil changé.

| Variante | Métrique historique | Seuil | Cas conformes / 6, épingle actuelle | Pire score |
|---|---|---:|---:|---:|
| sleet.dc | waveform | 0.0003 | 6 | 6.273263067e-6 |
| sleet.bitcrush | waveform | 0.0003 | 6 | 1.784731871e-5 |
| scmixer.notch | waveform | 0.0003 | 6 | 3.556657191e-6 |
| scmixer.ladder | waveform | 0.02 | 6 | 0.009568977197 |
| scmixer.expand | envelope | 1 | 6 | 0.2158344585 |
| scmixer.tremolo | waveform | 0.0003 | 6 | 1.662497007e-7 |
| scmixer.formants | waveform | 0.0025 | 6 | 9.206324075e-5 |
| scmixer.delay | waveform | 0.0003 | 2 | 0.001923777729 |
| scmixer.reverb | waveform | 0.0003 | 0 | 0.0006465811231 |
| scmixer.chorus | waveform | 0.0003 | 6 | 2.799986792e-6 |
| scmixer.autopan | waveform | 0.0003 | 6 | 2.240016954e-7 |
| scmixer.gate | envelope | 2.5 | 6 | 3.934853331e-6 |
| scmixer.deesser | envelope | 1 | 6 | 2.41151615e-6 |
| scmixer.freqshift | waveform | 0.0003 | 2 | 1.402978248 |
| scmixer.resonz | waveform | 0.02 | 6 | 0.004719726341 |

Bilan épingle actuelle : **76/90**, soit 58/72 waveform et 18/18 envelope ; 12 variantes sur 15 passent leurs six essais. La première série Expander (six rendus supplémentaires à niveau fort) ne modulait pas le signal (delta d'énergie nul) : elle est exclue du bilan. Le stimulus faible de la preuve antérieure est réutilisé (amplitudes 0,001/0,008/0,03), six nouvelles références SC et énergie de la différence modulé/non modulé 50,605 à 54,799. Toutes les variantes retenues ont une énergie de différence non nulle à chacun des six essais, sorties finies ; Gate reste un effet faible sur ce stimulus. Les partitions 64 contre 17+1+29+17 sont exactes. Ladder conserve un écart maximum de 1,16229057e-6 contre l'oracle Faust et une neutralité initiale de 2,68220901e-7 (sous le seuil numérique antérieur 1e-5, **non bit-identique**) ; les 84 autres cas ont erreur oracle et neutralité initiale exactement nulles. Les métriques envelope n'impliquent pas équivalence waveform.

### Trois causes et contre-épreuves isolées

* **Delay / Comb** : dans le code officiel SuperCollider 3.14.1, DelayUGens.cpp, `FilterX_perform` (L3754–3802), le délai et le coefficient de feedback avancent leur état flottant avant la lecture lorsqu'un contrôle change. La rampe actuelle `dsampm_k` repart de la cible antérieure. Réutilisation locale de `gacc_phase` de la PR amont Pluck #3 (phase avant, condition délai ou decay modifié), uniquement dans la fonction `comb` existante pour le délai, sans changer `dsampm_k` partagé ni le DSP source. Le changement délai seul donne 6/6, pire 2.421909786e-7 ; feedback seul 2/6, pire 0.001923778049 ; les deux 6/6, pire 2.140929653e-7. Le délai seul suffit et constitue la contre-épreuve minimale. Sur les trois cas amont historiques CombN/L/C, 45/45 rendus SC réels (15 chacun, 48 kHz) conformes au seuil 1e-4 ; les 45 sorties Faust anciennes et candidates sont identiques échantillon par échantillon, pire score 1.85910074024e-7. Ce n'est pas une qualification complète des transitions de toutes les voies Comb.
* **Reverb / FreeVerb** : première divergence à l'échantillon 1115 (peigne de longueur 1116), canal droit ; l'impulsion de constructeur vaut 0,42 × 0,015 × 0,33 sur ce stimulus. Le constructeur SC FreeVerb exécute `FreeVerb_next(unit, 1)` (ReverbUGens.cpp L138–205). Réutilisation du même peigne et de l'historique de constructeur déjà étudiés pour FreeVerb2, avec la valeur d'entrée initiale dans ce cas de vrai graphe. Pire score 0.0006465811231 → 5.054433617e-8, 0/6 → 6/6. Le cas amont mono historique (15 références existantes) reste bit-identique, pire score 3.07491528385e-38. L'entrée à la construction n'est pas en général équivalente au premier échantillon de traitement ; avant toute correction générique, propager la valeur constructeur via le contrat existant `in_ctor` et qualifier les autres voies. Cette contre-épreuve ne publie ni ne remplace la PR FreeVerb2 dont l'ouverture a échoué.
* **FreqShift** : coefficients Hilbert dérivés à 48 kHz par le traducteur, même cause que le cas Orbite de #333. Réutilisation exacte du helper de dérivation `runtime_freqshift_coef` déjà étudié et des tuples dérivés dans les sorties générées, aucune source DSP propriétaire modifiée. Les références multirate existantes de ce lot donnent 2/6 → 6/6, pire 1.402978248 → 9.33182139e-8. Pas d'option globale `FAUST_SIG_NO_NORM` ni de seconde implémentation. La preuve des 96 coefficients sur huit taux de #333 n'est pas rejouée.

Les trois contre-épreuves locales séparées donnent 18/18, oracle de leur classe originale corrigée, partition et neutralité initiale exactement nuls. Cela porte **le bilan par variante (candidats séparés) à 90/90**, non à une qualification d'un arbre commun fusionné. Aucun nouveau contrat API, maquette, compilateur distribuable, SDK/VST3, profil temps réel, admission ni modification de l'épingle ; les voies biquad optimisées et les quatre filtres GFX restent à qualifier séparément contre SC. Les corrections générales doivent passer par le traducteur commun, avec revue amont, pas de copie dans SCMixer. GFX Soft/Tanh conservent leur source et uniquement le gain aval réglable. Aucune écriture sur les branches concurrentes.

Empreintes des preuves locales (dossiers sous `translated-native-nrt-proof/`, fichier `results.json` sauf mention contraire) :

| Répertoire | SHA256 |
|---|---|
| held-inventory-6 | `1ab11b75c830772c567903cd26578fb0ef9dd750db8d1436946ba1f320dfc22f` |
| held-inventory-8 | `d5f81f54af7be89c5e20c093993f33acbb95266fe5943e359c9c05fbf3d27c73` |
| held-inventory-11 | `233a0b106dbc9addc7a28061dad08b89b5a8639b4b5836311252d6baccfcb2cb` |
| held-inventory-15 | `fcba3fffd23f7e044c427be484a7a9b44a3f96483247c6d55bdaaeafd06ac5d5` |
| held-quiet-17 | `3ef95328a8d15df08b36c861faff62c788a02fa1f02f2f2aed38aae7754c2433` |
| held-inventory-18 | `7399f0def13ec620905f8c5e16afb3b408192e8a6d9743f3b42eca76bcf2919a` |
| held-inventory-19 | `c5a6fed8ac34954bada0c1c767b76b181edeaec657b474932294e213b852e4cf` |
| held-inventory-25 | `8cab933939c8c1862aa4c33102591bd05b274b50e41d9b9db80de9f3df74654e` |
| held-inventory-26 | `11fc64dafbd3ad600b524695d32ef0c88a2d327d81586d1e39896970475aaa54` |
| held-inventory-27 | `e931cfd750840889c2375bf07f5498402291b73088e67ed6e474625b92d10782` |
| held-inventory-29 | `33bed1672fb4df4ffaa380974d8f4c0192a6452e336cc8d35884f3510a5f762a` |
| held-inventory-30 | `2163dff992c1a344db69b5916e4de46585e1312ddce7e0d9e0a625aa08c7c561` |
| held-inventory-31 | `169bff1d67306a5a6bef2f6e5cdd72da78acc589befd213137ff4e012d55a595` |
| held-inventory-32 | `6ffeeaf8fc76fae9dcb78f7a0a2746b671d9e07dbc92b74f7b1f0c6e1fd216da` |
| held-inventory-33 | `33921fa22bb755193f134a87fc7d784c1a9a5e0018a92f7575409364cd16d38e` |
| residual-25-delay | `c2d5a9cfa568c105e17cddf595c19c880c60f7680d44c7b7e946cdd2dba4be55` |
| residual-25-feedback | `f8e5ba375d2b4c056d490bb5aec8885c67272dcf44da0a2cf85203913b650a80` |
| residual-25-both | `cbf84d654c81c6d0540274088aaefddbb047e216aa17e57cdd18bc442c0a6ce7` |
| residual-26-both | `f4669704c2f75ae235d5b21f2e451f09bddd03e7663a5fcb0874f9ea1e8e8ee1` |
| residual-32-both | `fae9ba68c83b0cbd812e89e37aa64e969bbe33b4bf98436d8a2a8e7ab96e627b` |
| comb-historical/cases.json | `aa0628daff95e43d1179ef4484e8cbe1e005326c32f0debde088d0294e2a21f0` |
| freeverb-historical/cases.json | `39cc8471892a86907945ffe88ae34383bf67f3c1f49a3548d6a36cd742cb8265` |

## Douze variantes à sections de filtrage optimisées : fréquence et état constructeur

Série complémentaire au bilan des 15 variantes ci-dessus, sans nouveau rendu des
44 variantes de la première campagne lorsque la preuve existait déjà. Il s'agit
de 72 comparaisons avec de vraies références SC 3.13 NRT (12 variantes × LFO /
enveloppe × 44,1 / 48 / 96 kHz), depuis les mêmes exports HostContent #334,
le traducteur épinglé df1fc95, Faust officiel 2.95.5 et g++ 14.2
(-O2 -ffp-contract=off). Les règles de contrôle à cadence 64, les calendriers,
références, seuils et signaux d'entrée sont conservés. 1500 blocs de 64,
LFO 17 Hz, enveloppe 10/100 ms, profondeurs signées de 8 % du domaine
choisies pour ces essais. Les contrôles de structure (shape/design) restent
exclus. Comparaison par canal, les deux doivent satisfaire le seuil historique.

### Fréquence réelle : deux chemins distincts

La section de filtrage existante NativeBiquad.h (blob
`4e391e6c945dd4dc8c4c5e43c2`) calcule ses coefficients avec
`w = 2*pi*frequency/48000` malgré l'initialisation à la fréquence du modèle.
Contre-épreuve locale strictement limitée à transmettre cette fréquence à
la section existante, récurrence et interpolation inchangées : 22/72 → 50/72,
24 rendus à 48 kHz exactement égaux aux précédents. Ce n'est pas une nouvelle
implémentation DSP ni un correctif publié.

Quatre variantes utilisant également des coefficients BEQ statiques restent
hors seuil. Dans la dérivation du traducteur, `_SDUR=1/48000` intervient
avant compilation. Les tuples de coefficients statiques sont redérivés à la
fréquence de chacun des trois essais par le helper existant, sans changer de
formule : 8/24 → 24/24 pour ces quatre variantes. Il s'agit d'une
contre-épreuve **compilée séparément par fréquence**, pas d'une solution pour
un binaire hôte qui doit changer de fréquence à l'initialisation. La correction
générique doit être effectuée dans le traducteur commun, en préservant la
précision et les valeurs statiques historiques à 48 kHz.

| Variante | Épingle / sections actuelles | Fréquence section | Contre-épreuve ciblée | Pire score final |
|---|---:|---:|---:|---:|
| Bell | 2/6 | 6/6 | 6/6 | 0 |
| Low Shelf | 2/6 | 6/6 | 6/6 | 3.1072931e-10 |
| High Shelf | 2/6 | 6/6 | 6/6 | 0 |
| DJ EQ | 2/6 | 6/6 | 6/6 | 0 |
| DJ VCF | 2/6 | 6/6 | 6/6 | 1.0091638e-7 |
| Phaser | 2/6 | 6/6 | 6/6 | 4.5193192e-5 |
| Warm Channel | 2/6 | 2/6 | 6/6 | 9.0899729e-7 |
| Warm Master | 2/6 | 2/6 | 6/6 | 7.2415043e-6 |
| Orbit Manual | 2/6 | 2/6 | 6/6 | 9.08424e-7 |
| Orbit Web | 2/6 | 2/6 | 6/6 | 1.1423227e-6 |
| CR1604 | 2/6 | 6/6 | 6/6 | 6.8477306e-7 |
| Digital Filter | 0/6 | 0/6 | 6/6 | 3.7914326e-5 |

### Digital Filter : SampleRate.ir et propagation de l'entrée constructeur

Le SynthDef réellement exporté utilise
`tan(pi*min(LagUD.kr(hz,...)/SampleRate.ir(),0.499))`, puis des cascades
de quatre SOS par canal. Le mapping actuel FaustCollision de SampleRate.ir
émet 48000.0 (`u293` dans le programme traduit) ; la seule substitution
diagnostique `float(ma.SR)` conserve la limite 0,499 de la source.
Avec cette substitution, les six comparaisons du canal gauche passent
(maximum 3.28145795e-5), mais celles du canal droit restent hors du seuil
0.0003 : pire 0.0518384468. À 48 kHz, LFO 0.00904695806 et enveloppe
0.04968679. L'écart initial est également présent avec `sc.sos_k`
Faust non abaissé vers NativeBiquad : ce n'est pas un défaut propre à
l'optimisation.

Instrumentation du SynthDef existant : ajout de dix sorties de sondage à
son Out, aucun nœud DSP d'origine changé. Les 6400 premiers échantillons des
sorties originales instrumentées/non instrumentées correspondent exactement
pour chaque moteur. À 48 kHz, entrée droite 0,42 et premier SOS
`u323` 0.218851089 bit-identiques sur toute la fenêtre ; divergence au
deuxième SOS `u349` dès le premier échantillon, SC 0.1067585126 contre
0.1708516032. Sortie droite initiale 0.0061688125 contre 0.036723763.
Le canal gauche a une entrée constructeur nulle dans ce stimulus et
reste exact.

Le constructeur officiel SC 3.14.1 (FilterUGens.cpp L3087–3109,
SOS_Ctor/SOS_next_1, puis SOS_next_k L3138–3178) exécute une itération
depuis un état nul avec l'entrée disponible **à la construction**, comme
In_Ctor (IOUGens.cpp L627–650) en amont. Pour une cascade, le SOS suivant
doit recevoir la sortie constructeur du prédécesseur, et non son premier
échantillon de traitement. La valeur initiale ne coïncide qu'au premier
SOS pour ce cas. Le `c0 = (x, cs, 0, 0, 0, 0):bq` de `sos_g` et
la section abaissée initialisent tous deux depuis le premier signal de
traitement, d'où cette divergence.

Une formulation diagnostique de la même récurrence `sos_g` passant
explicitement la valeur constructeur, avec propagation des huit nœuds
de la cascade via `sc.initv` / `sc.fmul`, a dépassé le timeout de
compilation Faust (120 s pour la première classe) : aucun résultat audio
ne lui est attribué. Pour isoler la cause, la section SOS **déjà existante**
a été utilisée localement avec uniquement son état initial alimenté
depuis la sortie constructeur de son prédécesseur (a0 × entrée
constructeur) ; aucune récurrence ni filtre supplémentaire, aucune
publication de ce diagnostic C++. Les appels des huit sections sont les
appels existants du code généré, dans leur dépendance réelle. Le premier
SOS utilise l'entrée constructeur de ce stimulus, pas une hypothèse
générique sur tous les graphes.

Les six comparaisons deviennent conformes contre les **mêmes** références,
entrées et calendriers (SHA exacts contrôlés), pire 3.79143259e-5.
Écart maximal de la sortie du premier bloc droit 1.78813934e-7 à 44,1 kHz
et zéro à 48 et 96 kHz. Oracle numérique de la classe originale corrigée
pilotée sur les ticks : maximum 1.49011612e-7 ; partitions 64 contre
17+1+29+17 et neutralité initiale exactes, 6/6 sorties finies, énergie
de modulation non nulle. L'erreur après bloc 100 n'est pas modifiée
(pire absolu 9.11951065e-6). Il faut une propagation constructeur
générale par le contrat `in_ctor` existant **dans le traducteur**, suivie
de la qualification des autres configurations de SOS. La contre-épreuve
utilise la section optimisée existante uniquement pour démontrer la cause ;
elle ne constitue pas l'implémentation retenue d'une DSP supplémentaire.

Bilan des douze variantes : **72/72 sur les contre-épreuves locales
séparées**, 22/72 sur le chemin actuel. Avec les 11 puis 15 variantes des
lots précédents, les 38 variantes déjà étudiées ne doivent pas être
confondues avec un candidat commun requalifié ni avec les 30 DSP natifs
du catalogue. Aucun changement de programme source, seuil, catalogue,
profil, épingle, code livré ou ABI. Aucun VST3/hôte/Renoise qualifié
par ce lot. Les quatre GFX de la preuve de précision précédente, Band
et Maximizer conservent leurs limitations et exigences de correction
propres. GFX Soft et Tanh originaux : gain aval uniquement.

### Empreintes

Les répertoires sont dans `translated-native-nrt-proof/`. Le résumé JSON
des 72 cas inclut SHA de chaque rapport de référence et de chaque
contre-épreuve de fréquence ; le cas Digital Filter est complété par
les trois résultats séparés ci-dessous.

| Fichier | SHA256 |
|---|---|
| biquad-rate-summary-complete.json | `9a9d427b6087460d6b8755d4459569d134a4f0ba6ea1c58d293a007f57d49266` |
| digital-rate-native/results.json | `e4610510889925825345f307438283d585cc39bf6daa6ea3cb620db6c057b557` |
| digital-rate-faust/results.json | `06c0c26b7ddeb17a6e8a91e90a9d75ba142b743efb5d1d6aa9703a3f2dcbf013` |
| digital-probe.log | `4bb43280888f30ffc29f4e2daaf01322862c867596ec1d807fe6b3c897314b30` |
| digital-ctor-native/results.json | `9b205dd5a738ffd8a8fbb527a5a442856e9616512a3316a4ad9380f9f7ded403` |

Mesure isolée complémentaire du Digital Filter : outil officiel
`measure_dsp_real<float>` adapté à 48 kHz, blocs 64, g++14.2 -O3
-ffp-contract=off, cœur logique 2 EPYC9V74, trois séries alternées,
50 000 blocs de chauffe et 50 000 mesurés par classe et passage (18 mesures).
Deux véritables exécutables de SHA distincts, mêmes contrôles et mêmes
signaux synthétiques du banc. Médianes des médianes de débit converties en
µs/bloc, avant/après la seule correction constructeur (fréquence déjà
corrigée des deux côtés) : original 14.131 → 14.261, LFO
14.492 → 14.752, enveloppe 14.852 → 15.043. Surcoût observé de
0,13 à 0,26 µs/bloc (0,9 à 1,8 %), sur runner partagé ;
pas de profil sélectionné, pas de mesure callback, garantie temps réel ni
conclusion sur le coût d'une future correction Faust pure.
`digital-bench/results.json`, SHA256
`450d8e804df1fef70d6f7898e98a2296ad0c8cf0c4bdba56a7e47f20f09164a0`.


## Cadence des contrôles des DSP SC-VST déjà admis : mélange et drive

Les preuves précédentes des 30 natifs (oracle Faust piloté par échantillon)
ne démontrent pas la parité avec la cadence originale de SC-VST. Le module
`bind_direct.py` (blob `cf4fb350bc35139432377bc0667d5af5bd694508`)
remplace les In.kr des macros physiques par des Control kr. La fonction
existante `sc.kr2ar` suppose une cible constante sur chaque bloc de 64 ;
elle interpole la précédente vers la courante. Dans le vrai programme
Écho court, la voie traitée utilise `sc.kr2ar(ctl_melange)` tandis que la
voie sèche utilise `sc.kr2ar(sc.a2k(1 - ctl_melange))` (nœuds u8/u9/u10).
Même structure dans Modulation en anneau. Une valeur audio-rate injectée
directement par le modificateur Faust aux deux voies peut casser la
complémentarité des gains. Squelch utilise également le contrôle drive
directement dans `sc.kr2ar`. Référence SC 3.14.1 `BinaryOpUGens.cpp`,
`mul_ak` L1746–1764 et L1867–1882 : interpolation d'une cible kr du bloc.

Candidat diagnostique : employer seulement la primitive commune déjà
existante `sc.a2k` après les bornes du modificateur de **la cible étudiée**
(melange ou drive), sans modifier ni recopier le programme d'origine,
la bibliothèque sc.lib, le gain compensé, le seuil, le domaine, le pas
ou le traitement. LFO et enveloppe sont toujours les fonctions Faust
officielles os.osc et an.amp_follower_ar, calculées en audio-rate ; seule
la valeur appliquée au contrôle kr est maintenue. Ne pas modifier
globalement `kr2ar`, la modulation des contrôles natifs Faust ou
choisir une autre DSP.

### Preuve

Les classes d0 des exports réels #331 (LFO et enveloppe) sont réutilisées
sans modification : le fichier générateur `faust-dsp.js`, blob
`2b74c5d162615771f033bca0854c0d6054561f4b`, est toujours identique
dans SCMixer main `fe2adfbdeb91bd8d75cea0b5e7b1188ff68592fb`.
Sources SC-VST bc1a4dfa, traducteur df1fc95, sc.lib identique SHA256
`dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892`.
Les SHA des trois programmes d'origine et SynthDefs sont égaux aux
rapports de qualification historiques ; aucun DSP source édité. Les
classes candidates proviennent du même modificateur existant avec
uniquement l'insertion locale de a2k sur la cible étudiée. Faust
officiel 2.95.5, -single -ftz 2, g++14.2 -O2 -ffp-contract=off,
SC 3.13 NRT réel. Le renderer commun `render_direct_reference.scd`
(blob `86e2325fe0b250f058f8ad69536aa94caf570434`) reçoit le calendrier
physique au milieu du bloc prévu, même entrée et même SC pour les deux
classes. La première tentative NRT a échoué avant rendu (In non installé,
chemin explicite des modules non transmis) ; les résultats invalides
sont exclus. Le lancement corrigé réutilise les sorties LFO déjà
calculées et les modules SC déclarés par le banc existant, sans
traitement de secours.

1500 blocs64 à 44,1 / 48 / 96 kHz par cas ; entrée stéréo constante
0,25/-0,375 pendant les 450 premiers blocs, puis multisinus.
LFO 17 Hz ; enveloppe auxiliaire 10/100 ms, entrée absente, active,
puis nulle. Melange base 0,3, profondeur +0,25/-0,25/0 ; Echo court
fixe dureeMs=10, anneau fixe porteuseHz=20. Squelch drive base 12,
profondeur +10/-10/0, autres profondeurs nulles, phase hôte mobile
commune 140 BPM (positionné, phase au bloc). Tous les contrôles de
transport restent hors des cibles de modulation. Les classes existantes
et candidates reçoivent les mêmes valeurs de base et de profondeur ;
le calendrier SC est calculé par les classes Faust officielles de
l'oracle, à la première trame du bloc. Pas de nouvelle limitation.

| Effet, scénario | 44,1 kHz avant → après | 48 kHz avant → après | 96 kHz avant → après | Seuil waveform |
|---|---:|---:|---:|---:|
| Écho court LFO | 0.0154574451 → 2.06518862e-7 | 0.0143354392 → 2.09295508e-7 | 0.00751734174 → 3.12041609e-7 | 1e-5 |
| Écho court enveloppe | 0.00157798323 → 1.79367760e-7 | 0.00152688252 → 1.81700183e-7 | 0.00100731385 → 2.57315215e-7 | 1e-5 |
| Anneau LFO | 0.0141881169 → 1.93862034e-7 | 0.0132044201 → 2.00256562e-7 | 0.00667140724 → 1.97293139e-7 | 1e-6 |
| Anneau enveloppe | 0.00139820070 → 2.04186502e-7 | 0.00163371498 → 2.05568654e-7 | 0.00111191353 → 2.05187731e-7 | 1e-6 |
| Squelch LFO | 0.0441786941 → 0.00172733488 | 0.0419057307 → 0.00161531299 | 0.0195111484 → 0.00102612124 | 0.02 |
| Squelch enveloppe | 0.00163759569 → 0.00163682853 | 0.00154648923 → 0.00154353409 | 0.000981324951 → 0.000976460141 | 0.02 |

Bilan **4/18 → 18/18** sur ces cibles isolées. Démonstration indépendante
du score global : Écho court, blocs 20–449 (retard rempli, sec et retardé
égaux), erreur maximale à l'identité entrée/sortie 0.0142836571 avant,
2.98023224e-8 après, 2.08616257e-7 maximum SC. Il ne s'agit pas d'un
gain volontaire ni d'un limiteur : le mélange seul modifiait le niveau
d'une entrée constante. On ne teste pas l'identité entrée/sortie de
l'anneau ou de Squelch (traitements qui modifient normalement le signal).
Les écarts Squelch ne sont pas nuls ; maximum absolu candidat .0154333115,
le verdict reste celui du seuil historique. Toutes les sorties finies,
partitions candidat 64 vs 17+1+29+17 exactement identiques. Contrôle
distinct à profondeur nulle dès init (240 blocs, trois taux et deux
sources par effet) : les 18 sorties des classes avant/après ont un
écart 0, mêmes sliders/noms/domaines/pas/valeurs par défaut déclarés
dans les en-têtes C++ (symboles internes de zones exclus).

### Mesure de coût et suite

Banc officiel `measure_dsp_real<float>` avec la même adaptation
BENCH_SAMPLE_RATE 48000 déjà utilisée, blocs64, 50 000 de chauffe puis
50 000 mesurés, 3 passages tournants (36 mesures), g++14.2 -O3
-ffp-contract=off, cœur logique2, EPYC9V74. Même bruit du banc et
mêmes commandes fixes de base/profondeur par couple, donc modulation
interne active ; Squelch hostPhase fixe pour cette seule mesure.
Médianes des médianes en µs/bloc :

| Effet | LFO avant → après | Enveloppe avant → après |
|---|---:|---:|
| Écho court | 1.302 → 1.963 | 1.552 → 1.542 |
| Anneau | 2.674 → 2.694 | 3.025 → 3.455 |
| Squelch | 8.593 → 8.543 | 9.064 → 8.853 |

Variation importante sur runner partagé (Écho LFO avant
1.963/1.252/1.302, après 1.252/2.053/1.963), aucun gain CPU revendiqué
ni profil sélectionné ; pas de mesure callback ni garantie RT.

La preuve complète du contrat doit provenir de la cadence des
contrôles **déjà identifiée** lors de la liaison SC-VST et du
traducteur commun, pas d'une nouvelle liste d'exceptions par effet.
Il faut qualifier toutes les cibles et transitions restantes dans ce
chemin, préserver les sources Faust natives, l'identité des modèles
historiques, les options par effet et le routage auxiliaire existant.
Le générateur et le catalogue sont partagés avec la PR #332 ; coordination
[consignée](https://github.com/timox/SCMixer/pull/332#issuecomment-8174308779).
Aucune modification concurrente de ces fichiers, aucune correction
publiée ni admission, épingle, qualification des autres effets,
fabrication hôte ou VST3. Les autres causes amont restent indépendantes.

Données locales sous `direct-rate-proof/` :

| Fichier | SHA256 |
|---|---|
| native-mix-cadence/results.json | `011a89d0265d29b304f601624a763721362e8178610d778931c7bbb1f81bfb4c` |
| native-ring-cadence/results.json | `69211dc781c732d5f978e186dc66e95f9f77c1fd3bb8c9735fa754cd69d80f7a` |
| native-acid-cadence/results.json | `bd235d8ca2ec884787467176abaf7279d80da7d76cc7df395bbf92c5b187ac38` |
| native-mix-cadence/neutral.json | `a3d16bed14eef799d394c0bf6978936cd3ac94a8e204cb52a7962fce4bc8079c` |
| native-mix-cadence/bench.json | `0723976e8c90fb1d400d0bf0f37dbb745f44eca7577645e3cf4706a19638cf7e` |

Les résultats individuels contiennent les empreintes des entrées,
calendriers, classes et fichiers de sortie des tests exécutés. Les
bancs de preuve ne sont pas ajoutés au moteur.


## Automation entre deux ticks SC et coût de SinOsc — 29 décembre, suite #345

**Preuve locale, non intégrée.** Le contrôle dans l'hôte peut changer à
un offset quelconque, pas seulement au début d'un bloc de 64. La
correction locale du seul modificateur LFO/enveloppe de #345 ne suffit
donc pas : à profondeur nulle, elle modifierait le comportement de la
classe originale lorsque la valeur de base change entre deux ticks.
Le point de correction candidat est le traducteur commun, pas le wrapper
VST3 ni une liste d'exceptions dans SCMixer.

### Origines et modification minimale

SCMixer `64e5bfc3ea00f4522bef353f69d84334183606ae`, catalogue
`1cef36323c86285f76752faa7f03b353d6b937e3`, générateur de modulation
`2b74c5d162615771f033bca0854c0d6054561f4b`. SC-VST
`bc1a4dfa30bc1822dfb346172d1579d138941b46` : 28 SynthDefs reconstruites
à partir des sources et de leur compile.scd ; les **28 programmes Faust
originaux** régénérés par FaustCollision df1fc95, traduction et liaison
transport existantes, sont octet pour octet ceux du catalogue. Bibliothèque
sc.lib d'origine SHA256
`dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892`.

Après rétablissement de l'environnement local, les outils disponibles
sont SC 3.13, Faust officiel **2.79.3** (et non 2.95.5), g++14.2
-O2 -ffp-contract=off, -single -ftz 2, options particulières du
catalogue conservées (-double pour Coupe-bande et Filtre et niveau,
FAUST_SIG_NO_NORM pour Pixels). Ce sont des comparaisons nouvelles
sur offsets, pas un remplacement des qualifications historiques
ni une validation de la future épingle 2.95.5.

SC 3.14.1, [IOUGens.cpp, Control](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/IOUGens.cpp#L273-L294) :
le contrôle kr prend l'entrée mappée à sa cadence, distincte du
traitement audio. Candidat local dans translator/codegen.py, au point
existant ctl_wrap, sans changement de TrigControl/LagControl,
du descripteur, des sources DSP originales ou des comportements
des effets natifs Faust non traduits :

```python
elif u.cls == "Control" and u.output_rates[k] == "kr":
    ctl_wrap[(u.index, k)] = "sc.a2k({})"
```

SHA256 codegen.py candidat
`d8a2f221d68d1fa5412ba40a8dbb5df91774152a888d7850d4839a96b1ded9f6`.
Le maintien s'applique à la valeur réellement utilisée par le programme
traduit (base et modulation), non à l'oscillateur ou à l'enveloppe
eux-mêmes. On ne force pas les contrôles Faust natifs au rythme SC.

### Preuve numérique, calendrier non aligné

1500 blocs64 (96000 trames), 44,1/48/96 kHz, stéréo constante
0,25/-0,375 jusqu'au bloc 199 inclus puis multisinus. Auxiliaire
0,8 sin(2*pi*97*t) actif entre les blocs 320 et 999 inclus.
LFO 17 Hz, enveloppe 10/100 ms, mêmes modificateurs officiels, sources
et descripteurs. Cibles : drive de Squelch (12,22,4,8 ; profondeur
10), melange d'Écho court et de l'anneau (0,3/0,5/0,1/0,4 ; profondeur
0,25), autres contrôles aux valeurs du catalogue. Phase transport
Squelch mobile 140 BPM sur ticks. Mutations de base aux couples
(bloc,offset) (180,17), (181,47), (240,63), (241,1), (390,0),
(390,17), (390,47), (535,31), (620,63), (690,7), (780,47),
(940,17), (1120,13), (1300,63), valeurs successives cycliques.
Profondeurs 0,+d,-d,0,+d/2,0 aux trames 0, 250*64+17,
500*64+47, 850*64+63, 1100*64+1, 1350*64+29. Oracle du modificateur
Faust réel lu au premier échantillon de chaque tick ; le renderer NRT
commun applique ces valeurs physiques à l'intérieur du bloc visé.
Le second oracle est la classe originale pilotée par ce même calendrier
maintenu, indépendamment de l'écart de traduction SC. Ni nouvelle
formule d'effet, ni seuil modifié.

| Effet | Scénario | 44,1 kHz avant → candidat | 48 kHz avant → candidat | 96 kHz avant → candidat | Seuil waveform |
|---|---|---:|---:|---:|---:|
| Squelch | base | .04092325 → .00197346 | .02703100 → .00193091 | .03045512 → .00159941 | .02 |
| Squelch | LFO | .07569500 → .00199984 | .05873047 → .00196153 | .03691213 → .00163172 | .02 |
| Squelch | enveloppe | .05730445 → .00206947 | .04369191 → .00202396 | .03307438 → .00170555 | .02 |
| Écho court | base | .01538203 → 1.67783e-7 | .01529921 → 1.54410e-7 | .01488117 → 1.76829e-7 | 1e-5 |
| Écho court | LFO | .01756434 → 2.12563e-7 | .01719535 → 1.97216e-7 | .01575838 → 2.00665e-7 | 1e-5 |
| Écho court | enveloppe | .01492763 → 1.96071e-7 | .01554085 → 1.93780e-7 | .01447187 → 2.03482e-7 | 1e-5 |
| Anneau | base | .01710124 → 2.32934e-8 | .01447313 → 2.41087e-8 | .01401033 → 2.44340e-8 | 1e-6 |
| Anneau | LFO | .01799808 → 1.40781e-7 | .01591942 → 1.41855e-7 | .01804014 → 1.31120e-7 | 1e-6 |
| Anneau | enveloppe | .01683063 → 1.22635e-7 | .01415133 → 1.29794e-7 | .01444875 → 1.24845e-7 | 1e-6 |

**0/27 → 27/27** face à scsynth. Écart max candidat face à
l'oracle Faust maintenu : 0 pour les 27 cas ; partitions
64 vs 17+1+29+17 : 0. À profondeur nulle dès init, candidat
modulé vs candidat sans modulation = 0 pour les 18 cas distincts.
Le maintien du seul modificateur de #345 (sans modifier la classe
sans modulation) donne à profondeur nulle un écart absolu allant
jusqu'à .402111471 (Squelch), .146484375 (Écho), .143521041
(Anneau). Sur Écho constant, blocs 150–199, erreur max entrée/sortie
.146484375 → 2.98023224e-8 aux trois taux. L'original produit
un changement de gain non voulu même lorsque sec et retardé sont
égaux.

Contrôle de portée sur les **25 autres effets SC-VST admis** :
75 cas (25 x 3 taux), même durée et calendrier non aligné, tous
les paramètres utilisateur de chaque DSP changés simultanément
(valeur canonique initiale ±8% puis ±16% de l'étendue, dans le
domaine du descripteur ; phases transport sur ticks). Cette
comparaison est face à la classe Faust originale pilotée
uniquement aux ticks, **pas** une nouvelle comparaison SC.
27/75 sorties originales non identiques (9 effets, écart absolu
jusqu'à .941759825) ; le candidat donne 72/75 sorties bit-identiques.
Seul Hangar conserve un écart absolu jusqu'à 1.359731e-6 (score
waveform max 4.97768e-7). 75/75 partitions exactes.
107 paramètres SC-VST dans les 28 programmes ; les deux LowEnd
Faust natifs (11 paramètres) ne sont pas modifiés. Ce contrôle
ne constitue pas une qualification exhaustive de la modulation
simultanée ni de tous les anciens SynthDefs hors catalogue.

### Cause de la régression CPU et deuxième candidat

Outil Faust officiel measure_dsp_real<float> (2.79.3, BENCH_SAMPLE_RATE
adapté de 44100 à 48000), blocs64, 50000 blocs de chauffe et
50000 mesurés, g++14.2 -O3 -ffp-contract=off, Xeon Platinum 8573C
cœur logique 2, trois passages alternés par version/cas, contrôles
fixes puis aléatoires de l'outil. Statistique : moyenne des 50
cycles les plus rapides de getStats, médiane des trois mesures
de débit ; ce n'est pas le p50 d'un callback. Pas de priorité RT.

Premier candidat (holding Control.kr), variations de débit en %,
par rapport à l'original :

| Effet | Base fixe / aléatoire | LFO fixe / aléatoire | Enveloppe fixe / aléatoire |
|---|---:|---:|---:|
| Squelch | -12.72 / -10.25 | +2.19 / -3.87 | -6.71 / -7.69 |
| Écho court | -3.86 / -4.22 | +2.16 / +1.13 | -1.43 / +0.04 |
| Anneau | -83.20 / -83.20 | -81.00 / -81.11 | -78.82 / -79.77 |

**Refus en l'état.** Le SinOsc traduit de fréquence kr
(`sinosc_d`, mapping.toml et sc.lib L295) calcule l'incrément
de phase entier exact par `dinc(freq,29)` (division longue,
log/pow). Au lieu du préambule de compute, le maintien fait
recalculer cette expression coûteuse pour chaque échantillon.
On réutilise la même fonction et la même récurrence de phase.

Placer seulement `control(int(dinc(freq, 29)), krclk)` dans la
fonction existante est insuffisant. Les 24 comparaisons sur
melange (sorties, neutralité et partitions) restent identiques,
mais le C++ effectivement généré montre que le LFO ou le follower
en amont de cette expression peut lui-même se retrouver dans la
condition de tick. Contre-épreuve sur la **fréquence porteuse** :
nouveau calendrier réel 220 Hz initial puis 440/80/500/700/400/
250/560/40/630/330/55/830/120/400 Hz aux mêmes offsets, melange
0,3 ; profondeurs de modulation 0/+100/-100/0/+200/0 Hz.
Neuf cas SC NRT aux trois taux : original **0/9** (pire .45079694),
premier candidat correct **9/9** (scores waveform 0), version
`control` seule **3/9**. Les six cas de modulation active
échouent (scores .29195–.39132, seuil 1e-6, écart absolu max
.1846675). Un découpage identique ne suffit donc pas à valider
l'horloge du modulateur.

Candidat corrigé, à partir de la primitive officielle
[attach](https://faustdoc.grame.fr/manual/syntax/#attach-primitive)
qui préserve l'évaluation du deuxième signal sans le substituer
au premier. Uniquement dans sinosc_d (fréquence kr/constante),
aucune seconde implémentation du calcul de phase :

```faust
sinosc_d(freq, phase) = lookupi1(iphase(
    attach(control(int(dinc(freq, 29)), krclk), freq)
) + int(radtoinc * phase));
```

SHA256 sc.lib candidat
`63214b2121a8192e21e9bb06dbabbb5c173d00f1883b745d56a43a28c7a68dc2`.
Vérification du C++ généré : l'état du modulateur avance à
chaque échantillon, seule l'expression dinc est conditionnée au
tick, le signal amont est partagé, pas de deuxième oscillateur.
**33/33** sorties de la version coûteuse bit-identiques
(24 comparaisons melange et neuf essais fréquence) ;
neuf comparaisons supplémentaires de partitions fréquence
exactes. Les neuf scores SC fréquence restent 0 avec le même
comparateur. Des 28 sources actuelles, seul l'anneau appelle
sinosc_d ; la table de correspondance et les autres SinOsc
restent intactes. Cela ne qualifie pas les usages amont hors
catalogue.

Nouveau banc coût ISO 48k64 sur le même runner, mêmes paramètres
dans chaque couple : melange 0,3, profondeur +/- selon le
mode, réglages fixes du banc 0,25 ou fréquence 220 Hz et profondeur
100 Hz. Médianes des débits (MB/s selon l'outil), original /
premier candidat / avec attach ; tiret = pas de mesure originale
sur cette nouvelle cible fréquence :

| Cas | Fixe | Aléatoire | Variation attach vs original fixe / aléatoire |
|---|---:|---:|---:|
| Base | 1369.63 / 232.31 / 1131.58 | 1348.25 / 224.71 / 1133.30 | -17.38% / -15.94% |
| LFO melange | 1174.79 / 223.01 / 1086.18 | 1149.54 / 217.09 / 1081.46 | -7.54% / -5.92% |
| Enveloppe melange | 1314.49 / 279.21 / 1254.02 | 1358.38 / 270.55 / 1229.84 | -4.60% / -9.46% |
| LFO fréquence | — / 209.47 / 1084.60 | — / 221.89 / 1105.95 | — |
| Enveloppe fréquence | — / 250.00 / 1212.85 | — / 278.99 / 1234.73 | — |

Gain du candidat corrigé face au premier candidat de +342,57 à
+417,77% dans cette série, mais **coût encore supérieur à l'original**.
Taille de la classe base 1072 → 1080 → 1904 octets (sizeof,
hors autres ressources), LFO 1104 → 1112 → 1936 et enveloppe
1096 → 1104 → 1928. Aucun gain global, coût callback, seuil
temps réel ou profil de fabrication déclaré. Le coût des
25 autres DSP n'a pas été mesuré.

### Suite, preuves et limites

Le maintien générique Control.kr et cette évolution de SinOsc
doivent être qualifiés dans le traducteur commun sur la version
Faust effective 2.95.5 et ses cas officiels avant toute
admission, épingle ou modification de modèle. Préserver
identités historiques et valeurs normalisées : la cadence
change effectivement le comportement sur les offsets hôte.
Ne pas ajouter une logique équivalente dans Graph, le SDK
ou un catalogue parallèle. Pas d'écriture sur les branches
d'autres agents ; les modifications de ce rapport ne
chevauchent pas #332.

Données locales `control-kr-proof/` : scripts qualify.py,
rest.py, ringfreq.py, ringattach.py, bench.py, bench_attached.py,
génération à partir du programme original (generate.py/mod.mjs)
et références NRT du renderer commun. Une collision de nom de
fichier de banc entre fréquence et melange a été corrigée :
trois rendus originaux melange restaurés à partir des entrées
et calendriers originaux, trois rendus candidats restaurés
depuis leurs sorties de partition bit-identiques ; SHA vérifiés
contre les résultats déjà enregistrés. Les sorties fréquence
sont désormais conservées séparément. Ni score ni seuil modifié.
Empreintes des résultats individuels :

| Fichier | SHA256 |
|---|---|
| results.json | `f765d51e806ae987e88d3b8f14daf6d904aaf6c51208fbdd36144f95cc8537f6` |
| rest-results.json | `de9d2963672c4425a882d68ca8bdd7bead983c2330d2b7580d7abd7f65a7c492` |
| bench.json | `bcd367e003cc47b2304278bed79b4e457ef0ebfa60c9162b3ab2a1df8cedce1a` |
| clocked-results.json | `89150df57e620fefde426fc42468822ec0440c9fe85fe4ea66bb0cfe2ad68ec9` |
| freq-results.json | `4b41b3bbb5b6857c959a029655dc88eb9899ef2c9b09595da39ed39a39cebb11` |
| attached-results.json | `566eb7536b7b6806e3c985df5bcab05808c3e174d5d12d79c08fad8d7809ae6a` |
| attached-partitions.json | `16a066a4e8e2f7cd0d127f06f5bcc23585197e3fc9f80aceecfa0db4309b4f19` |
| attached-bench.json | `0ff333d710112f4bebc7fdffe6798f4d6a7f3b26ed4b25f75564402c267dc898` |

Suite amont complète, régression 2.95.5, SDK/VST3, Renoise et
callback matériel non exécutés. Aucun changement de source
canonique, de règle d'admission, de catalogue, de seuil ou
d'épingle ; aucune fabrication ou livraison VST3.

## Complément — coût du maintien Control.kr sur les 25 autres DSP et SinOsc.kr (29 décembre)

Les mesures suivantes complètent celles de #346, sans changer l'épingle
FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`,
les sources SC-VST `bc1a4dfa30bc1822dfb346172d1579d138941b46` ni
les descripteurs du catalogue. Elles remplacent le constat « le coût des
25 autres DSP n'a pas été mesuré » ci-dessus. Les classes originales et
les classes avec maintien générique Control.kr proviennent des 75 essais
déjà effectués ; **pas de nouveau rendu des références déjà qualifiées**.

### Coût isolé

Faust officiel disponible localement **2.79.3** (pas 2.95.5), code
C++ g++ 14.2 `-O3 -ffp-contract=off`, architecture officielle
`measure_dsp_real<float>` (dsp-bench.h, seule constante de fréquence
fixée à 48000), bloc64, CPU logique 2 Xeon Platinum 8573C, runner partagé.
Chaque classe est échauffée sur 50 000 blocs, puis 50 000 blocs mesurés ;
trois passages alternés par couple, paramètres fixes initialisés à défaut
+8% de l'étendue canonique (ou -8% si le maximum serait dépassé),
transport 140 BPM/.25/positionné; mode variable aléatoire du banc Faust.
Les entrées/sorties stéréo, `-ftz 2`, précision double des deux filtres
Direct et option NO_NORM de Pixels sont conservées.

L'unité est le Mio/s (le code `megapersec` de Faust divise par
1024², avec 4 octets par float et compte entrées + sorties).
Chaque chiffre est la médiane des trois valeurs de `getStats`
(le débit calculé depuis la **moyenne des 50 cycles les plus rapides**,
pas le p50 du coût d'un bloc). 50 couples de conditions, 300 exécutions.
`sizeof` décrit la classe DSP uniquement, pas toute la mémoire.

| ID (préfixe scvst.) | Fixe avant → maintien (Mio/s) | Variable avant → maintien | Variation du débit fixe / variable | sizeof (octets) |
|---|---:|---:|---:|---:|
| acid01 | 196.35 → 179.09 | 191.28 → 179.77 | -8.8% / -6.0% | 3504 → 3592 |
| acid03 | 246.75 → 207.92 | 215.38 → 187.81 | -15.7% / -12.8% | 2952 → 3040 |
| acid04 | 203.50 → 191.46 | 210.28 → 196.00 | -5.9% / -6.8% | 3488 → 3576 |
| acid05 | 179.91 → 162.49 | 164.44 → 151.76 | -9.7% / -7.7% | 16781784 → 16781872 |
| acid13 | 325.40 → 280.14 | 306.48 → 263.30 | -13.9% / -14.1% | 135520 → 135600 |
| acid14 | 232.69 → 202.89 | 235.35 → 204.11 | -12.8% / -13.3% | 6104 → 6184 |
| acid17 | 160.49 → 156.45 | 161.31 → 159.41 | -2.5% / -1.2% | 2968 → 3048 |
| acid18 | 101.61 → 98.99 | 105.91 → 103.43 | -2.6% / -2.3% | 152192 → 152272 |
| direct.chaine-dub | 345.46 → 299.41 | 317.48 → 282.97 | -13.3% / -10.9% | 2100832 → 2100848 |
| direct.chaine-voix | 100.67 → 96.30 | 100.99 → 96.45 | -4.3% / -4.5% | 152568 → 152592 |
| direct.clip-apres-calcul | 4430.25 → 4387.24 | 4501.35 → 4246.11 | -1.0% / -5.7% | 552 → 560 |
| direct.compression-anticipee | 410.34 → 406.48 | 400.25 → 392.62 | -0.9% / -1.9% | 132744 → 132760 |
| direct.compression-par-ratio | 428.17 → 419.38 | 424.37 → 421.27 | -2.1% / -0.7% | 1152 → 1168 |
| direct.coupe-bande | 1905.19 → 1358.87 | 1911.66 → 1367.96 | -28.7% / -28.4% | 3176 → 3216 |
| direct.derive-continue | 708.58 → 663.58 | 610.05 → 594.23 | -6.4% / -2.6% | 1600 → 1600 |
| direct.filtre-et-niveau | 1729.17 → 1003.67 | 1645.58 → 1206.34 | -42.0% / -26.7% | 4200 → 4224 |
| direct.filtre-suiveur | 547.59 → 539.82 | 538.27 → 540.73 | -1.4% / +0.5% | 3216 → 3232 |
| direct.limiteur-de-cretes | 2091.45 → 1814.41 | 2053.20 → 1794.06 | -13.2% / -12.6% | 32944 → 32952 |
| direct.panoramique-mobile | 419.38 → 215.11 | 418.36 → 289.12 | -48.7% / -30.9% | 1144 → 1160 |
| direct.peigne-resonnant | 855.69 → 846.66 | 854.07 → 841.59 | -1.1% / -1.5% | 66624 → 66640 |
| direct.quantification | 3098.17 → 3002.91 | 2917.08 → 2843.29 | -3.1% / -2.5% | 552 → 560 |
| direct.reduction-cadence | 597.39 → 600.91 | 611.21 → 604.63 | +0.6% / -1.1% | 624 → 632 |
| direct.saturation-compensee | 724.35 → 716.49 | 669.51 → 666.13 | -1.1% / -0.5% | 1056 → 1056 |
| direct.transposeur | 281.44 → 283.00 | 281.62 → 280.99 | +0.6% / -0.2% | 263472 → 263480 |
| direct.tremolo | 3011.02 → 264.13 | 2913.36 → 358.99 | -91.2% / -87.7% | 600 → 616 |

La bonne parité numérique ne suffit donc pas à valider la correction
générique telle quelle. Petites variations dans la variabilité du runner,
pas de gain revendiqué. La somme arithmétique des durées déduites
des 25 débits isolés fixes vaut 74,73 → 85,69 µs (1024 octets par bloc
de ces classes); ce n'est **ni un graphe mesuré ni un majorant RT**.

### SinOsc.kr : cause et correction locale dans le traducteur commun

Parmi les 28 programmes SC-VST, deux appellent `sinosc_kr`,
Panoramique mobile et Trémolo. Dans le C++ généré après maintien
Control.kr, le calcul exact d'incrément de phase `dinc(freq, 35)`
est fait par échantillon alors que la récurrence ne l'utilise
qu'aux ticks. Même cause que SinOsc à fréquence kr ci-dessus.
Candidat local (base de la bibliothèque avec le correctif attach
de SinOsc.d déjà démontré), **une seule ligne** changée dans
`sc.lib` du traducteur, ni nouvelle fonction DSP ni nouveau calcul :

```faust
sinosc_kr(freq, phase) = lookupi1(kphase + int(radtoinc * phase))
with { kphase = (+(attach(control(int(dinc(freq, 35)), krclk),
                         freq) * krclk) ~ _) : mem; };
```

L'incrément et l'horloge existants restent identiques. `attach`
garde la dépendance au signal modulant audio-rate sans l'utiliser comme
signal de substitution ; voir le cas SinOsc.d précédent. Cette version
du fichier a pour SHA256
`215e140e5585f4a4f0e50f83dbd85ff16fcd51cb1b5b22ea9be71ec90549ccac`.

Vrais programmes d'origine (SHA256 des sources Panoramique mobile
`78044e0913fa0254665e7a0768f070298b243e3c97a583c8e74f5a0a70acfeaf`,
Trémolo `5ce933e1def5cae579bf983687a38b292fc8d33df7abf448329af9a502074891`),
descripteur canonique, mêmes modificateurs du générateur de SCMixer.
Faust 2.79.3 `-single -ftz 2`, g++14.2 O2 sans contraction.
Douze nouveaux cas de vitesseHz : deux DSP × trois fréquences
44100/48000/96000 × LFO 17 Hz / enveloppe 10–100 ms, 1500 blocs64,
offsets d'automation base et profondeur non alignés, profondeur
+8% / -8% / zéro / +4% / zéro de l'étendue en Hz, aux actif puis nul.
SC3.13 NRT via le renderer commun et valeurs du modificateur Faust
aux ticks effectifs. Les 12 scores originaux, premier candidat
et candidat avec calcul au tick passent tous le même seuil 1e-6 :
Panoramique 0, Trémolo pire 1,91279e-7.
Le nouveau candidat est exactement égal au premier candidat et à
l'oracle de la classe originale pilotée par les valeurs alignées
(12/12), écart de partition 0 et neutralité profondeur zéro 0.
Les **12 sorties de base précédemment acquises** (deux partitions
pour chacun des six cas) sont également bit-identiques, sans
rejouer leurs références. Ce test n'attribue pas une nouvelle
amélioration de fidélité à sinosc_kr : c'est une évolution de coût
qui préserve précisément la fidélité déjà observée.

Banc de coût isolé identique au précédent, cette fois trois
variantes tournées sur trois passages, 12 conditions × 9 exécutions.
Base mêmes valeurs fixes que précédent ; pour vitesse modulée,
vitesse initiale à 35% du domaine, profondeur +8% de l'étendue en Hz,
largeur/profondeur de l'effet .65. Mode aléatoire officiel.
Mio/s original / maintien simple / calcul au tick ; uniquement
comparables au sein de chaque ligne (l'enveloppe ajoute le canal aux).

| Effet / modulation | Fixe | Aléatoire | sizeof des trois classes |
|---|---:|---:|---:|
| Panoramique / aucune | 416.50 / 214.54 / 382.27 | 417.35 / 290.69 / 386.87 | 1144 / 1160 / 1984 |
| Panoramique / LFO | 254.30 / 288.79 / 379.87 | 357.96 / 284.80 / 381.23 | 1176 / 1192 / 2016 |
| Panoramique / enveloppe | 271.99 / 280.52 / 450.46 | 415.65 / 339.51 / 451.04 | 1168 / 1184 / 2008 |
| Trémolo / aucune | 2955.58 / 264.07 / 2018.15 | 2917.09 / 359.05 / 1973.78 | 600 / 616 / 1440 |
| Trémolo / LFO | 179.42 / 244.26 / 1102.16 | 426.63 / 376.12 / 1147.19 | 632 / 648 / 1472 |
| Trémolo / enveloppe | 254.53 / 260.05 / 2042.00 | 564.37 / 423.87 / 2024.32 | 624 / 640 / 1464 |

Le calcul au tick récupère une grande partie du débit perdu ;
le mode non modulé reste en retrait de l'original, la taille
augmente. Les cas modulés ne sont pas un gain généralisable à
toutes les cibles ou à l'hôte. Dans les deux filtres Direct,
la génération déplace également une tangente (LPF/BRF) et, pour
BRF, un sinus dans la boucle échantillon ; cause de coût encore
à traiter, sans modifier la récurrence ni sacrifier la précision.

Scripts et résultats locaux, dans le même banc `control-kr-proof/` :
`bench_rest.py`, `speed.mjs`, `compile_speed.py`, `speed.py`,
`bench_speed.py`. Empreintes des données individuelles :

| Fichier | SHA256 |
|---|---|
| rest-bench.json | `0340ced005033fa7186f651296ce30f2648032b6a8aef6b1196033a7454dbf0a` |
| speed-results.json | `c30d901d15f3227882da380afe845b525e4803526ce364461496e0ac2d7feab1` |
| speed-bench.json | `934994f6b556d4ddd7c92fab625bb67e31bfa845f7e3077239ec7d9295ae7401` |

Aucun changement de code SCMixer, DSP de catalogue, profil, seuil,
dépendance ou identité. Candidat traducteur local uniquement ;
autorisation du lot Control.kr/SinOsc, essais amont applicables
et qualification Faust 2.95.5 encore nécessaires. Pas de SDK,
Validator, Renoise, mesure du callback ni fabrication/livraison
VST3 dans ce complément. Le catalogue reste 30 natifs
(9 Acid, 19 Direct, 2 LowEnd), pas de nouvelle admission.


## Complément — profondeurs maximales des 30 DSP natifs (29 décembre)

Ce complément consolide les **preuves déjà exécutées**, sans nouveaux rendus
ni modification d'admission. Référence SCMixer `73e25d0e9dec7802ff53b4a2d3d01e728edcc61b`
(#348), blobs contrat JS `8f13457632962bdbb55856cbb40f7f45f9423946` et
catalogue JSON `1cef36323c86285f76752faa7f03b353d6b937e3`. Faust officiel
2.95.5 `ba7873735a7168ae2a7492f3a75312c6cbccd917`, bibliothèques
`d02cd2479fa657bf25e0fe714efb01a26e33d811`, traducteur épinglé
`df1fc95e8ffc453b85e6a56276a56f494c8bd22e` (sc.lib
`8fd419c0c478179bf689a7550bef09e0170e4e40`), g++ 14.2 -O2 sans
contraction, options propres à chaque effet, Pixels seul NO_NORM parmi les Acid.

96000 frames par cas à 44,1/48/96 kHz, blocs64 et partitions 17+1+29+17.
Le générateur natif existant produit LFO 17+3i Hz ou enveloppe
(5+i)/(80+11i) ms, toutes les cibles de l'effet simultanément, base au milieu
du domaine et profondeur 0/+étendue/−étendue/+étendue/0/−étendue
aux indices 0/123/24013/48023/72007/85003. Entrée stéréo synthétique
d'amplitude nominale .1/4/32/4 ; auxiliaire nul, actif puis nul.
Oracle : mêmes circuits Faust de modulation extraits du générateur,
puis classe originale pilotée par échantillon. Comparaison au seuil
absolu existant 1e-5, résultats finis, partitions égales, limites effectives
atteintes. Ce n'est pas une comparaison au moteur SC d'origine.

| Famille réellement présente | DSP | Cibles | Cas | Conformes au seuil oracle |
|---|---:|---:|---:|---:|
| LowEnd / Boost Extended | 2 | 11 | 12 | 12 (bit-identiques) |
| Acid | 9 | 72 | 54 | 43 (bit-identiques) |
| Direct | 19 | 35 | 114 | 114 (après correction de précision de l'oracle, voir ci-dessous) |
| Total | 30 | 118 | 180 | 169 |

Les 180 cas initiaux sont finis, partitions bit-identiques et toutes les
cibles touchent leurs deux bornes dans les deux modes. Le total est une
consolidation des trois campagnes et du diagnostic ciblé, non une nouvelle
CI verte. Les crêtes flottantes observées dépassent 1 lorsqu'autorisées
par le traitement original (LowEnd 189,64578 en enveloppe, Boost Extended
51,67113, Direct Filtre suiveur 5152,934082). Un limiteur explicitement
choisi conserve son action ; aucun écrêtage, réserve ou protection ajouté.

### Direct : distinguer précision interne et interface de l'oracle

Premier banc : [CI 52479059054](https://github.com/timox/SCMixer/actions/runs/52479059054),
HEAD `4a0a06834ea0e112af3f02241feadf08874b0c59`, arbre
`e7c6e6ce428a3885b06eb1b8f4f6e623da616b98`. 95 sources vérifiées,
102/114 sorties bit-identiques, 106/114 sous 1e-5. Les 8 dépassements
(5 Coupe-bande, 3 Filtre et niveau) concernent uniquement les deux sources
qui utilisent déjà -double. Le pire écart était 8,96453857e-5.

[Diagnostic 52480639284](https://github.com/timox/SCMixer/actions/runs/52480639284),
HEAD `9dcd9622ad89e98e7b3be6c5afae43eb144f4243`, arbre
`4a5186d7d077806c083bacfd64a9663856959ab3` : seulement ces deux effets,
douze cas, mêmes dix sources, entrées et automations vérifiées.
`FAUSTFLOAT=double` est utilisé **exclusivement dans le renderer de banc**.
En arrondissant ses sorties modulées, valeurs oracle et références à
Float32, les 12 SHA historiques de chaque série sont reproduits,
ainsi que les 12 calendriers arrondis et les 12 erreurs initiales.
En conservant la précision native double des valeurs effectives jusqu'à
l'oracle de la classe originale, max absolu 5,82076609e-11 en double et
7,45058060e-9 après conversion Float32 ; 12/12 sous le seuil initial,
partitions 0. Sept cas double exacts et cinq résidus non nuls : **la CI du
diagnostic est rouge** car son assertion supplémentaire imposait
l'égalité double absolue, pas parce que le seuil oracle 1e-5 est dépassé.
L'autre CI est rouge à cause des huit dépassements reproduits.
Aucun seuil modifié, ni changement de précision ou interface du produit.
Ce résultat isole les huit écarts dans la quantification des valeurs du
banc, pas un défaut d'amplitude à compenser dans le DSP.

### Acid : les deux divergences restent ouvertes

Corde : cinq cas sur six hors seuil oracle sur l'épingle ; Hangar :
six sur six. Les sept autres Acid ont les 42 sorties exactes.
Le vrai SynthDef SC 3.13 NRT a en outre été rendu à 48 kHz/64 pour les
deux effets, source SC-VST bc1a4dfa, contrôles échantillonnés aux ticks
et mêmes calendriers extrêmes. [CI 52477499410](https://github.com/timox/SCMixer/actions/runs/52477499410),
HEAD `7167842340604e1a4560dca1cd35f497a27e94de`, arbre
`4286f33c7b770571a0b549d2dd7964dfd9c3b44d`.
Le maintien du contrôle après bornage est une contre-épreuve locale,
pas un changement du contrat distribué.

| Cas | Audio-rate épingle | Maintien épingle | Maintien + Pluck amont #3 |
|---|---:|---:|---:|
| Corde LFO | .25877931435 | .00121739597 | .00001694666 |
| Corde enveloppe | .08473024085 | .00031786645 | .00006676364 |
| Hangar LFO | .21035255813 | .00031691046 | — |
| Hangar enveloppe | .06210938519 | .00034579906 | — |

Seuil waveform historique .0003. Les deux Corde candidats passent avec
la bibliothèque exacte de la PR Pluck #3 toujours ouverte
(`845cf053e5d95bb1e8b4e2ce30be8be233a9c7b2`, sc.lib
`4d2639fbf7e8c9143c6416490855862a354117bb`).
Hangar reste hors seuil, CI rouge réelle. L'instrumentation locale
2.79.3 situe l'écart de room dès le premier tap FreeVerb2 (frame 1115).
La prise de diagnostic reproduit les sorties originales bit à bit
lorsqu'elle est désactivée ou réalimentée par la même classe ; elle
isole la contribution dominante de cette prise, mais **ne constitue
pas un traitement candidat**. Ne pas embarquer une correction locale
divergente ni contourner le refus de PR FreeVerb2. Aucun choix de
normalisation globale, de cadence ou de substitution.

### Preuves vérifiées, sans réexécution

| Campagne / commentaire détaillé | Artefact GitHub | SHA256 du ZIP téléchargé | SHA256 results.json |
|---|---|---|---|
| [LowEnd 2.95.5](https://github.com/timox/SCMixer/pull/348#issuecomment-8178300839), CI 52473842218 | [18124442545](https://github.com/timox/SCMixer/actions/runs/52473842218/artifacts/18124442545) | `c5a62bd73f674b6875ef079a35221fb0a00b87dc2e598d2f88148e56ed4d97bd` | `3763090d8309a0ca40407241e87e6324a2107f907c9463aee70c4c74a0fef407` |
| [Acid 2.95.5](https://github.com/timox/SCMixer/pull/333#issuecomment-8178575514), CI 52475372697 | [18125297763](https://github.com/timox/SCMixer/actions/runs/52475372697/artifacts/18125297763) | `a71feeb9229ab94f683086040331558e252758871e7bbe12ba94a0ec8ac2064c` | `346ae681c727590b35152829014fecec53656b75300bbe3e7f12514f20f7850f` |
| [Direct](https://github.com/timox/SCMixer/pull/342#issuecomment-8179266473) | [18128160025](https://github.com/timox/SCMixer/actions/runs/52479059054/artifacts/18128160025) | `673925d17ebf62fce745e44758be9e2d8c6fbed6135c2e97e02167e5c413fb94` | `090ca17d3a114716ba5bc6de4cb169b6ef49bc7c9da409b046c010ac653bcdb4` |
| [Diagnostic double Direct](https://github.com/timox/SCMixer/pull/342#issuecomment-8179391740) | [18126384830](https://github.com/timox/SCMixer/actions/runs/52480639284/artifacts/18126384830) | `735764f70ac5001fd5e586c853ba58f344180934f82b47572416f0de4fdc8447` | `bdeaebe2549d1192bcb914fe478ef6e7b91a977f6cf897342b0b97555f82a58d` |
| [SC NRT Corde/Hangar et isolation room](https://github.com/timox/SCMixer/pull/333#issuecomment-8178955568) | [18125827909](https://github.com/timox/SCMixer/actions/runs/52477499410/artifacts/18125827909) | `9b451e375b6365acc5b904beee0ba98deb2cfc989a9a18408acfadc1541b0ea4` | `f7ee0e328ea6ece1a385969e11d19083300ab585ee8a44762ea45c8847e0a944` |

Aucun changement des sources, catalogues, identités, seuils, moteur ou
épingles. Les branches de banc ne sont pas destinées à fusionner.
Pas de mesure CPU/callback RT, ni qualification SDK/Validator, Renoise,
fabrication ou livraison VST3 dans ce complément. Les huit candidats
Acid traduisibles et les sept incompatibles demeurent exclus ;
Corde et Hangar conservent leurs admissions historiques, sans prétendre
que leurs cas extrêmes de modulation sont conformes.
