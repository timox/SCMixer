# SCMixer et TimoxVasio

La Console SCMixer assure le mixage avec un nombre variable de tranches. Ajouter les sources et leur affecter leurs paires d'entrée ; régler leurs gains, mutes et départs Cue avec les contrôles existants.

La publication TimoxVasio décrit chaque paire d'entrée avec le nom de sa source, son gain d'entrée multiplié par son fader et son mute. Les liens internes vers Master et Cue et les volumes de ces sorties sont publiés. Le départ Cue existant est post-fader et post-mute. Les effets et la balance restent traités par SCMixer : ces coefficients décrivent les réglages de niveau et non toute la réponse DSP.

Les changements de nom ou de niveau sont publiés après confirmation et enregistrement de la mutation. Ils n'attendent pas de nouveaux buffers audio. Les changements de canaux conservent le protocole d'activation existant. Les affectations d'applications, les entrées multiples et les sorties physiques du main actuel sont conservées.

Cette adaptation n'ajoute pas de DSP ni de nouvelle limite audio. SCMixer conserve sa limite actuelle de 64 paires d'entrée par session ; le contrat TimoxVasio 1.3.9 accepte jusqu'à 256 sources déclarées. Le nombre de tranches n'est pas fixé à quatre.

Installer TimoxVasio puis SCMixer. Les contrôles de niveau sont dans la Console ; les connexions externes sont exécutées par TimoxVasio.

## Préparer puis confirmer les canaux

Avant le lancement de scsynth, SCMixer appelle `client.routing.prepare` avec le PID de sclang, la capacité de 256 entrées et les huit sorties du moteur. TimoxVasio réserve ces capacités pour le scsynth de ce lanceur uniquement. La préparation est répétée à chaque démarrage. Avec un ancien TimoxVasio qui ne connaît pas la commande, un avertissement dans le journal indique que le profil reste nécessaire.

Après l’attachement, `client.routing.publish` publie les paires et sorties. SCMixer envoie une fois la configuration enregistrée, sans attendre de réponse. Après 100 ms, il demande `GET /api/v1/state`. Si la révision manque, seul un événement `client.routing.changed` déclenche une nouvelle lecture. Au bout de 10 s, le contrôle se termine en erreur si la révision ou l’activation reste non confirmée. Un refus identifié dans `clientRoutingErrors` indique directement sa cause. SCMixer contrôle le PID, la date de création, la révision, les affectations par identifiant et les canaux ASIO alloués, puis la progression des callbacks. Les changements viennent du WebSocket, sans relecture périodique de l’état. Le journal distingue une déclaration non confirmée, les entrées ou sorties non ouvertes et les callbacks arrêtés. Un port nommé peut donc rester fermé tant que le pilote n’a pas alloué son buffer.

Exemple avec quatre paires Traktor 1–8 et quatre paires Mixxx 9–16. SCMixer publie les 16 entrées utilisées dans la réserve de 256. Ajouter ou retirer une paire ne redémarre pas scsynth. Avec un ancien moteur qui ne reconnaît pas la préparation, le dimensionnement au dernier canal utilisé reste en vigueur. Un départ Master sur 1–2 et Cue sur 3–4 nécessite ces quatre sorties ouvertes. Pour recevoir Mixxx, les connexions depuis ses sorties 1–8 vers les entrées 9–16 de SCMixer restent nécessaires. La publication des noms ne crée pas ces câbles.

À la suppression d’une paire, son affectation disparaît du rapport. Les numéros restants ne changent pas. Une nouvelle paire utilise les buffers déjà ouverts, y compris les entrées 255–256. La capacité se réserve une fois par lancement de scsynth. La charge de transport dépend du nombre de canaux ouverts.
