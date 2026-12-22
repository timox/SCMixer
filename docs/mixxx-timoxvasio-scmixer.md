# Préparer Mixxx pour SCMixer

Le résultat recherché est de traiter le son de Mixxx dans SCMixer tout en conservant une préécoute indépendante. Mixxx est une application tierce, non fournie avec TimoxVasio ou SCMixer.

Sur le poste de captures, l’exécutable installé est **Mixxx 2.6.0-beta x64**. Ses préférences **Matériel sonore** proposent **ASIO** et **TimoxVasio**. Le premier lancement de cette campagne a affiché « Aucun périphérique de sortie ». Le passage audio Mixxx → SCMixer et la préécoute ne sont pas validés par les captures actuelles. Les montages ci-dessous sont des procédures à vérifier, pas des essais accomplis.

## Mixage interne

Prérequis : une sortie principale, une sortie casque indépendante si nécessaire, et suffisamment de canaux virtuels ouverts par Mixxx et SCMixer.

```mermaid
flowchart LR
    M[Mixxx Master] -->|Paire virtuelle dédiée| S[Source SCMixer]
    S --> E[Traitements Master]
    E --> C[Sortie principale]
    H[Mixxx Headphones] -->|Autre paire dédiée| Q[Sortie casque]
```

1. Ouvrez **Préférences → Matériel sonore**. Vérifiez les API réellement proposées par votre installation.
2. Si ASIO est disponible, sélectionnez **TimoxVasio** pour les sorties nécessaires. Affectez le Master à une paire et le casque à une autre paire.
3. Dans TimoxVasio, connectez le Master Mixxx à des entrées SCMixer dédiées. Connectez la paire casque à une sortie physique indépendante. Ne reliez pas accidentellement les deux au même couple d’enceintes.
4. Dans SCMixer, créez une source correspondant aux entrées du Master Mixxx et contrôlez sa destination.
5. Chargez un morceau de démonstration ou libre de droits et testez à faible niveau. Vérifiez séparément le Master et le casque avant de diffuser.

Si ASIO n’est pas proposé par votre édition de Mixxx, la copie du son partagé du processus par un pont WASAPI TimoxVasio peut servir de source, lorsque le moteur et Windows l’autorisent. Cette copie ne transforme pas automatiquement le casque en sortie indépendante et ne remplace pas le choix d’un périphérique Windows fonctionnel. Ce parcours n’a pas été testé ici.

## Un compresseur par platine

On cherche à tenir quatre platines au même niveau, sans que le kick de l’une fasse pomper les autres.

Mixxx sort chaque platine sur sa propre paire, de 1–2 à 7–8. TimoxVasio relie ces quatre paires à quatre entrées stéréo de SCMixer, et chaque platine a donc son couloir. Un **Compresseur d’entrée** sur chaque couloir retient les crêtes de cette platine seulement, avec son propre seuil. Le fader, placé après, garde la main sur le mix. Les quatre couloirs s’additionnent dans le **Master**, qui part vers les enceintes.

Un seul compresseur sur le Master réagirait à la somme : un kick fort sur une platine baisserait aussi les trois autres.

La sortie Master de Mixxx reste débranchée, sinon le mix s’entend deux fois.

## Mixage externe sur quatre platines

Le modèle **Mixxx · 4 platines** prépare quatre entrées stéréo dans SCMixer. Il conserve les paires de sortie choisies et crée des traitements Master et Cue avec leurs réglages initiaux. Pour garder votre mix précédent avec ses réglages et ses sorties physiques, donnez-lui un nom dans **Session** et choisissez **Enregistrer comme modèle** avant de continuer.

1. Dans Mixxx, ouvrez **Préférences → Matériel sonore**. Affectez une sortie à chaque platine en mixage externe. Vérifiez que le pilote choisi expose huit canaux. Évitez de doubler le trajet en envoyant aussi le Master de Mixxx aux enceintes.
2. Dans TimoxVasio, reliez chaque paire de Mixxx aux entrées correspondantes de SCMixer. Le modèle ne crée pas les connexions de Mixxx dans le pilote.

