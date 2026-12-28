// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../experiments/qt-faust/portable/MixerSurface.h"
#include <QtTest>
#include <limits>

namespace {
QJsonObject fixture(const char *name)
{
    QFile file(QString(DESKTOP_FIXTURES) + "/" + QString::fromLatin1(name));
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

Mixer::Options optionsFor(const QJsonObject &graph, const QJsonObject &layout, const QJsonObject &eq,
                          Mixer::ValueStore &store)
{
    Mixer::Options options;
    options.graph = graph;
    options.layout = layout;
    options.eqContract = eq;
    options.bind = [&store](const QString &key) {
        return store.bind(key);
    };
    return options;
}
} // namespace

class TestHostSurface : public QObject
{
    Q_OBJECT
private slots:
    void hostAutomationUsesSavedSurface()
    {
        const auto model = fixture("vst3-model.json");
        QVERIFY(!model.isEmpty());
        const auto graph = model["portable"].toObject();
        const auto layout = model["maquette"]["layout"].toObject();
        Mixer::ValueStore store(graph);
        auto options = optionsFor(graph, layout, model["portableEq"].toObject(), store);
        bool connected = true;
        options.bind = [&, bind = options.bind](const QString &key) {
            return connected ? bind(key) : nullptr;
        };
        Mixer::Surface surface([] {}, options);
        QVERIFY(surface.coversControls());
        const auto laneId = graph["lanes"].toArray().at(0)["id"].toString();
        const auto key = Mixer::valueKey(laneId, 0, "mxVar0");
        Mixer::ValueControl *knob = nullptr;
        for (auto *child : surface.findChildren<QWidget *>())
            if (child->property("mixerKey").toString() == key)
                knob = static_cast<Mixer::ValueControl *>(child);
        QVERIFY(knob);
        QList<QStringList> edits;
        surface.valuesEdited = [&edits](const QStringList &keys) {
            edits.append(keys);
        };
        QString error;
        QVERIFY2(surface.observeHostValues({{key, -12.f}}, error), qPrintable(error));
        QCOMPARE(knob->value(), -12.);
        QCOMPARE(store.bind(key)->load(), -12.f);
        QVERIFY(edits.isEmpty());
        knob->setValueNotify(-6.);
        QCOMPARE(store.bind(key)->load(), -6.f);
        QCOMPARE(edits, QList<QStringList>{QStringList{key}});
        // A bad event must not partially apply another valid value from the batch.
        QVERIFY(!surface.observeHostValues({{key, -18.f}, {"unknown", 1.f}}, error));
        QVERIFY(error.contains("unknown"));
        QVERIFY(!surface.observeHostValues({{key, std::numeric_limits<float>::quiet_NaN()}}, error));
        QVERIFY(error.contains(key) && error.contains("non finie"));
        connected = false;
        QVERIFY(!surface.observeHostValues({{key, -15.f}}, error));
        QVERIFY(error.contains(key) && error.contains("Liaison DSP"));
        connected = true;
        QCOMPARE(knob->value(), -6.);
        QCOMPARE(store.bind(key)->load(), -6.f);
        QVERIFY(surface.observeHostValues({{key, -6.f}}, error));
        QVERIFY(error.isEmpty());
        QCOMPARE(edits.size(), 1);
    }

    void equalizerAutomationUpdatesAsOneEvent()
    {
        const auto model = fixture("portable-model.json");
        const auto original = model["portable"].toObject();
        QJsonObject eq;
        for (const QJsonValue row : original["lanes"].toArray())
            for (const QJsonValue op : row["ops"].toArray())
                if (op["family"] == "output.eq") {
                    eq = op.toObject();
                    break;
                }
        QVERIFY(!eq.isEmpty());
        eq["id"] = "eq-in-host";
        const auto lane
            = QJsonObject{{"id", "host-main"}, {"kind", "source"},      {"name", "Signal hôte"},       {"width", 2},
                          {"busCount", 0},     {"ops", QJsonArray{eq}}, {"destinations", QJsonArray{}}};
        const QJsonObject graph{{"host", QJsonObject{}}, {"lanes", QJsonArray{lane}}};
        Mixer::ValueStore store(graph);
        Mixer::Surface surface([] {}, optionsFor(graph, {}, model["portableEq"].toObject(), store));
        QVERIFY(surface.coversControls());
        auto *editor = surface.equalizer(0);
        QVERIFY(editor);
        const auto low = Mixer::valueKey("host-main", 0, "eqLowMidFreq");
        const auto high = Mixer::valueKey("host-main", 0, "eqMidHighFreq");
        QVERIFY(store.bind(low));
        QVERIFY(store.bind(high));
        int edits = 0;
        surface.valuesEdited = [&edits](const QStringList &) {
            ++edits;
        };
        // Raise the lower crossover above the previous upper crossover, but below the new one.
        QString error;
        QVERIFY2(surface.observeHostValues({{low, 6000.f}, {high, 8000.f}}, error), qPrintable(error));
        QCOMPARE(editor->state().number("lowMidFreq"), 6000.);
        QCOMPARE(editor->state().number("midHighFreq"), 8000.);
        QCOMPARE(store.bind(low)->load(), 6000.f);
        QCOMPARE(store.bind(high)->load(), 8000.f);
        QCOMPARE(edits, 0);
    }
};

QTEST_MAIN(TestHostSurface)
#include "tst_hostsurface.moc"
