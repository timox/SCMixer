#pragma once

#include <QJSValue>
#include <QObject>
#include <QVariantMap>
#include <functional>
#include <limits>

// Disposition de la carte du signal (instantané de topologie → cadres, tuiles, traits, étiquettes, points).
// La géométrie dépend de l'ordre d'exécution et de l'appartenance aux bus, jamais des genres affichés.
// Portage de qml/panels/GraphLayout.js, vérifié contre lui par tests/tst_graphlayout.cpp.
struct GraphLayoutMetrics
{
    using Measure = std::function<double(const QVariantMap &)>;
    double padding = 0, rowGap = 0, railGap = 0, badge = 0, nodeWidth = 0, nodeHeight = 0, detailWidth = 0;
    // Absent : NaN, comme une propriété indéfinie en JavaScript (les calculs qui en dépendent restent sans effet).
    double viewportWidth = std::numeric_limits<double>::quiet_NaN();
    double viewportHeight = std::numeric_limits<double>::quiet_NaN();
    Measure groupIdWidth, nodePortsWidth, nodeTitleWidth, nodeDetailWidth, groupTextWidth, busTextWidth, rangeTextWidth;
    std::function<double(int)> countTextWidth;
};

namespace GraphLayout {
// `level` : 0 vue d'ensemble, 1 normal, 2 détaillé. `folded` : identifiant de groupe → replié.
QVariantMap project(const QVariantMap &snapshot, int level, const QVariantMap &folded,
                    const GraphLayoutMetrics &metrics);
// Champs de l'instantané (contrat SignalTopology) que la carte lit, absents ou de mauvais type. Vide si conforme.
QStringList contractIssues(const QVariantMap &snapshot);
} // namespace GraphLayout

class QJSEngine;

// Accès QML (singleton SCMixer.Graph/GraphLayout) : les mesures de texte restent des fonctions JavaScript
// (FontMetrics de la vue), appelées par la disposition C++.
class SignalGraphLayout : public QObject
{
    Q_OBJECT
public:
    explicit SignalGraphLayout(QJSEngine *engine, QObject *parent = nullptr);
    Q_INVOKABLE QVariantMap project(const QVariant &snapshot, int level, const QVariant &folded,
                                    const QJSValue &metrics) const;

private:
    QJSEngine *m_engine;
};

// Enregistre SCMixer.Graph 1.0 GraphLayout (application et banc de tests QML).
void registerGraphLayoutType();
