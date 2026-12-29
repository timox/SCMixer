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
