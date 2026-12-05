# Fader

Glissière verticale de volume des tranches source, Master et Cue : piste `line` de 4 px, poignée `panel2` bordée `accent`, valeur sous la piste.

Reproduction statique écrite à la main depuis `desktop/qml/controls/Fader.qml`.

## Usage
- Volume d'une tranche (`mix.volume` côté source, `volume` côté sortie), à côté d'un `Meter`.
- Pendant le glissement, la valeur passe en `accent` ; désactivé, la bordure de poignée passe en `dim`.
- Le fader transmet l'intention ; l'affichage suit l'état confirmé par l'API (pas d'état optimiste).

## Limites relevées
- La valeur est le **gain linéaire brut** (« 1.00 », « 0.60 ») : pas de dB, pas de graduation, pas de repère 0 dB. Le vumètre voisin, lui, est en dB : les deux échelles ne se lisent pas ensemble.
- Aucune saisie au clavier sur la valeur, contrairement au Knob.