| Sortie Mixxx | Entrées SCMixer | Couloir |
| --- | --- | --- |
| Platine 1 | 1–2 | Platine 1 |
| Platine 2 | 3–4 | Platine 2 |
| Platine 3 | 5–6 | Platine 3 |
| Platine 4 | 7–8 | Platine 4 |

3. Choisissez les sorties physiques Master et Cue dans SCMixer. Dans **Session**, cliquez sur **Créer le modèle de départ Mixxx**. Le nouveau modèle apparaît dans la liste. La session active continue de jouer.
4. Baissez le niveau d’écoute avant de confirmer **Appliquer**. Les quatre faders démarrent à 0 dB et la somme peut saturer. Le rappel remplace toute la session. Si une paire physique mémorisée manque, vérifiez le routage et choisissez à nouveau la sortie.
5. Lancez une seule platine. Contrôlez ses canaux gauche et droit, puis le Master. Répétez pour les autres platines. Pour vérifier l’indépendance, ajustez le grave de la platine 2, puis activez son VCF dans **Couloirs**. Utilisez **Afficher** pour retrouver les traitements contournés. Les trois autres voies doivent rester inchangées.

### Ce que fait le modèle

Chaque voie suit le trajet Entrée → DJ EQ 4 neutre → DJ VCF contourné → Mix. Le départ Master est ouvert et le Cue coupé. Le Cue suit le volume de la voie. Descendre son fader coupe donc aussi cette écoute. Pour préécouter indépendamment du fader, utilisez une sortie casque séparée de Mixxx si votre configuration le permet.

Les DSP cherchent à se rapprocher de certaines commandes de la Xone:92. Ici, chaque voie possède son filtre. Les deux filtres partagés de la console, la préécoute avant fader et la commande commune X/Y restent à réaliser. Le crossfader est sans affectation. DJ Crossfader et DJ Monitor agissent chacun sur une branche et se trouvent dans la bibliothèque. Aucune comparaison avec une console physique ni validation de bout en bout avec Mixxx et le pilote de votre poste n’a été effectuée.

### Rappel et API

| Action dans Session | Corps JSON envoyé à POST `/api/presets` | Sorties physiques lors du rappel |
| --- | --- | --- |
| Sauvegarder la session | `{"name":"Répétition"}` | Les destinations du poste restent en place |
| Enregistrer comme modèle | `{"name":"Scène","template":"session"}` | Restaure les destinations enregistrées, même déconnectées |
| Créer le modèle de départ Mixxx | `{"name":"Mixxx · 4 platines","template":"fourStereo"}` | Restaure celles choisies à la création du modèle |

Ces trois commandes enregistrent un nouvel élément. `GET /api/presets` indique les modèles par `withOutputs: true`. Pour appliquer un modèle avec le moteur démarré, utilisez `POST /api/presets/{id}/apply` avec son identifiant. Cet appel remplace la session directement. La confirmation en deux temps appartient à l’interface.

[Manuel Mixxx](https://manual.mixxx.org/) · [Fiches SC-DSP, sources et protocole de mesure](https://github.com/timox/SC-DSP/blob/f391f7b543b6db098a3f8578ec3b7834394a93e7/DJ.md)

## Contrôler le résultat

| Problème | À vérifier |
|---|---|
| Aucun périphérique de sortie | API choisie, périphérique de chaque ligne, canaux ouverts et disponibilité du moteur. |
| Deux platines sur la même source | Affectations des paires dans Mixxx et destinations dans TimoxVasio. |
| Casque identique au Master | Indépendance des paires virtuelles puis des sorties physiques. |
| Son doublé | Sortie Mixxx directe en parallèle de SCMixer ou copie WASAPI réécoutée avec l’original. |

La fréquence et la latence se choisissent en fonction du pilote et de la charge réelle. Ne copiez pas automatiquement les valeurs du montage Renoise.

[Démarrage SCMixer](guide-demarrage.md) · [Mixxx et Renoise ensemble](mixxx-renoise-scmixer.md) · [Documentation Mixxx](https://manual.mixxx.org/)
