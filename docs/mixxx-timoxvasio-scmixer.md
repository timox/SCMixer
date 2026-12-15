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

## Mixage externe

Pour mixer les platines dans SCMixer, affectez chaque platine à une paire différente dans Mixxx, puis chaque paire à une source différente. Le crossfader et le mixage principal sont alors à organiser en fonction de ce trajet : ne présumez pas que le Master interne Mixxx reste la source à utiliser.

```mermaid
flowchart LR
    D1[Mixxx platine 1] --> P1[Paire ASIO 1]
    D2[Mixxx platine 2] --> P2[Paire ASIO 2]
    P1 --> S1[Source SCMixer 1]
    P2 --> S2[Source SCMixer 2]
    S1 --> M[Master / Cue SCMixer]
    S2 --> M
```

## Contrôler le résultat

| Problème | À vérifier |
|---|---|
| Aucun périphérique de sortie | API choisie, périphérique de chaque ligne, canaux ouverts et disponibilité du moteur. |
| Deux platines sur la même source | Affectations des paires dans Mixxx et destinations dans TimoxVasio. |
| Casque identique au Master | Indépendance des paires virtuelles puis des sorties physiques. |
| Son doublé | Sortie Mixxx directe en parallèle de SCMixer ou copie WASAPI réécoutée avec l’original. |

La fréquence et la latence se choisissent en fonction du pilote et de la charge réelle. Ne copiez pas automatiquement les valeurs du montage Renoise.

[Démarrage SCMixer](guide-demarrage.md) · [Mixxx et Renoise ensemble](mixxx-renoise-scmixer.md) · [Documentation Mixxx](https://manual.mixxx.org/)
