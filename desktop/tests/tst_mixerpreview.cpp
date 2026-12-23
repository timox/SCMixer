#include "MixerPreview.h"
#include "FakeApiTransport.h"
#include <QtTest>
#include <QQmlEngine>

namespace {
// Model served by GET /api/models/{id} for the Mixxx starting template (node engine/tools/export-fixtures.mjs).
QJsonObject portableModel()
{
    QFile file(DESKTOP_FIXTURES "/portable-model.json");
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(file.readAll()).object();
}
QJsonObject portableGraph()
{
    return portableModel()["portable"].toObject();
}
// Family of the bricks catalog whose name ends with `suffix` (variants are keyed by their identifier).
QString familyOf(const QString &suffix)
{
    for (const auto &item : portableModel()["bricks"].toArray())
        if (item.toObject()["name"].toString().endsWith(suffix))
            return item.toObject()["id"].toString();
    return {};
}
// Index of the operation of a lane that belongs to `family`, or -1.
int opOf(const QJsonObject &graph, int lane, const QString &family)
{
    const auto ops = graph["lanes"].toArray().at(lane).toObject()["ops"].toArray();
    for (int i = 0; i < ops.size(); ++i)
        if (ops.at(i).toObject()["family"].toString() == family)
            return i;
    return -1;
}
QString laneId(const QJsonObject &graph, int lane)
{
    return graph["lanes"].toArray().at(lane).toObject()["id"].toString();
}
// Control name of a variant's setting by its label (mxVar0, mxVar1…).
QString variantControl(const QJsonObject &graph, int lane, int op, const QString &label)
{
    const auto controls = graph["lanes"].toArray().at(lane).toObject()["ops"].toArray().at(op).toObject()["controls"];
    for (const auto &item : controls.toArray())
        if (item.toObject()["label"].toString() == label)
            return item.toObject()["control"].toString();
    return {};
}
// The bricks have no moc: find them by object name, never by type alone.
template<class T> QList<T *> bricks(QWidget *root, const QString &name)
{
    QList<T *> list;
    for (auto *widget : root->findChildren<QWidget *>(name))
        list.append(static_cast<T *>(widget));
    return list;
}
template<class T> T *control(QWidget *root, int strip, const QString &key)
{
    for (auto *widget : root->findChildren<QWidget *>())
        if (widget->property("mixerStrip").toInt() == strip && widget->property("mixerKey").toString() == key)
            return static_cast<T *>(widget);
    return nullptr;
}
struct Bench
{
    Mixer::ValueStore store;
    Mixer::Options options;
    explicit Bench(const QJsonObject &graph, const QJsonObject &layout = {})
        : store(graph)
    {
        options.graph = graph;
        options.layout = layout;
        options.eqContract = portableModel()["portableEq"].toObject();
        options.bind = [this](const QString &key) {
            return store.bind(key);
        };
    }
};
} // namespace

