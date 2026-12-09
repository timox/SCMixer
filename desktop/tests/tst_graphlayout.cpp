#include <QtTest>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cmath>

#include "GraphLayout.h"

namespace {

QJsonObject readJson(const QString &name)
{
    QFile file(QStringLiteral(DESKTOP_FIXTURES "/") + name);
    if (!file.open(QIODevice::ReadOnly))
        qFatal("Données de test absentes : %s", qPrintable(name));
    return QJsonDocument::fromJson(file.readAll()).object();
}

// String(valeur).length de JavaScript, pour les identifiants numériques des groupes.
int jsStringLength(const QVariantMap &object, const QString &key)
{
    const auto it = object.constFind(key);
    if (it == object.constEnd())
        return 9; // "undefined"
    if (it->isNull())
        return 4; // "null"
    const double value = it->toDouble();
    if (std::floor(value) == value)
        return QString::number(qint64(value)).size();
    return it->toString().size();
}

// Mesures des cas de référence (jeux « base » et « sized »), fonctions simples des objets mesurés.
GraphLayoutMetrics metricsFor(const QString &name, const QJsonObject &entry)
{
    GraphLayoutMetrics m;
    m.padding = 12;
    m.rowGap = 14;
    m.railGap = 60;
    m.badge = 12;
    m.nodeWidth = 66;
    m.nodeHeight = 34;
    m.detailWidth = 164;
    m.viewportWidth = 920;
    if (entry.contains(QStringLiteral("viewportHeight")))
        m.viewportHeight = entry.value(QStringLiteral("viewportHeight")).toDouble();
    m.groupIdWidth = [](const QVariantMap &) {
        return 75.0;
    };
    m.nodePortsWidth = [](const QVariantMap &) {
        return 125.0;
    };
    m.groupTextWidth = [](const QVariantMap &g) {
        return jsStringLength(g, QStringLiteral("nodeId")) * 6.0 + 60;
    };
    m.busTextWidth = [](const QVariantMap &) {
        return 75.0;
    };
    m.rangeTextWidth = [](const QVariantMap &) {
        return 40.0;
    };
    m.countTextWidth = [](int) {
        return 85.0;
    };
    if (name == QLatin1String("sized")) {
        m.nodeTitleWidth = [](const QVariantMap &n) {
            return n.value(QStringLiteral("id")).toString().size() * 7.0;
        };
        m.nodeDetailWidth = [](const QVariantMap &n) {
            return n.value(QStringLiteral("id")).toString().size() * 9.0 + 20;
        };
    }
    return m;
}

// Les objets repris de l'instantané sont réduits à leur identifiant, comme dans la référence.
QJsonObject reduce(const QVariantMap &scene)
{
    QJsonObject result = QJsonObject::fromVariantMap(scene);
    const auto replace = [&](const char *list, const char *key) {
        QJsonArray items;
        for (const QJsonValue &v : result.value(QLatin1String(list)).toArray()) {
            QJsonObject item = v.toObject();
            item.insert(QLatin1String(key), item.value(QLatin1String(key)).toObject().value(QStringLiteral("id")));
            items.append(item);
        }
        result.insert(QLatin1String(list), items);
    };
    replace("frames", "group");
    replace("tiles", "node");
    replace("labels", "bus");
    return result;
}

// Écart décrit par son chemin, ou chaîne vide si les deux valeurs concordent.
QString difference(const QJsonValue &actual, const QJsonValue &expected, const QString &path)
{
    if (expected.isDouble() && actual.isDouble()) {
        const double a = actual.toDouble(), e = expected.toDouble();
        return std::abs(a - e) <= 1e-9 * std::max(1.0, std::abs(e))
            ? QString()
            : path + QStringLiteral(" : %1 au lieu de %2").arg(a).arg(e);
    }
    if (expected.type() != actual.type())
        return path + QStringLiteral(" : type différent");
    if (expected.isArray()) {
        const QJsonArray a = actual.toArray(), e = expected.toArray();
        if (a.size() != e.size())
            return path + QStringLiteral(" : %1 éléments au lieu de %2").arg(a.size()).arg(e.size());
        for (int i = 0; i < e.size(); ++i)
            if (const QString d = difference(a[i], e[i], path + QStringLiteral("[%1]").arg(i)); !d.isEmpty())
                return d;
        return {};
    }
    if (expected.isObject()) {
        const QJsonObject a = actual.toObject(), e = expected.toObject();
        if (a.keys() != e.keys())
            return path + QStringLiteral(" : clés ") + a.keys().join(',') + QStringLiteral(" au lieu de ")
                + e.keys().join(',');
        for (const QString &key : e.keys())
            if (const QString d = difference(a.value(key), e.value(key), path + '.' + key); !d.isEmpty())
                return d;
        return {};
    }
    return actual == expected ? QString() : path + QStringLiteral(" : valeur différente");
}

using Scene = QVariantMap;
QVariantList items(const Scene &scene, const char *key)
{
    return scene.value(QLatin1String(key)).toList();
}
double num(const QVariant &v, const char *key)
{
    return v.toMap().value(QLatin1String(key)).toDouble();
}
QString text(const QVariant &v, const char *key)
{
    return v.toMap().value(QLatin1String(key)).toString();
}
QVariant byId(const QVariantList &list, const QString &id)
{
    for (const QVariant &v : list)
        if (text(v, "id") == id)
            return v;
    return {};
}

// Traits orthogonaux à coordonnées entières, qui ne traversent aucune tuile ; un retour de lecteur ne coupe
// aucun tronc ; chaque cadre reste dans son parent.
void assertRails(const Scene &scene)
{
    const QVariantList strokes = items(scene, "strokes"), tiles = items(scene, "tiles");
    for (const QVariant &stroke : strokes) {
        const QVariantList points = stroke.toMap().value(QStringLiteral("points")).toList();
        for (int i = 1; i < points.size(); ++i) {
            const QVariantList p = points[i - 1].toList(), q = points[i].toList();
            const double x = p[0].toDouble(), y = p[1].toDouble(), xx = q[0].toDouble(), yy = q[1].toDouble();
            for (double v : {x, y, xx, yy})
                QVERIFY(std::floor(v) == v);
            QVERIFY2(x == xx || y == yy, qPrintable(QStringLiteral("non orthogonal ") + text(stroke, "path")));
            if (text(stroke, "role") == QLatin1String("reader") && y == yy) {
                for (const QVariant &trunk : strokes) {
                    if (text(trunk, "role") != QLatin1String("trunk") || text(trunk, "bus") == text(stroke, "bus"))
                        continue;
                    const QVariantList tp = trunk.toMap().value(QStringLiteral("points")).toList();
                    const double tx = tp[0].toList()[0].toDouble(), ty = tp[0].toList()[1].toDouble(),
                                 end = tp[1].toList()[1].toDouble();
                    QVERIFY2(!(tx > std::min(x, xx) && tx < std::max(x, xx) && y > ty && y < end),
                             qPrintable(QStringLiteral("le retour ") + text(stroke, "bus") + QStringLiteral(" coupe ")
                                        + text(trunk, "bus")));
                }
            }
            for (const QVariant &tv : tiles) {
                const double tx = num(tv, "x"), ty = num(tv, "y"), tw = num(tv, "w"), th = num(tv, "h");
                const bool enters = x == xx
                    ? x > tx + 1 && x < tx + tw - 1 && std::min(y, yy) < ty + th - 1 && std::max(y, yy) > ty + 1
                    : y > ty + 1 && y < ty + th - 1 && std::min(x, xx) < tx + tw - 1 && std::max(x, xx) > tx + 1;
                QVERIFY2(!enters,
                         qPrintable(QStringLiteral("le trait ") + text(stroke, "role") + ' ' + text(stroke, "path")
                                    + QStringLiteral(" traverse ") + text(tv, "id")));
            }
        }
    }
    const QVariantList frames = items(scene, "frames");
    for (const QVariant &frame : frames) {
        if (frame.toMap().value(QStringLiteral("root")).toBool())
            continue;
        const QVariant parent = byId(
            frames, frame.toMap().value(QStringLiteral("group")).toMap().value(QStringLiteral("parent")).toString());
        QVERIFY2(parent.isValid() && num(frame, "x") >= num(parent, "x") && num(frame, "y") >= num(parent, "y")
                     && num(frame, "x") + num(frame, "w") <= num(parent, "x") + num(parent, "w")
                     && num(frame, "y") + num(frame, "h") <= num(parent, "y") + num(parent, "h"),
                 qPrintable(QStringLiteral("groupe non contenu ") + text(frame, "id")));
    }
}

// Topologie synthétique : `groupCount` sources, `depth` niveaux d'imbrication, `sharedCount` rails partagés.
QVariantMap topology(int groupCount, int sharedCount, int depth)
{
    QVariantList groups, nodes, buses, edges;
    QHash<QString, QStringList> children;
    QStringList order{QStringLiteral("root")};
    QHash<QString, QVariantMap> groupData{
        {QStringLiteral("root"), QVariantMap{{"id", "root"}, {"nodeId", 0}, {"parent", QVariant::fromValue(nullptr)}}}};
    const auto group = [&](const QString &parent, const QString &id) {
        groupData.insert(id, QVariantMap{{"id", id}, {"nodeId", order.size()}, {"parent", parent}});
        order << id;
        children[parent] << id;
        return id;
    };
    const auto node = [&](const QString &parent, const QString &id) {
        nodes << QVariantMap{{"id", id},
                             {"nodeId", nodes.size() + 100},
                             {"parent", parent},
                             {"reads", QVariantList{}},
                             {"writes", QVariantList{}},
                             {"synthDef", "anonymous"}};
        children[parent] << id;
        return id;
    };
    QString parent = QStringLiteral("root");
    for (int i = 1; i < depth; i++)
        parent = group(parent, QStringLiteral("layer%1").arg(i));
    QStringList writers;
    for (int i = 0; i < groupCount; ++i)
        writers << node(group(parent, QStringLiteral("src%1").arg(i)), QStringLiteral("a%1").arg(i));
    const QString destination = group(QStringLiteral("root"), QStringLiteral("receivers"));
    for (int i = 0; i < sharedCount; i++) {
        const QString reader = node(destination, QStringLiteral("r%1").arg(i)), id = QStringLiteral("b%1").arg(i);
        buses << QVariantMap{
            {"id", id}, {"first", i * 2}, {"width", 2}, {"writers", writers}, {"readers", QStringList{reader}}};
        for (const QString &writer : writers)
            edges << QVariantMap{{"from", writer}, {"to", reader}, {"bus", id}, {"feedback", false}};
    }
    group(QStringLiteral("root"), QStringLiteral("empty"));
    for (const QString &id : order) {
        QVariantMap g = groupData.value(id);
        g.insert(QStringLiteral("children"), children.value(id));
        groups << g;
    }
    return {{"groups", groups}, {"nodes", nodes}, {"buses", buses}, {"edges", edges}};
}

} // namespace

