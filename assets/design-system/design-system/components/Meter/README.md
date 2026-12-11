# Meter

Vumètre vertical de 8 px : barre RMS en dégradé `meterLow` → `ok` → `warn` (ou `mute` au-dessus de -3 dB), trait de crête de 2 px, fond `meterBg`.

Reproduction statique écrite à la main depuis `desktop/qml/controls/Meter.qml`.

## Usage
- Mesures source (`sourceMeter`) et sorties L/R (`Engine.outputMeters`), fournies hors de l'état des réglages.
- Échelle linéaire en dB de -60 à 0 : `level = (db + 60) / 60`.
- Crête en `text`, en `mute` au-dessus de -1 dB.

## Limites relevées
- Pas de graduation ni de valeur chiffrée ; pas de maintien de crête.
- Le dégradé est fixe sur la hauteur du mètre : le vert couvre aussi bien -50 que -12 dB.
- `meterLow` (#2f7a4c) est un littéral du composant, absent de `Theme.js`.