class TestMixerPreview : public QObject
{
    Q_OBJECT
private slots:
    void fixedLayoutAndExport()
    {
        QQmlEngine engine;
        const int id = qmlRegisterSingletonType(QUrl::fromLocalFile(DESKTOP_SOURCES "/qml/theme/Theme.qml"),
                                                "Test.Theme", 1, 0, "Theme");
        auto theme = engine.singletonInstance<QObject *>(id);
        QVERIFY(theme);
        QCoreApplication::setApplicationVersion("0.2.34");
        const auto revision = QString(64, 'a'), savedRevision = QString(64, 'b');
        const auto graph = portableGraph();
        QVariantMap maquette, built;
        auto backend = [&](auto action, QObject *owner, const QVariantMap &body, ApiClient::Callback reply) {
            if (action == MixerPreview::ModelAction::Save) {
                maquette = body;
                maquette["layoutRevision"] = savedRevision;
                static_cast<MixerPreview *>(owner)->applyModelChange(
                    QJsonObject{{"revision", revision}, {"maquette", QJsonObject::fromVariantMap(maquette)}});
                reply({maquette, {}, {}});
            } else if (action == MixerPreview::ModelAction::Export) {
                QVariantMap exported{{"format", "scmixer.mixer.v3"},
                                     {"graph", graph.toVariantMap()},
                                     {"layout", maquette["layout"]},
                                     {"model", body}};
                reply({exported, {}, {}});
            } else if (action == MixerPreview::ModelAction::Build) {
                built = body;
                reply({QVariantMap{{"request", "scmixer-0123abcd"}, {"characters", 7109}}, {}, {}});
            }
        };
        const QJsonArray oneStep{QJsonObject{{"label", "Compresseur multibande"}, {"bypass", false}}};
        QJsonArray columns;
        for (const auto first : {9, 11, 13})
            columns.append(
                QJsonObject{{"name", QString("Platine %1").arg(first)}, {"first", first}, {"steps", oneStep}});
        {
            MixerPreview blocked(
                "Circuit",
                QJsonDocument(QJsonObject{{"columns", columns},
                                          {"problems", QJsonArray{"Platine 9 · VCF « Comp » indisponible"}}})
                    .toJson(),
                theme, [](auto, auto, auto) { return false; }, QString(64, 'b'), {}, backend);
            const auto strips = blocked.findChildren<QGroupBox *>("circuit-column");
            QCOMPARE(strips.size(), 3);
            QCOMPARE(strips.at(2)->title(), QString("Platine 13"));
            QVERIFY(blocked.compatibilityError().contains("Platine 9"));
            QVERIFY(!blocked.findChild<QPushButton *>("associate-mixer-layout")->isEnabled());
        }
        QStringList sheets;
        const auto model = portableModel();
        const auto catalog = model["bricks"].toArray();
        QVERIFY(!catalog.isEmpty());
        const auto eq = familyOf("DJ EQ 4"), vcf = familyOf("DJ VCF");
        const auto body = variantControl(graph, 0, opOf(graph, 0, eq), "bodyDb");
        QVERIFY(!body.isEmpty());
        const auto fullPreview = [&] {
            auto data = model;
            data["maquette"] = QJsonObject::fromVariantMap(maquette);
            return QJsonDocument(data).toJson();
        };
        MixerPreview preview(
            "Nom privé", fullPreview(), theme,
            [&](QString scope, QString stage, QString) {
                sheets << scope + "/" + stage;
                return stage != "mix";
            },
            revision, {}, backend);
        QVERIFY(!preview.styleSheet().contains("@"));
        QVERIFY(preview.styleSheet().contains(theme->property("fontMono").toString()));
        auto menu = preview.findChild<QMenu *>("mixer-dsp-menu");
        QVERIFY(menu && menu->isEnabled());
        for (auto action : menu->actions())
            action->trigger();
        // One sheet per family of the graph, as published by the engine.
        QVERIFY(sheets.contains("lane/scmixer.djeq") && sheets.contains("lane/scmixer.djvcf"));
        QVERIFY(sheets.contains("source/input") && sheets.contains("output/eq") && sheets.contains("output/mix"));
        // Every frame of the portable opens its DSP sheet through the engine.
        sheets.clear();
        const auto frames = preview.findChildren<QFrame *>("brick-panel");
        auto vcfFrame = std::find_if(frames.cbegin(), frames.cend(),
                                     [&](auto *frame) { return frame->property("portableDsp") == vcf; });
        QVERIFY(vcfFrame != frames.cend());
        (*vcfFrame)->findChild<QToolButton *>("brick-sheet")->click();
        QCOMPARE(sheets, QStringList{"lane/scmixer.djvcf"});
        preview.show();
        auto boxes = preview.findChildren<QGroupBox *>("mixer-strip");
        QCOMPARE(boxes.size(), 6);
        QCOMPARE(boxes[0]->title(), QString("Platine 1 · 1,2"));
        QCOMPARE(boxes[4]->title(), QString("Master · 1–2"));
        QCOMPARE(boxes[5]->title(), QString("Cue · 3–4"));
        QCOMPARE(preview.findChildren<QWidget *>("brick-meter").size(), 6);
        const auto customize = preview.findChild<QPushButton *>("customize-mixer-layout");
        QVERIFY(customize);
        QTimer::singleShot(0, [&] {
            auto editor = qobject_cast<QDialog *>(QApplication::activeModalWidget());
            QVERIFY(editor);
            auto closeEditor = qScopeGuard([editor] { editor->reject(); });
            auto live = editor->findChild<QScrollArea *>("live-mixer-layout");
            QVERIFY(live && live->widget());
            // Step 1: the editor lists the families of the engine catalog with their settings.
            for (const auto &family : catalog)
                QVERIFY(editor->findChild<QGroupBox *>("brick-dsp-" + family.toObject()["id"].toString()));
            auto knob = editor->findChild<QComboBox *>("brick-knob-variant");
            knob->setCurrentIndex(knob->findData("arc"));
            editor->findChild<QCheckBox *>("brick-param-" + eq + "." + body)->setChecked(false);
            auto order = editor->findChild<QListWidget *>("mixer-column-order");
            QVERIFY(order && order->count() == 4);
            order->setCurrentRow(1);
            editor->findChild<QPushButton *>("column-move-left")->click();
            QCOMPARE(order->item(0)->data(Qt::UserRole).toInt(), 1);
            QTRY_VERIFY([&] {
                const auto knobs = bricks<Mixer::Knob>(live->widget(), "brick-knob");
                const bool arc = std::any_of(knobs.begin(), knobs.end(), [](const auto *k) {
                    return k->property("brickStyle").toInt() == Mixer::Knob::Arc;
                });
                return arc && std::none_of(knobs.begin(), knobs.end(), [&](const auto *k) {
                           return k->property("mixerKey").toString().endsWith(":" + body)
                               && k->property("portableFamily").toString() == eq;
                       });
            }());
            closeEditor.dismiss();
            editor->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
        });
        customize->click();
        QVERIFY(preview.findChild<QTextBrowser *>("mixer-notice")->toPlainText().contains("FaustCollision"));
        QVERIFY(preview.findChild<QTextBrowser *>("mixer-notice")->toPlainText().contains(eq + "." + body));
        const auto info = preview.findChild<QTextBrowser *>("mixer-info")->toPlainText();
        QVERIFY(info.contains("Nom privé") && info.contains("timox.github.io") && info.contains("0.2.34"));
        auto surface = preview.findChild<QScrollArea *>()->widget();
        auto *mixer = static_cast<Mixer::Surface *>(surface);
        QVERIFY(mixer->coversControls());
        auto associate = preview.findChild<QPushButton *>("associate-mixer-layout");
        QVERIFY(associate && associate->isEnabled());
        associate->click();
        MixerPreview reopened(
            "Nom privé", fullPreview(), theme, [](auto, auto, auto) { return false; }, revision, {}, backend);
        QVERIFY(!reopened.findChild<QPushButton *>("associate-mixer-layout")->isEnabled());
        const QJsonObject expected{
            {"interface", QJsonObject{{"knob", "arc"}, {"constants", QJsonArray{eq + "." + body}}}},
            {"columnOrder", QJsonArray{1, 0, 2, 3}}};
        QCOMPARE(QJsonObject::fromVariantMap(maquette["layout"].toMap()), expected);
        QTimer::singleShot(0, [&] {
            auto editor = qobject_cast<QDialog *>(QApplication::activeModalWidget());
            QVERIFY(editor);
            auto closeEditor = qScopeGuard([editor] { editor->reject(); });
            editor->findChild<QPushButton *>("brick-add-tab")->click();
            auto tabs = editor->findChild<QListWidget *>("brick-tabs");
            QCOMPARE(tabs->count(), 1);
            tabs->item(0)->setText("Filtre");
            auto vcfTab = editor->findChild<QComboBox *>("brick-tab-" + vcf);
            QTRY_COMPARE(vcfTab->count(), 2);
            vcfTab->setCurrentIndex(1);
            auto live = editor->findChild<QScrollArea *>("live-mixer-layout");
            QTRY_VERIFY(live->findChild<QWidget *>("mixer-tab-1")
                        && live->findChild<QWidget *>("mixer-tab-1")->findChildren<QFrame *>("brick-panel").size()
                            == 4);
            // Preview of one strip: the others are hidden, the maquette still applies to all of them.
            auto focus = editor->findChild<QComboBox *>("live-strip-focus");
            QVERIFY(focus && focus->count() > 2);
            focus->setCurrentIndex(2);
            const int kept = focus->currentData().toInt();
            for (auto *box : live->widget()->findChildren<QGroupBox *>("mixer-strip"))
                QCOMPARE(!box->isHidden(), box->property("mixerStrip").toInt() == kept);
            focus->setCurrentIndex(0);
            // Title of a processing step and Fiche buttons hidden.
            editor->findChild<QLineEdit *>("brick-title-" + vcf)->setText("Filtre DJ");
            editor->findChild<QCheckBox *>("brick-sheets")->setChecked(false);
            closeEditor.dismiss();
            editor->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
        });
        customize->click();
        QVERIFY(associate->isEnabled());
        associate->click();
        const auto chosen = QJsonObject::fromVariantMap(maquette["layout"].toMap())["interface"].toObject();
        QCOMPARE(chosen["sheets"].toBool(true), false);
        QCOMPARE(chosen["dsp"].toObject()[vcf].toObject()["label"].toString(), QString("Filtre DJ"));
        auto launch = preview.findChild<QAction *>("launch-portable-build");
        QVERIFY(launch && launch->isEnabled());
        preview.findChild<QAction *>("verify-portable-audio")->setChecked(true);
        launch->trigger();
        QCOMPARE(built["revision"].toString(), revision);
        QCOMPARE(built["layoutRevision"].toString(), savedRevision);
        QCOMPARE(built["scmixerVersion"].toString(), QString("0.2.34"));
        QCOMPARE(built["verifyAudio"].toBool(), true);
        QTRY_VERIFY(preview.findChild<QLabel *>("mixer-preview-status")->text().contains("scmixer-0123abcd"));
    }

