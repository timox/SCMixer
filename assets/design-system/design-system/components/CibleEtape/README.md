# CibleEtape

Maquette cible d'une page d'étape, ici l'Égaliseur (direction du 8 décembre 2026), thème `cible`.

Deux colonnes : courbe de réponse à gauche, panneau de réglages de `stageSettingsWidth` à droite. En-tête : grande pastille, titre `cibleTitle`, contexte mono, un seul interrupteur Active. Onglets Réglages / Fiche DSP / Variantes, filtre des réglages, compteur, « Tout réinitialiser ». Groupes en étiquettes de section (`cibleSection`). Lignes de réglage normalisées (voir `CibleControles`).

## Règles
- Les gains s'affichent en dB, jamais en facteur linéaire (audit G-04, demande du code).
- Un booléen est un interrupteur avec son état écrit (« Coupure grave · Désactivée »).

Constats traités : audit V-17 à V-22. Même gabarit pour Limiteur, Multibande et Compresseur. Mise en œuvre : `direction-cible-agent.md`, lot 5.
