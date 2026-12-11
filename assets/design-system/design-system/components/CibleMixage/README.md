# CibleMixage

Maquette cible de l'espace Mixage (direction du 8 décembre 2026), thème `cible`.

Barre d'outils unique de 52 px (onglets en contrôle segmenté, une seule action principale, PANIC distinct), tranches en cartes de 150 à 200 px avec pastille de catégorie, méta-ligne mono et mini-chaîne libellée, valeurs mono à virgule (« — » si inconnue), sorties Master et Cue avec paire de sortie en lecture seule (cadenas), barre d'état de 32 px avec légende, CPU et état réel du moteur.

## Règles
- Le routage reste dans TimoxVasio : la paire de sortie n'est pas modifiable ici (audit V-05, à vérifier).
- Les annotations numérotées ne font pas partie de l'interface.

Constats traités : audit G-01, G-02, G-03, V-01 à V-06. Mise en œuvre : `direction-cible-agent.md`, lots 4 et 5.