    void maquetteLabelsColorsShapesAndSheets()
    {
        const auto graph = portableGraph();
        const auto eq = familyOf("DJ EQ 4");
        const int op = opOf(graph, 0, eq);
        const auto bassControl = variantControl(graph, 0, op, "bassDb");
        Bench bench(
            graph,
            QJsonObject{
                {"interface",
                 QJsonObject{
                     {"knob", "needle"},
                     {"fader", "led"},
                     {"sheets", false},
                     {"labels",
                      QJsonObject{{eq + "." + bassControl, "Basses"},
                                  {"output.mix.mute", "Coupure"},
                                  {"output.eq.eqLow", "Grave de sortie"},
                                  {"mix.cue", "Pré-écoute"}}},
                     {"dsp",
                      QJsonObject{{eq, QJsonObject{{"knob", "dots"}, {"label", "EQ de platine"}, {"color", "#ff8800"}}},
                                  {"mix", QJsonObject{{"color", "#22aa44"}}}}}}}});
        QStringList links;
        bench.options.help = [&](QString scope, QString stage, QString) {
            links << scope + "/" + stage;
        };
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        // No Fiche button when the maquette hides them.
        QVERIFY(mixer.findChildren<QToolButton *>("brick-sheet").isEmpty());
        const auto bass = Mixer::valueKey(laneId(graph, 0), op, bassControl);
        auto knob = control<Mixer::Knob>(&mixer, 0, bass);
        QVERIFY(knob);
        QCOMPARE(knob->accessibleName(), QString("Basses"));
        QCOMPARE(knob->property("brickStyle").toInt(), int(Mixer::Knob::Dots));
        QCOMPARE(knob->property("brickAccent").toString(), QString("#ff8800"));
        const auto titles = mixer.findChildren<QLabel *>("brick-panel-title");
        QVERIFY(std::any_of(titles.begin(), titles.end(), [](auto *l) { return l->text() == "EQ de platine"; }));
        // Other families keep the theme accent and the general shapes.
        const auto knobs = bricks<Mixer::Knob>(&mixer, "brick-knob");
        QVERIFY(std::any_of(knobs.begin(), knobs.end(), [&](auto *k) {
            return k->property("portableFamily").toString() != eq
                && k->property("brickStyle").toInt() == int(Mixer::Knob::Needle)
                && k->property("brickAccent").toString() != "#ff8800";
        }));
        const auto faders = bricks<Mixer::Fader>(&mixer, "brick-fader");
        QVERIFY(!faders.isEmpty());
        // Mix color on the source faders, not on the output ones; output mute renamed, source mute unchanged.
        QVERIFY(std::any_of(faders.begin(), faders.end(), [](auto *f) {
            return f->property("portableFamily") == "mix" && f->property("brickAccent") == "#22aa44";
        }));
        QVERIFY(std::none_of(faders.begin(), faders.end(), [](auto *f) {
            return f->property("portableFamily") == "output.mix" && f->property("brickAccent") == "#22aa44";
        }));
        const auto switches = mixer.findChildren<QAbstractButton *>();
        QCOMPARE(
            std::count_if(switches.begin(), switches.end(), [](auto *b) { return b->accessibleName() == "Coupure"; }),
            2);
        // Output equalizer: the label renamed in the maquette replaces the contract's.
        const auto named = mixer.findChildren<QWidget *>();
        QVERIFY(
            std::any_of(named.begin(), named.end(), [](auto *w) { return w->accessibleName() == "Grave de sortie"; }));
        QCOMPARE(std::count_if(switches.begin(), switches.end(),
                               [](auto *b) { return b->accessibleName() == "Pré-écoute"; }),
                 4);
        QVERIFY(std::all_of(faders.begin(), faders.end(),
                            [](auto *f) { return f->property("brickStyle").toInt() == int(Mixer::Fader::Led); }));
        mixer.resize(1600, 900);
        mixer.show();
        QVERIFY(QTest::qWaitForWindowExposed(&mixer));
        if (const auto path = qEnvironmentVariable("MIXER_GRAB"); !path.isEmpty())
            QVERIFY(mixer.grab().save(path));
    }

