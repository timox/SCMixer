#pragma once

#include <QObject>
#include <QString>
#include <functional>

// Démarrage de scsynth au lancement de l'interface : au premier état reçu du moteur, s'il est arrêté, une seule
// demande de démarrage. Un moteur déjà en marche ou en transition est laissé tel quel, et un échec de la session
// précédente (« failed ») n'est pas relancé : l'utilisateur le voit et relance par « Démarrer ».
class EngineAutoStart : public QObject
{
    Q_OBJECT
public:
    // `start` lance la demande et appelle son rappel avec un message d'erreur, vide en cas de succès.
    using Starter = std::function<void(std::function<void(const QString &error)>)>;
    explicit EngineAutoStart(Starter start, QObject *parent = nullptr);

    // À appeler à chaque état reçu du moteur (champ `status`).
    void observe(const QString &status);
    bool decided() const { return m_decided; }

signals:
    void failed(const QString &message);

private:
    Starter m_start;
    bool m_decided = false;
};
