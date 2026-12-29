# Socle portable · revue de a050a88

Préalables vérifiés avant modification. Les captures Fileplayer et la maquette 7 (Diagnostic, Moteur et journal) situent les actions et le flux de messages. La surface commune est en Qt Widgets. La palette ardoise et l’accent #8fd3dc sont applicables. Les préalables QML, SynthDefs et routage DSP sont sans objet. La validation matérielle Windows reste à faire.

À l’arrêt, le choix ou la relecture du pilote lance une inspection sur le thread de commande. Driver possède l’interface ASIO, y compris pour TimoxVasio. Il lit le format puis libère le pilote sans créer de flux. Une erreur laisse la sélection accessible et empêche le démarrage. La fenêtre présente les capacités reçues. La fréquence du graphe Faust reste 48 kHz. Un changement de fréquence du pilote demande un choix explicite. À l’ouverture, Driver contrôle le format effectif avant de créer les tampons. Le flux ouvert verrouille uniquement les réglages matériels. L’arrêt rend la sélection disponible.

Le journal diffuse chaque ligne à la vue par événement. La consultation HTTP de TimoxVasio et la publication du routage gardent leurs déclencheurs indépendants.