    void graphControlsBindValues()
    {
        const auto graph = portableGraph();
        const auto eq = familyOf("DJ EQ 4");
        Bench bench(graph,
                    QJsonObject{{"interface",
                                 QJsonObject{{"tabs", QJsonArray{"Égaliseurs"}},
                                             {"dsp", QJsonObject{{eq, QJsonObject{{"tab", 1}, {"knob", "drag"}}}}}}}});
        QStringList links;
        bench.options.help = [&](QString scope, QString stage, QString) {
            links << scope + "/" + stage;
        };
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        auto tab = mixer.findChild<QWidget *>("mixer-tab-1");
        QVERIFY(tab);
        QCOMPARE(mixer.tabWidget()->tabText(1), QString("Égaliseurs"));
        const auto knobs = bricks<Mixer::Knob>(tab, "brick-knob");
        QCOMPARE(knobs.size(), 4 * 4);
        QVERIFY(std::all_of(knobs.begin(), knobs.end(),
                            [](auto *k) { return k->property("brickStyle").toInt() == Mixer::Knob::Drag; }));
        tab->findChild<QToolButton *>("brick-sheet")->click();
        QCOMPARE(links, QStringList{"lane/scmixer.djeq"});
        const int op = opOf(graph, 0, eq);
        const auto bass = Mixer::valueKey(laneId(graph, 0), op, variantControl(graph, 0, op, "bassDb"));
        auto knob = control<Mixer::Knob>(&mixer, 0, bass);
        QVERIFY(knob);
        knob->setValueNotify(-10);
        QCOMPARE(bench.store.bind(bass)->load(), -10.f);
        // Actif / contourné: the state of the step, applied by the executor.
        const auto bypass = Mixer::valueKey(laneId(graph, 0), op, "@bypass");
        control<Mixer::Switch>(&mixer, 0, bypass)->click();
        QCOMPARE(bench.store.bind(bypass)->load(), 1.f);
        mixer.findChildren<QPushButton *>("reset-strip").first()->click();
        QCOMPARE(bench.store.bind(bass)->load(), 0.f);
        QCOMPARE(knob->value(), 0.);
        QCOMPARE(bench.store.bind(bypass)->load(), 0.f);
        // A value missing from the graph breaks the coverage instead of being written blindly.
        Bench broken(graph);
        broken.options.bind = [&](const QString &key) {
            return key.endsWith("@bypass") ? nullptr : broken.store.bind(key);
        };
        Mixer::Surface incomplete([] {}, broken.options);
        QVERIFY(!incomplete.coversControls());
    }

