# SCMixer EQ3

Effet VST3 stéréo natif inspiré de l'EQ trois bandes de SCMixer : plateau
grave, cloche médium et plateau aigu. Il ne charge ni SuperCollider ni
TimoxVasio à l'exécution.

## Construire

Le DSP et son test ne demandent aucune dépendance externe :

```sh
cmake -S renoise/eq3 -B renoise/eq3/build -DCMAKE_BUILD_TYPE=Release
cmake --build renoise/eq3/build
ctest --test-dir renoise/eq3/build --output-on-failure
```

Pour produire le bundle VST3, fournir un checkout complet du SDK officiel :

```sh
cmake -S renoise/eq3 -B renoise/eq3/build-vst3 -DCMAKE_BUILD_TYPE=Release -DVST3_SDK_ROOT=/chemin/vers/vst3sdk
cmake --build renoise/eq3/build-vst3 --target SCMixerEQ3
```

Le bundle est généré par les macros du SDK. Installer ensuite le `.vst3` dans
l'emplacement VST3 détecté par Renoise puis relancer son scan de plug-ins.

La première version utilise l'éditeur générique de l'hôte : les dix paramètres
sont automatisables, mais il n'y a pas encore de panneau graphique SCMixer.
Elle traite en stéréo float 32 bits ; c'est valide VST3 et couvert par le
validateur, mais la double précision n'est pas encore proposée.

Toute distribution du binaire doit inclure l'avis MIT du SDK, fourni dans
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