// Référence : dispositions de la carte du signal produites par la version JavaScript d'origine
// (qml/panels/GraphLayout.js, retirée après le portage). Après une modification voulue de la disposition,
// régénérer avec SCMIXER_UPDATE_GRAPH_REFERENCE=1 tst_graphlayout et relire le diff du fichier.
class TestGraphLayout : public QObject
{
    Q_OBJECT
    QJsonObject m_reference;
    QHash<QString, QJsonObject> m_updated;

private slots:
    void cleanupTestCase()
    {
        if (!qEnvironmentVariableIsSet("SCMIXER_UPDATE_GRAPH_REFERENCE") || m_updated.isEmpty())
            return;
        QJsonArray cases;
        for (const QJsonValue &item : m_reference.value(QStringLiteral("cases")).toArray()) {
            QJsonObject entry = item.toObject();
            entry.insert(QStringLiteral("expected"), m_updated.value(entry.value(QStringLiteral("name")).toString()));
            cases.append(entry);
        }
        m_reference.insert(QStringLiteral("cases"), cases);
        QFile file(QStringLiteral(DESKTOP_FIXTURES "/graph-layout-reference.json"));
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        file.write(QJsonDocument(m_reference).toJson(QJsonDocument::Compact));
    }

    void matchesReference_data()
    {
        QTest::addColumn<QJsonObject>("entry");
        const QJsonObject parity = readJson(QStringLiteral("graph-layout-reference.json"));
        m_reference = parity;
        for (const QJsonValue &item : parity.value(QStringLiteral("cases")).toArray()) {
            QJsonObject entry = item.toObject();
            entry.insert(
                QStringLiteral("snapshotData"),
                parity.value(QStringLiteral("snapshots")).toObject().value(entry.value("snapshot").toString()));
            QTest::newRow(qPrintable(entry.value(QStringLiteral("name")).toString())) << entry;
        }
    }

