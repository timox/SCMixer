# SCMixer et TimoxVasio

La Console SCMixer assure le mixage avec un nombre variable de tranches. Ajouter les sources et leur affecter leurs paires d'entrée ; régler leurs gains, mutes et départs Cue avec les contrôles existants.

La publication TimoxVasio décrit chaque paire d'entrée avec le nom de sa source, son gain d'entrée multiplié par son fader et son mute. Les liens internes vers Master et Cue et les volumes de ces sorties sont publiés. Le départ Cue existant est post-fader et post-mute. Les effets et la balance restent traités par SCMixer : ces coefficients décrivent les réglages de niveau et non toute la réponse DSP.

Les changements de nom ou de niveau sont publiés après confirmation et enregistrement de la mutation. Ils n'attendent pas de nouveaux buffers audio. Les changements de canaux conservent le protocole d'activation existant. Les affectations d'applications, les entrées multiples et les sorties physiques du main actuel sont conservées.

Cette adaptation n'ajoute pas de DSP ni de nouvelle limite audio. SCMixer conserve sa limite actuelle de 64 paires d'entrée par session ; le contrat TimoxVasio 1.3.9 accepte jusqu'à 256 sources déclarées. Le nombre de tranches n'est pas fixé à quatre.

Installer TimoxVasio puis SCMixer. Les contrôles de niveau sont dans la Console ; les connexions externes sont exécutées par TimoxVasio.