    void repeatedStepsAndConstants()
    {
        auto graph = portableGraph();
        const auto eq = familyOf("DJ EQ 4");
        auto lanes = graph["lanes"].toArray();
        auto lane = lanes.at(0).toObject();
        auto ops = lane["ops"].toArray();
        const int op = opOf(graph, 0, eq);
        auto second = ops.at(op).toObject();
        auto args = second["args"].toObject();
        const auto air = variantControl(graph, 0, op, "airDb");
        args[air] = -6;
        second["args"] = args;
        second["bypass"] = true;
        ops.insert(op + 1, second);
        lane["ops"] = ops;
        lanes[0] = lane;
        graph["lanes"] = lanes;
        const auto body = variantControl(graph, 0, op, "bodyDb");
        Bench bench(graph,
                    QJsonObject{{"columnOrder", QJsonArray{1, 0, 2, 3}},
                                {"columnLabels", QJsonObject{{"0", "Gauche"}}},
                                {"interface", QJsonObject{{"constants", QJsonArray{eq + "." + body}}}}});
        int edits = 0;
        Mixer::Surface mixer([&] { ++edits; }, bench.options);
        QVERIFY(mixer.coversControls());
        const auto id = laneId(graph, 0);
        // Each occurrence owns its values; the second keeps its saved state (contourné, air −6 dB).
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, op + 1, air))->load(), -6.f);
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, op + 1, "@bypass"))->load(), 1.f);
        QVERIFY(!control<Mixer::Knob>(&mixer, 0, Mixer::valueKey(id, op, body)));
        control<Mixer::Knob>(&mixer, 0, Mixer::valueKey(id, op + 1, air))->setValueNotify(-12);
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, op + 1, air))->load(), -12.f);
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, op, air))->load(), 0.f);
        const auto frames = mixer.findChildren<QFrame *>("brick-panel");
        QVERIFY(std::any_of(frames.begin(), frames.end(), [](auto *frame) {
            const auto title = frame->template findChild<QLabel *>("brick-panel-title");
            return title && title->text().endsWith("DJ EQ 4 · 2");
        }));
        const auto columns = mixer.findChildren<QGroupBox *>("mixer-strip");
        QCOMPARE(columns.first()->title(), QString("Platine 2"));
        QCOMPARE(columns.at(1)->title(), QString("Gauche"));
        mixer.pair(0, "9,10");
        QCOMPARE(columns.at(1)->title(), QString("Gauche · 9,10"));
        columns.at(1)->findChild<QPushButton *>("reset-strip")->click();
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, op + 1, air))->load(), -6.f);
        QCOMPARE(edits, 2);
    }

    void outputEqualizerFollowsScmixer()
    {
        auto graph = portableGraph();
        const int master = 4;
        const int op = opOf(graph, master, "output.eq");
        auto lanes = graph["lanes"].toArray();
        auto lane = lanes.at(master).toObject();
        auto ops = lane["ops"].toArray();
        auto eqOp = ops.at(op).toObject();
        auto args = eqOp["args"].toObject();
        args["eqLowFreq"] = 120;
        eqOp["args"] = args;
        ops[op] = eqOp;
        lane["ops"] = ops;
        lanes[master] = lane;
        graph["lanes"] = lanes;
        Bench bench(graph);
        QVERIFY(bench.options.eqContract["controls"].toObject().contains("lowFreq"));
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        const auto id = laneId(graph, master);
        auto value = [&](const QString &field) {
            return bench.store.bind(Mixer::valueKey(id, op, "eq" + field.left(1).toUpper() + field.mid(1)))->load();
        };
        QCOMPARE(value("lowFreq"), 120.f);
        auto *eq = mixer.equalizer(0);
        QVERIFY(eq);
        mixer.resize(1200, 900);
        mixer.show();
        auto *curve = static_cast<Mixer::EqCurve *>(eq->findChild<QWidget *>("eq-curve"));
        QVERIFY(curve);
        QTest::mouseDClick(curve, Qt::LeftButton, {}, QPoint(curve->width() / 2, curve->height() / 3));
        QTRY_VERIFY(eq->findChild<QWidget *>("eq-extra-band"));
        QCOMPARE(value("band1Enabled"), 1.f);
        QVERIFY(value("band1Gain") > 0);
        eq->findChild<QPushButton *>("eq-remove-band")->click();
        QTRY_VERIFY(!eq->findChild<QWidget *>("eq-extra-band"));
        QCOMPARE(value("band1Enabled"), 0.f);
        static_cast<Mixer::Switch *>(eq->findChild<QWidget *>("eq-lowSolo"))->click();
        QCOMPARE(value("lowSolo"), 1.f);
        // The curve follows ~mxEqChain: a soloed low band leaves the treble out.
        QVERIFY(std::abs(eq->state().total(10000)) < .01);
        auto resets = mixer.findChildren<QPushButton *>("reset-strip");
        auto masterReset = std::find_if(resets.begin(), resets.end(), [master](auto *button) {
            return button->parentWidget()->property("mixerStrip").toInt() == master;
        });
        (*masterReset)->click();
        QCOMPARE(value("lowSolo"), 0.f);
        QCOMPARE(value("lowFreq"), 120.f);
        // The crossovers keep their order, as required by the engine and the generator.
        static_cast<Mixer::ValueControl *>(eq->findChild<QWidget *>("eq-lowMidFreq"))->setValueNotify(9000);
        QCOMPARE(value("lowMidFreq"), 250.f);
        QVERIFY(!eq->findChild<QLabel *>("eq-warning")->isHidden());
        // The column preview opens the editor of its output.
        auto previews = mixer.findChildren<QWidget *>("eq-preview");
        QCOMPARE(previews.size(), 2);
        QTest::mouseClick(previews.at(1), Qt::LeftButton);
        QCOMPARE(mixer.tabWidget()->currentWidget()->objectName(), QString("mixer-eq-tab"));
        QVERIFY(mixer.findChild<QToolButton *>("eq-choose-cue")->isChecked());
        // Two frozen fields keep the editor; every field frozen removes it, the editors still belong to the surface.
        Bench partly(graph,
                     QJsonObject{{"interface",
                                  QJsonObject{{"constants", QJsonArray{"output.eq.eqBypass", "output.eq.eqLow"}}}}});
        Mixer::Surface kept([] {}, partly.options);
        QVERIFY(kept.coversControls());
        QVERIFY(kept.findChild<QWidget *>("mixer-eq-tab"));
        QJsonArray all;
        for (const auto &item :
             graph["lanes"].toArray().at(master).toObject()["ops"].toArray().at(op).toObject()["controls"].toArray())
            all.append("output.eq." + item.toObject()["control"].toString());
        Bench fixed(graph, QJsonObject{{"interface", QJsonObject{{"constants", all}}}});
        Mixer::Surface hidden([] {}, fixed.options);
        QVERIFY(hidden.coversControls());
        QVERIFY(!hidden.findChild<QWidget *>("mixer-eq-tab"));
        QVERIFY(hidden.equalizer(0) && hidden.equalizer(0)->parent() == &hidden);
    }

    void bandsConversionsAndLockedEq()
    {
        auto graph = portableGraph();
        const auto eq = familyOf("DJ EQ 4");
        auto lanes = graph["lanes"].toArray();
        auto lane = lanes.at(0).toObject();
        auto ops = lane["ops"].toArray();
        // Two branches of a splitter: the EQ runs on the first, the sum carries the level of each.
        const int eqOp = opOf(graph, 0, eq);
        auto eqStep = ops.at(eqOp).toObject();
        eqStep["bus"] = 1;
        ops[eqOp] = eqStep;
        ops.append(QJsonObject{{"kind", "laneSum"},
                               {"bus", 0},
                               {"left", 1},
                               {"right", 2},
                               {"args", QJsonObject{{"leftGain", 1}, {"rightGain", .5}}}});
        const int sum = int(ops.size()) - 1;
        // A filter whose cutoff (0..1) follows minHz and maxHz, as described by the engine.
        ops.append(QJsonObject{{"kind", "hpHPF"},
                               {"bus", 0},
                               {"family", "hp"},
                               {"familyName", "Passe-haut"},
                               {"args", QJsonObject{{"freq", .5}, {"minHz", 20}, {"maxHz", 20000}}},
                               {"controls",
                                QJsonArray{QJsonObject{{"control", "freq"},
                                                       {"label", "Fréquence"},
                                                       {"type", "number"},
                                                       {"min", 0},
                                                       {"max", 1},
                                                       {"unit", "Hz"},
                                                       {"display", "linexp"},
                                                       {"minControl", "minHz"},
                                                       {"maxControl", "maxHz"}},
                                           QJsonObject{{"control", "minHz"},
                                                       {"label", "Fréquence minimale"},
                                                       {"type", "number"},
                                                       {"min", 10},
                                                       {"max", 1000},
                                                       {"unit", "Hz"}}}}});
        const int hp = int(ops.size()) - 1;
        lane["ops"] = ops;
        lane["busCount"] = 2;
        lane["bands"] = QJsonArray{QJsonObject{{"id", "b1"},
                                               {"name", "Paire 1–2"},
                                               {"bus", 1},
                                               {"gain", QJsonObject{{"op", sum}, {"control", "leftGain"}}}},
                                   QJsonObject{{"id", "b2"},
                                               {"name", "Paire 3–4"},
                                               {"bus", 2},
                                               {"gain", QJsonObject{{"op", sum}, {"control", "rightGain"}}}}};
        lanes[0] = lane;
        graph["lanes"] = lanes;
        Bench bench(graph,
                    QJsonObject{{"interface",
                                 QJsonObject{{"constants", QJsonArray{"output.eq.eqLowSolo"}},
                                             {"labels", QJsonObject{{"band.level", "Branche"}}},
                                             {"dsp", QJsonObject{{"band", QJsonObject{{"color", "#aa2266"}}}}}}}});
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        const auto id = laneId(graph, 0);
        const auto bandColumns = mixer.findChildren<QGroupBox *>("mixer-band");
        // Branch level renamed by its catalogue key (band.level), not by its DSP control.
        const auto branchFaders = bricks<Mixer::Fader>(&mixer, "brick-fader");
        QVERIFY(std::any_of(branchFaders.begin(), branchFaders.end(), [](auto *f) {
            return f->accessibleName() == "Branche" && f->property("brickAccent") == "#aa2266";
        }));
        const auto captions = mixer.findChildren<QLabel *>("brick-fader-caption");
        QVERIFY(std::any_of(captions.begin(), captions.end(), [](auto *l) { return l->text() == "Branche"; }));
        QCOMPARE(bandColumns.size(), 2);
        QCOMPARE(bandColumns.at(1)->title(), QString("Paire 3–4"));
        QVERIFY(bandColumns.at(0)->findChildren<QFrame *>("brick-panel").size() == 1);
        auto level = control<Mixer::Fader>(bandColumns.at(1), 0, Mixer::valueKey(id, sum, "rightGain"));
        QVERIFY(level);
        QVERIFY(std::abs(level->value() + 6.0206) < .001);
        level->setValueNotify(0);
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, sum, "rightGain"))->load(), 1.f);
        auto cutoff = control<Mixer::Knob>(&mixer, 0, Mixer::valueKey(id, hp, "freq"));
        QVERIFY(cutoff);
        QVERIFY(std::abs(cutoff->value() - 632.456) < .01);
        cutoff->setValueNotify(2000);
        QVERIFY(std::abs(bench.store.bind(Mixer::valueKey(id, hp, "freq"))->load() - 2. / 3) < 1e-4);
        // Raising minHz moves the cutoff (same audio value): the knob follows the new bounds.
        auto minimum = control<Mixer::Knob>(&mixer, 0, Mixer::valueKey(id, hp, "minHz"));
        QVERIFY(minimum);
        minimum->setValueNotify(200);
        QVERIFY(std::abs(cutoff->value() - 200 * std::pow(100., 2. / 3)) < .1);
        QCOMPARE(cutoff->range().min, 200.);
        QVERIFY(std::abs(bench.store.bind(Mixer::valueKey(id, hp, "freq"))->load() - 2. / 3) < 1e-4);
        // A frozen output EQ field has no active control and no gesture changes it.
        auto *editor = mixer.equalizer(0);
        auto lowSolo = static_cast<Mixer::Switch *>(editor->findChild<QWidget *>("eq-lowSolo"));
        QVERIFY(lowSolo && !lowSolo->isEnabled());
        const int master = 4, eqIndex = opOf(graph, master, "output.eq");
        QCOMPARE(bench.store.bind(Mixer::valueKey(laneId(graph, master), eqIndex, "eqLowSolo"))->load(), 0.f);
    }

    void brickGestures()
    {
        Mixer::Scale scale;
        scale.min = -60;
        scale.max = 0;
        scale.origin = -6;
        scale.unit = "dB";
        Mixer::Fader fader("Volume", scale, -6, {}, Mixer::Fader::Classic);
        double last = 0;
        fader.changed = [&](double v) {
            last = v;
        };
        fader.resize(40, 220);
        fader.show();
        QTest::keyClick(&fader, Qt::Key_Up);
        QVERIFY(last > -6);
        QTest::mouseDClick(&fader, Qt::LeftButton);
        QCOMPARE(last, -6.);
        QTest::keyClicks(&fader, "-");
        auto entry = fader.findChild<QLineEdit *>("brick-entry");
        QVERIFY(entry);
        QTest::keyClicks(entry, "12");
        QTest::keyClick(entry, Qt::Key_Return);
        QCOMPARE(last, -12.);
        QTest::keyClick(&fader, Qt::Key_End);
        QCOMPARE(last, 0.);
        // A non-finite entry never reaches the audio thread.
        QCoreApplication::sendPostedEvents(nullptr, QEvent::DeferredDelete);
        QTest::keyClick(&fader, Qt::Key_F2);
        entry = fader.findChild<QLineEdit *>("brick-entry");
        QVERIFY(entry);
        entry->setText("nan");
        QTest::keyClick(entry, Qt::Key_Return);
        QCOMPARE(last, 0.);
        QCOMPARE(fader.value(), 0.);
        Mixer::Switch toggle("VCF", "Actif", "Contourné", false, {});
        QTest::keyClick(&toggle, Qt::Key_Space);
        QVERIFY(toggle.isChecked());
    }

    void resetUsesSavedStripValues()
    {
        auto graph = portableGraph();
        const int mix = opOf(graph, 0, "mix");
        auto lanes = graph["lanes"].toArray();
        auto lane = lanes.at(0).toObject();
        auto ops = lane["ops"].toArray();
        auto mixOp = ops.at(mix).toObject();
        auto args = mixOp["args"].toObject();
        args["volume"] = 0.5;
        mixOp["args"] = args;
        ops[mix] = mixOp;
        lane["ops"] = ops;
        // Source saved muted: the lane mute and the Mix mute share the Muet switch.
        lane["mute"] = true;
        lanes[0] = lane;
        graph["lanes"] = lanes;
        Bench bench(graph);
        int edits = 0;
        Mixer::Surface mixer([&] { ++edits; }, bench.options);
        QVERIFY(mixer.coversControls());
        const auto id = laneId(graph, 0);
        const auto volume = Mixer::valueKey(id, mix, "volume");
        const auto cue = Mixer::sendKey(id, 1, "mute");
        const auto first = mixer.findChildren<QGroupBox *>("mixer-strip").first();
        auto *level = control<Mixer::Fader>(first, 0, volume);
        QVERIFY(level);
        // The fader shows the linear volume of the Mix in dB.
        QVERIFY(std::abs(level->value() + 6.0206) < .001);
        level->setValueNotify(-60);
        QCOMPARE(bench.store.bind(volume)->load(), 0.f);
        QCOMPARE(bench.store.bind(cue)->load(), 1.f);
        control<Mixer::Switch>(first, 0, cue)->click();
        QCOMPARE(bench.store.bind(cue)->load(), 0.f);
        const int before = edits;
        first->findChild<QPushButton *>("reset-strip")->click();
        QCOMPARE(edits, before + 1);
        QCOMPARE(bench.store.bind(volume)->load(), .5f);
        QCOMPARE(bench.store.bind(cue)->load(), 1.f);
        // Double click on the fader: back to the saved level, not to 0 dB.
        level->setValueNotify(-30);
        QTest::mouseDClick(level, Qt::LeftButton);
        QVERIFY(std::abs(bench.store.bind(volume)->load() - .5f) < 1e-6);
        const auto mute = Mixer::valueKey(id, mix, "mute");
        auto *muted = control<Mixer::Switch>(first, 0, mute);
        QVERIFY(muted && muted->isChecked());
        muted->click();
        QCOMPARE(bench.store.bind(mute)->load(), 0.f);
        QCOMPARE(bench.store.bind(id + ":@mute")->load(), 0.f);
        muted->click();
        QCOMPARE(bench.store.bind(id + ":@mute")->load(), 1.f);
    }

    void serverLayoutIsRequiredForEveryExport()
    {
        QQmlEngine engine;
        const auto uri = QUrl::fromLocalFile(QString(DESKTOP_SOURCES) + "/qml/theme/Theme.qml");
        const auto themeId = qmlRegisterSingletonType(uri, "Test.MixerModel.Theme", 1, 0, "Theme");
        auto theme = engine.singletonInstance<QObject *>(themeId);
        QVERIFY(theme);
        const auto revision = QString(64, 'a'), savedRevision = QString(64, 'b');
        const auto layout = QJsonObject{};
        auto data = portableModel();
        data["maquette"] = QJsonObject{{"layout", layout}, {"icon", ""}, {"layoutRevision", ""}};
        const auto payload = QJsonDocument(data).toJson();
        QStringList errors;
        QVariantMap request;
        MixerPreview::ModelAction action = MixerPreview::ModelAction::Executable;
        ApiClient::Callback reply;
        MixerPreview mixer(
            "Mixxx", payload, theme, [](auto, auto, auto) { return false; }, revision,
            [&](const QString &error) { errors << error; },
            [&](auto operation, QObject *, const auto &body, auto done) {
                action = operation;
                request = body;
                reply = std::move(done);
            });
        auto launch = mixer.findChild<QAction *>("launch-portable-build");
        auto save = mixer.findChild<QPushButton *>("associate-mixer-layout");
        QVERIFY(launch && save);
        QVERIFY(!launch->isEnabled());
        QCOMPARE(mixer.findChildren<QGroupBox *>("mixer-strip").count(), 6);
        save->click();
        QVERIFY(action == MixerPreview::ModelAction::Save);
        QCOMPARE(request["layout"].toMap(), layout.toVariantMap());
        QVERIFY(!launch->isEnabled());
        std::exchange(reply, {})({{}, "VALIDATION", "Onglet inexistant pour vcf."});
        QCOMPARE(errors.size(), 1);
        QVERIFY(!launch->isEnabled());
        QVERIFY(save->isEnabled());
        save->click();
        std::exchange(reply, {})({QVariantMap{{"revision", revision}, {"layoutRevision", savedRevision}}, {}, {}});
        QVERIFY(!launch->isEnabled());
        auto confirmed = QJsonObject{{"revision", revision}, {"layoutRevision", savedRevision}, {"layout", layout}};
        mixer.applyModelChange(QJsonObject{{"revision", revision}, {"maquette", confirmed}});
        QVERIFY(launch->isEnabled());
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        auto connectEngine = [&] {
            emit channel.connected();
            emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        };
        connectEngine();
        const auto opened = transport.requests.size();
        mixer.observeModel(api, "preset-1");
        QCOMPARE(transport.requests.size(), opened);
        emit channel.disconnected();
        QVERIFY(!launch->isEnabled());
        connectEngine();
        const auto snapshot = transport.requests.size() - 1;
        QCOMPARE(transport.requests.at(snapshot).url.path(), QString("/api/models/preset-1"));
        QCOMPARE(transport.requests.size(), opened + 3);
        QVERIFY(!launch->isEnabled());
        const QJsonObject modelState{{"id", "preset-1"}, {"maquette", confirmed}};
        auto fresh = modelState;
        fresh["executable"] = QJsonObject{{"version", "1.0.0-build.9"}, {"executable", "Mixxx.exe"}, {"current", true}};
        emit channel.textReceived(
            QString::fromUtf8(QJsonDocument(QJsonObject{{"type", "models.changed"}, {"data", fresh}}).toJson()));
        transport.reply(snapshot, 200, QJsonDocument(modelState).toJson());
        const auto labels = mixer.findChildren<QLabel *>(QString(), Qt::FindDirectChildrenOnly);
        QVERIFY(std::any_of(labels.begin(), labels.end(), [](auto *l) { return l->text().contains("1.0.0-build.9"); }));
        QVERIFY(launch->isEnabled());
        emit channel.disconnected();
        connectEngine();
        transport.reply(transport.requests.size() - 1, 200, QJsonDocument(modelState).toJson());
        QVERIFY(launch->isEnabled());
        QVERIFY(
            std::none_of(labels.begin(), labels.end(), [](auto *l) { return l->text().contains("1.0.0-build.9"); }));
        launch->trigger();
        QVERIFY(action == MixerPreview::ModelAction::Build);
        QCOMPARE(request["layoutRevision"].toString(), savedRevision);
        QCOMPARE(request["verifyAudio"].toBool(), false);
        std::exchange(reply, {})({{}, "GITHUB_TOKEN_MISSING", "Jeton GitHub absent."});
        QVERIFY(errors.last().contains("GITHUB_TOKEN_MISSING"));
        // A reply without request id is not taken as a launched build.
        const auto reported = errors.size();
        launch->trigger();
        std::exchange(reply, {})({QVariantMap{}, {}, {}});
        QCOMPARE(errors.size(), reported + 1);
        launch->trigger();
        std::exchange(reply, {})({QVariantMap{{"request", "scmixer-0123abcd"}, {"characters", 7109}}, {}, {}});
        QVERIFY(mixer.findChild<QLabel *>("mixer-preview-status")->text().contains("scmixer-0123abcd"));
        QTimer::singleShot(0, [&] {
            auto editor = qobject_cast<QDialog *>(QApplication::activeModalWidget());
            QVERIFY(editor);
            auto close = qScopeGuard([editor] { editor->reject(); });
            auto fader = editor->findChild<QComboBox *>("brick-fader-variant");
            fader->setCurrentIndex(fader->findData("bars"));
            auto live = editor->findChild<QScrollArea *>("live-mixer-layout");
            QTRY_VERIFY(live->findChild<QWidget *>("brick-fader")
                        && static_cast<Mixer::Fader *>(live->findChild<QWidget *>("brick-fader"))->printsValue());
            // Two tabs with the same name are refused at the place of the action.
            for (int i = 0; i < 2; ++i)
                editor->findChild<QPushButton *>("brick-add-tab")->click();
            auto tabs = editor->findChild<QListWidget *>("brick-tabs");
            tabs->item(1)->setText(tabs->item(0)->text());
            editor->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
            auto error = editor->findChild<QLabel *>("layout-error");
            QVERIFY(error->isVisible() && error->text().contains("onglet"));
            delete tabs->takeItem(1);
            close.dismiss();
            editor->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
        });
        mixer.findChild<QPushButton *>("customize-mixer-layout")->click();
        QVERIFY(!launch->isEnabled());
        save->click();
        const auto revised = request["layout"].toMap()["interface"].toMap();
        QCOMPARE(revised["fader"].toString(), QString("bars"));
        QCOMPARE(revised["tabs"].toList().size(), 1);
        std::exchange(reply, {})({{}, "CONNECTION_LOST", "Le moteur est déconnecté."});
        const QJsonObject remote{{"layout", QJsonObject{{"interface", QJsonObject{{"knob", "drag"}}}}},
                                 {"layoutRevision", QString(64, 'c')},
                                 {"revision", revision}};
        mixer.applyModelChange(QJsonObject{{"revision", revision}, {"maquette", remote}});
        QVERIFY(!save->isEnabled());
        QVERIFY(!launch->isEnabled());
        const auto messages = mixer.findChildren<QLabel *>();
        QVERIFY(std::any_of(messages.begin(), messages.end(),
                            [](auto *label) { return label->text().contains("Rouvrez la maquette"); }));
    }
};
QTEST_MAIN(TestMixerPreview)
#include "tst_mixerpreview.moc"