    void matchesReference()
    {
        QFETCH(QJsonObject, entry);
        const QVariantMap snapshot = entry.value(QStringLiteral("snapshotData")).toObject().toVariantMap();
        const QVariantMap scene
            = GraphLayout::project(snapshot, entry.value(QStringLiteral("level")).toInt(),
                                   entry.value(QStringLiteral("folded")).toObject().toVariantMap(),
                                   metricsFor(entry.value(QStringLiteral("metrics")).toString(), entry));
        const QJsonObject actual = reduce(scene);
        if (qEnvironmentVariableIsSet("SCMIXER_UPDATE_GRAPH_REFERENCE")) {
            m_updated.insert(entry.value(QStringLiteral("name")).toString(), actual);
            return;
        }
        const QString d = difference(actual, entry.value(QStringLiteral("expected")), QStringLiteral("scène"));
        QVERIFY2(d.isEmpty(), qPrintable(d));
    }

    void syntheticTopologiesKeepRailsReadable_data()
    {
        QTest::addColumn<int>("groups");
        QTest::addColumn<int>("shared");
        QTest::addColumn<int>("depth");
        QFile file(QStringLiteral(DESKTOP_FIXTURES "/graph-layout-cases.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        for (const QJsonValue &v : QJsonDocument::fromJson(file.readAll()).array()) {
            const QJsonObject c = v.toObject();
            QTest::newRow(qPrintable(QStringLiteral("%1/%2/%3")
                                         .arg(c["groups"].toInt())
                                         .arg(c["sharedBuses"].toInt())
                                         .arg(c["depth"].toInt())))
                << c["groups"].toInt() << c["sharedBuses"].toInt() << c["depth"].toInt();
        }
    }
    void syntheticTopologiesKeepRailsReadable()
    {
        QFETCH(int, groups);
        QFETCH(int, shared);
        QFETCH(int, depth);
        const QVariantMap snapshot = topology(groups, shared, depth);
        for (int level : {0, 1, 2}) {
            const Scene scene = GraphLayout::project(snapshot, level, {}, metricsFor(QStringLiteral("base"), {}));
            const QVariantList strokes = items(scene, "strokes");
            QCOMPARE(std::count_if(strokes.begin(), strokes.end(),
                                   [](const QVariant &s) { return text(s, "role") == "trunk"; }),
                     qsizetype(shared));
            QCOMPARE(items(scene, "tiles").size(), snapshot.value("nodes").toList().size());
            QVERIFY(num(byId(items(scene, "frames"), "empty"), "h") > 0);
            assertRails(scene);
        }
    }

    void realisticFixtureKeepsSourcesAndLabels()
    {
        const QVariantMap fixture = readJson(QStringLiteral("signal-topology.json")).toVariantMap();
        const GraphLayoutMetrics m = metricsFor(QStringLiteral("base"), {});
        const Scene overview = GraphLayout::project(fixture, 0, {}, m);
        for (const char *id : {"vlc", "mixxx", "firefoxwasapi", "renoise910"}) {
            const QVariant card = byId(items(overview, "frames"), id);
            QVERIFY(card.toMap().value("folded").toBool() && card.toMap().value("summaryCard").toBool());
            QStringList order;
            for (const QVariant &t : items(overview, "tiles"))
                if (text(t, "parent") == id)
                    order << text(t, "id");
            QCOMPARE(order, byId(fixture.value("groups").toList(), id).toMap().value("children").toStringList());
            const QVariantList labels = items(overview, "labels");
            QVERIFY(std::any_of(labels.begin(), labels.end(), [&](const QVariant &l) {
                return num(l, "y") > num(card, "y") && num(l, "y") < num(card, "y") + num(card, "h")
                    && num(l, "x") > num(card, "x") && num(l, "x") < num(card, "x") + num(card, "w");
            }));
        }
        assertRails(overview);
        QVERIFY(byId(items(overview, "frames"), "sources").toMap().value("organization").toBool());
        QVariantList outputs;
        for (const QVariant &t : items(overview, "tiles"))
            if (t.toMap().value("readerCard").toBool())
                outputs << t;
        QCOMPARE(outputs.size(), 2);
        QVERIFY(num(outputs[0], "y") + num(outputs[0], "h") < num(outputs[1], "y"));
        for (const QVariant &t : outputs)
            QVERIFY(!t.toMap().value("compact").toBool() && num(t, "w") >= m.detailWidth);
        for (int level : {1, 2})
            assertRails(GraphLayout::project(fixture, level, {{"firefoxwasapi", true}, {"renoise910", true}}, m));
    }

    void everyBusHasOneSelectableLabel()
    {
        const QVariantMap fixture = readJson(QStringLiteral("signal-topology.json")).toVariantMap();
        const GraphLayoutMetrics m = metricsFor(QStringLiteral("base"), {});
        QStringList expected;
        for (const QVariant &b : fixture.value("buses").toList())
            expected << text(b, "id");
        expected.sort();
        const QStringList outputChildren
            = byId(fixture.value("groups").toList(), "outputs").toMap().value("children").toStringList();
        for (int level : {0, 1, 2}) {
            for (const QVariantMap &folds : {QVariantMap{}, QVariantMap{{"sources", true}},
                                             QVariantMap{{"outputs", true}}, QVariantMap{{"session", true}}}) {
                const Scene scene = GraphLayout::project(fixture, level, folds, m);
                const QVariantList labels = items(scene, "labels");
                QStringList ids;
                for (const QVariant &l : labels)
                    ids << l.toMap().value("bus").toMap().value("id").toString();
                ids.sort();
                QCOMPARE(ids, expected);
                for (int i = 0; i < labels.size(); ++i)
                    for (int j = i + 1; j < labels.size(); ++j) {
                        const QVariant &a = labels[i], &b = labels[j];
                        QVERIFY(std::abs(num(a, "y") - num(b, "y")) >= m.padding + m.badge
                                || num(a, "x") + num(a, "width") <= num(b, "x")
                                || num(b, "x") + num(b, "width") <= num(a, "x"));
                    }
                if (folds.contains("session"))
                    continue;
                QVariantList visible;
                for (const QVariant &t : items(scene, "tiles"))
                    if (text(t, "parent") == "outputs")
                        visible << t;
                QStringList order;
                for (const QVariant &t : visible)
                    order << text(t, "id");
                QCOMPARE(order, outputChildren);
                for (int i = 1; i < visible.size(); ++i)
                    QVERIFY(visible[i].toMap().value("compact").toBool()
                                ? num(visible[i], "x") > num(visible[i - 1], "x")
                                : num(visible[i], "y") > num(visible[i - 1], "y"));
            }
        }
    }

    void siblingRowsAlignPublishedKeys()
    {
        const auto hint = [](const char *key, const char *label = nullptr) {
            QVariantMap h{{"alignKey", key}};
            if (label)
                h.insert("alignLabel", label);
            return h;
        };
        QVariantList groups{
            QVariantMap{{"id", "root"}, {"children", QStringList{"a", "b"}}},
            QVariantMap{{"id", "a"}, {"parent", "root"}, {"children", QStringList{"first", "extra", "last"}}},
            QVariantMap{{"id", "b"}, {"parent", "root"}, {"children", QStringList{"one", "two"}}}};
        const QVariantList nodes{QVariantMap{{"id", "first"}, {"parent", "a"}, {"hints", hint("A", "Début")}},
                                 QVariantMap{{"id", "extra"}, {"parent", "a"}},
                                 QVariantMap{{"id", "last"}, {"parent", "a"}, {"hints", hint("B")}},
                                 QVariantMap{{"id", "one"}, {"parent", "b"}, {"hints", hint("A")}},
                                 QVariantMap{{"id", "two"}, {"parent", "b"}, {"hints", hint("B")}}};
        const GraphLayoutMetrics m = metricsFor(QStringLiteral("base"), {});
        for (int level : {1, 2}) {
            const QVariantList tiles
                = items(GraphLayout::project({{"groups", groups}, {"nodes", nodes}}, level, {}, m), "tiles");
            QCOMPARE(num(byId(tiles, "first"), "x"), num(byId(tiles, "one"), "x"));
            QCOMPARE(num(byId(tiles, "last"), "x"), num(byId(tiles, "two"), "x"));
            QVERIFY(num(byId(tiles, "extra"), "x") + num(byId(tiles, "extra"), "w") < num(byId(tiles, "last"), "x"));
            QCOMPARE(text(byId(tiles, "one"), "columnLabel"), QString());
            QCOMPARE(text(byId(tiles, "first"), "columnLabel"), QStringLiteral("Début"));
        }
        QVariantMap b = groups[2].toMap();
        b.insert("children", QStringList{"two", "one"});
        groups[2] = b;
        const QVariantList tiles
            = items(GraphLayout::project({{"groups", groups}, {"nodes", nodes}}, 1, {}, m), "tiles");
        QVERIFY(num(byId(tiles, "two"), "x") < num(byId(tiles, "one"), "x"));
    }

    void busSkipsUnknownPortsAndWideOutputCards()
    {
        QVariantMap topo = readJson(QStringLiteral("signal-topology.json")).toVariantMap();
        QVariantList groups = topo.value("groups").toList(), buses = topo.value("buses").toList(),
                     edges = topo.value("edges").toList();
        const QStringList mixxx = byId(groups, "mixxx").toMap().value("children").toStringList();
        const QString from = mixxx[0], to = mixxx[2];
        for (const QVariant &b : buses)
            if (b.toMap().value("writers").toStringList().contains(from)
                && b.toMap().value("readers").toStringList().contains(to)) {
                edges << QVariantMap{{"from", from}, {"to", to}, {"bus", text(b, "id")}};
                break;
            }
        const QStringList outputs = byId(groups, "outputs").toMap().value("children").toStringList();
        const QString reader = outputs[1], writer = outputs[0];
        buses << QVariantMap{{"id", "private-output"},
                             {"first", 350},
                             {"width", 2},
                             {"writers", QStringList{writer}},
                             {"readers", QStringList{reader}}};
        edges << QVariantMap{{"from", writer}, {"to", reader}, {"bus", "private-output"}};
        topo.insert("buses", buses);
        topo.insert("edges", edges);
        GraphLayoutMetrics m = metricsFor(QStringLiteral("base"), {});
        m.nodeDetailWidth = [reader](const QVariantMap &n) {
            return n.value("id").toString() == reader ? 390.0 : 112.0;
        };
        assertRails(GraphLayout::project(topo, 2, {}, m));
    }

    void engineTopologyHonoursTheContract()
    {
        const QVariantMap topology = readJson(QStringLiteral("engine-topology.json")).toVariantMap();
        QCOMPARE(GraphLayout::contractIssues(topology), QStringList());
        for (int level : {0, 1, 2}) {
            const Scene scene = GraphLayout::project(topology, level, {}, metricsFor(QStringLiteral("base"), {}));
            QCOMPARE(items(scene, "tiles").size(), topology.value("nodes").toList().size());
            assertRails(scene);
        }
        // Un champ renommé est signalé.
        QVariantList buses = topology.value("buses").toList();
        QVariantMap bus = buses[0].toMap();
        bus.insert("hardware", bus.take("hardwareOutput"));
        buses[0] = bus;
        QVariantMap renamed = topology;
        renamed.insert("buses", buses);
        QCOMPARE(GraphLayout::contractIssues(renamed), QStringList{QStringLiteral("buses[0].hardwareOutput")});
    }

    void overviewSharesSurplusHeightBetweenCards()
    {
        const QVariantMap fixture = readJson(QStringLiteral("signal-topology.json")).toVariantMap();
        GraphLayoutMetrics m = metricsFor(QStringLiteral("base"), {});
        const Scene natural = GraphLayout::project(fixture, 0, {}, m);
        const double height = natural.value("height").toDouble() + 300;
        m.viewportHeight = height;
        const Scene expanded = GraphLayout::project(fixture, 0, {}, m);
        const auto cards = [](const Scene &scene) {
            QVariantList result;
            for (const QVariant &f : items(scene, "frames"))
                if (f.toMap().value("summaryCard").toBool())
                    result << f;
            return result;
        };
        QCOMPARE(cards(natural).size(), 4);
        QVERIFY(num(cards(expanded)[3], "y") >= num(cards(natural)[3], "y") + 290);
        QVERIFY(expanded.value("height").toDouble() <= height && expanded.value("height").toDouble() >= height - 3);
        assertRails(expanded);
        m.viewportHeight = 200;
        QCOMPARE(GraphLayout::project(fixture, 0, {}, m).value("height").toDouble(),
                 natural.value("height").toDouble());
    }
};

QTEST_GUILESS_MAIN(TestGraphLayout)
#include "tst_graphlayout.moc"
