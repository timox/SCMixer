# Entendre une application dans SCMixer

Le résultat recherché est simple : recevoir une application sur une source de la console, la traiter, puis envoyer le Master à la carte son. Renoise et Mixxx sont des applications tierces, installées séparément.

Sous Linux, suivez le [guide PipeWire et APT](../installer/linux/README.md). La suite concerne Windows.

## Avant de commencer

Pour brancher SCMixer sur une interface audio sans TimoxVasio, suivez le [guide ASIO direct](asio-direct.md). La suite décrit le routage entre applications avec TimoxVasio. Pour Windows, téléchargez [SCMixer 0.2.44 et son empreinte](https://github.com/timox/SCMixer/releases/tag/v0.2.44-windows-linux). Si une version plus récente est installée, gardez-la. Pour la carte, le tempo et le rendu hors ligne, consultez le [guide des couloirs](guide-couloirs.md). Les [captures de cette campagne](captures.md) proviennent d’une installation dont le manifeste déclare 0.2.13 ; aucune mise à jour n’a été effectuée pour les obtenir.

L’installeur contient SuperCollider 3.14.1 et VSTPlugin 0.6.2. Si Node.js 22 ou plus récent manque, il propose Node.js 24 LTS : gardez **Add to PATH** coché. Hors connexion, installez [Node.js](https://nodejs.org/fr/download) d’abord.

**Avant une mise à niveau, sauvegardez `%LOCALAPPDATA%\SCMixer`.** Les [sessions et presets de formats trop anciens](../engine/README.md#données) sont supprimés à la lecture.

Une carte avec pilote ASIO peut servir de sortie principale. Une carte Windows sans ASIO peut aussi fonctionner au moyen d’un **pont WASAPI principal** de TimoxVasio, sans ASIO4ALL ni pilote ASIO de substitution. Cela ne remplace pas le matériel physique. Le trajet WASAPI principal n’a pas été essayé pendant cette campagne.

```mermaid
flowchart LR
    R[Application audio] -->|Sorties du pilote virtuel| T[TimoxVasio]
    T -->|Entrées virtuelles| S[Source SCMixer]
    S --> E[Traitements SuperCollider ou VST3]
    E --> M[Master]
    M --> T2[TimoxVasio]
    T2 --> C[Carte ASIO ou pont WASAPI principal]
```

## Faire passer le son

1. Dans TimoxVasio, vérifiez que le moteur fonctionne et que la sortie principale correspond au matériel d’écoute. Ne changez pas d’horloge pendant une session importante.
2. Dans l’application musicale, choisissez **ASIO**, puis le pilote virtuel **TimoxVasio**. Le pilote du fabricant reste ouvert par le moteur TimoxVasio.
3. Dans **Routing**, connectez les sorties de cette application aux entrées souhaitées de SCMixer. Pour la session illustrée, Renoise Out 1/2 arrive sur SCMixer In 1/2.
4. Dans SCMixer, vérifiez la paire d’entrées de la source. Une paire virtuelle n’est pas nécessairement une paire de prises de la carte son.
5. Lancez une boucle à faible niveau. Observez le vumètre de la source, puis celui du Master. Reliez les sorties Master du client SCMixer aux ports physiques d’écoute dans TimoxVasio.
6. Ouvrez **Mesures → Vue Master** pour contrôler le mix et **Mesures → Mesures par cible** pour comparer l’onde de la source avant et après ses effets.

[![Source Renoise active et sorties Master/Cue dans la console](images/scmixer-console.png)](images/scmixer-console.png)

*Session réelle : une source Renoise alimente le Master. Le Cue est silencieux. Les gains sont ceux de la session, pas des valeurs conseillées.*

## Vérifier et dépanner

| Observation | Vérification |
|---|---|
| La source reste silencieuse | Lecture dans l’application, pilote choisi, paire de sorties, connexions vers les entrées SCMixer. |
| La source bouge mais pas le Master | Destination, coupure, fader et traitements de la source. |
| Le Master bouge mais aucun son ne sort | Connexions du Master vers la carte, disponibilité du périphérique, volume d’écoute. |
| Le son paraît doublé | Chercher un second trajet direct de l’application vers la carte en parallèle de SCMixer. |
| Des craquements apparaissent | Consulter Diagnostic et les pertes dans TimoxVasio avant de modifier les buffers. |

Ne reliez pas une sortie de retour à sa propre entrée : une boucle de rétroaction peut monter très vite en niveau. Une activité visuelle seule ne valide pas l’écoute sur le bon casque ou les bonnes enceintes.

Pour aller plus loin : [Renoise](renoise-timoxvasio-scmixer.md), [Mixxx](mixxx-timoxvasio-scmixer.md), [les deux applications](mixxx-renoise-scmixer.md), [couloirs](guide-couloirs.md) et [onde avant/après](visualisation-onde.md).

<a id="inputs16"></a>

## Brancher Mixxx sur les entrées 9–10

1. Dans [TimoxVasio 1.16.4](https://github.com/timox/TimoxVasio/releases/tag/v1.16.4), ouvrez **Configure ASIO channels** sur le bloc SCMixer (`scsynth.exe`). Réglez **Inputs** sur 16 et conservez le nombre de sorties voulu. Cliquez sur **Apply channels** puis **Validate** si une proposition apparaît.
2. Dans SCMixer, affectez les paires 9–10 à 15–16 à la source puis enregistrez. Attendez la fin de l’activation. Les 16 entrées annoncées par le pilote deviennent utilisables quand le serveur audio les ouvre.
3. Dans TimoxVasio, reliez les sorties 1–2 de Mixxx aux entrées 9–10 de SCMixer. Vérifiez le niveau de la tranche. Si un canal porte la mention **Closed**, vérifiez quel logiciel doit encore ouvrir ce canal.

Le nombre de canaux vaut pour toutes les instances de `scsynth.exe`. Après une relance du serveur, vérifiez les câbles. TimoxVasio ne les rétablit pas avec cette préférence.

## Envoyer le tempo à un appareil

Dans **Couloirs**, ouvrez le **+** du lien à analyser et choisissez **Détection de tempo ici**. En mode **Audio · autonome**, sélectionnez la paire, puis la sortie MIDI. Pour passer par TimoxVasio, réservez un [groupe MIDI](https://github.com/timox/TimoxVasio/blob/main/docs/MIDI_PATCHBAY.md#groups) à SCMixer et reliez-le à la destination. Évitez de doubler ce trajet par un envoi direct.

SCMixer envoie 24 impulsions par noire, sans commandes de transport. Lancez et arrêtez le motif sur l’appareil. Pour contrôler le calage à l’oreille, consultez le [guide des couloirs](guide-couloirs.md).

### Démarrer avec WASAPI en accès direct

Dans **Diagnostic → Moteur**, arrêter le moteur et choisir **Choisir WASAPI direct…**. Sélectionner la sortie et l’entrée de la même interface, puis choisir **Partagé** ou **Exclusif**. Sur une seule paire de sortie, choisir Master seul ou Cue seul. Cliquer sur **Enregistrer WASAPI**, puis **Démarrer**. Le mode audio choisi est affiché dans le panneau Moteur et dans la barre d’état. Les fréquences des formats partagés d’entrée et de sortie doivent correspondre dans les paramètres de son Windows. Vérifier les paires de la session lorsque l’interface offre moins de canaux que le pilote précédent.

En exclusif, le serveur dédié ouvre les deux périphériques directement à la fréquence nominale annoncée pour la sortie, avec la capacité validée. Si Windows refuse l’exclusivité, le format ou les canaux, le démarrage échoue avec la cause dans le journal. Fermer les applications qui occupent l’interface et vérifier que Windows autorise le contrôle exclusif. WASAPI direct utilise les périphériques Windows et ne crée aucun port dans TimoxVasio. Pour les connexions virtuelles entre applications, conserver le parcours TimoxVasio.
