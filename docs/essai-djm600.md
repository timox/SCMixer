# DJM-600 • essai exploratoire hors catalogue

Cet essai compare une autre approche de l’égalisation pour quatre platines. Le modèle Mixxx livré utilise DJ EQ 4. Aucune commande DJM-600 n’est disponible dans cette version.

L’[étude de DJ Mantra](https://github.com/markoboskoauroville/djmantra_app/blob/61744091a6652799814989fa6b897ccfc5347e2d/docs/EQ_FILTER_VS_DJM.md) mentionne 100 Hz, 1 kHz et 10 kHz pour la DJM-600. Les auteurs décrivent leurs mesures logicielles et indiquent les limites de leurs sources Pioneer. Le manuel constructeur de ce modèle reste à vérifier. Le [code trois bandes de Mixxx](https://github.com/mixxxdj/mixxx/blob/e3ea9ee3b4a8a623243be03712f42690ba9a2c73/src/effects/backends/builtin/threebandbiquadeqeffect.cpp) cite la Xone:23 et autorise +12 dB. Il illustre une autre conception de filtres numériques.

## Reproduire les mesures

Avec SuperCollider à 48 kHz, envoyer un sinus à −20 dB crête dans cette fonction. Modifier une seule bande à la fois et laisser les autres à zéro. Mesurer le rapport RMS sortie/entrée de 0,50 à 0,95 seconde. Les réglages +6 et −26 dB, le Q de 1 et les pentes des plateaux sont des hypothèses de travail.

```supercollider
{ |input, lo, mid, hi|
    BHiShelf.ar(BPeakEQ.ar(BLowShelf.ar(input, 100, 1, lo), 1000, 1, mid), 10000, 1, hi)
}
```

| Bande isolée | Fréquence | Réglage +6 dB | Réglage −26 dB |
| --- | ---: | ---: | ---: |
| Grave | 30 Hz | +5,95 dB | −25,35 dB |
| Grave | 100 Hz | +3 dB | −13 dB |
| Médium | 1 kHz | +6 dB | −26 dB |
| Aigu | 10 kHz | +3 dB | −13 dB |
| Aigu | 18 kHz | +5,94 dB | −25,20 dB |

À 100 Hz et 10 kHz, ce montage atteint la moitié du gain en décibels. Il faudrait établir si les fréquences citées pour le matériel désignent le milieu des transitions ou des points de mesure. Pour le vérifier, relever la courbe réelle de chaque bande à plusieurs positions sur une DJM-600 identifiée, puis comparer amplitude, phase et interaction des bandes.
