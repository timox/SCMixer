# Entendre une application dans SCMixer

Le résultat recherché est simple : recevoir une application sur une source de la console, la traiter, puis envoyer le Master à la carte son. Renoise et Mixxx sont des applications tierces, installées séparément.

## Avant de commencer

Il faut une sortie audio fonctionnelle, TimoxVasio configuré et SCMixer installé. Pour Windows, téléchargez [SCMixer 0.2.20 et son empreinte](https://github.com/timox/SCMixer/releases/tag/v0.2.20-windows). Si une version plus récente est installée, gardez-la. Pour les commandes de la 0.2.25 en test, consultez le [guide des couloirs](guide-couloirs.md). Les [captures de cette campagne](captures.md) proviennent d’une installation dont le manifeste déclare 0.2.13 ; aucune mise à jour n’a été effectuée pour les obtenir.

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
