#include "MixerPreview.h"
#include "../../experiments/qt-faust/portable/ScEngine.h"
#include "FakeApiTransport.h"
#include <QtTest>
#include <QQmlEngine>

namespace {
// Model served by GET /api/models/{id} for the Mix starting template (node engine/tools/export-fixtures.mjs).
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
// The first strip split into two bands that carry the same equalizer, as a splitter of SCMixer does.
void splitFirstStrip(QJsonObject &model)
{
    const auto eq = familyOf("DJ EQ 4");
    auto graph = model["portable"].toObject();
    auto lanes = graph["lanes"].toArray();
    auto lane = lanes.at(0).toObject();
    auto ops = lane["ops"].toArray();
    const int first = opOf(graph, 0, eq);
    auto step = ops.at(first).toObject();
    step["bus"] = 1;
    ops[first] = step;
    step["bus"] = 2;
    step["id"] = step["id"].toString() + "-band2";
    ops.append(step);
    ops.append(QJsonObject{{"kind", "laneSum"},
                           {"id", "split-first-strip-sum"},
                           {"bus", 0},
                           {"left", 1},
                           {"right", 2},
                           {"args", QJsonObject{{"leftGain", 1}, {"rightGain", 1}}}});
    const int sum = int(ops.size()) - 1;
    QJsonArray bands;
    for (int b = 0; b < 2; ++b)
        bands.append(QJsonObject{{"id", QString("b%1").arg(b)},
                                 {"name", QString("Bande %1").arg(b + 1)},
                                 {"bus", b + 1},
                                 {"gain", QJsonObject{{"op", sum}, {"control", b ? "rightGain" : "leftGain"}}}});
    lane["ops"] = ops;
    lane["bands"] = bands;
    lanes[0] = lane;
    graph["lanes"] = lanes;
    model["portable"] = graph;
    auto catalog = model["bricks"].toArray();
    catalog.append(QJsonObject{
        {"id", "band"},
        {"name", "Branches"},
        {"movable", false},
        {"params",
         QJsonArray{QJsonObject{{"key", "band.level"}, {"name", "Niveau de la branche"}, {"brick", "fader"}}}}});
    model["bricks"] = catalog;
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
MaquetteEditor *editorOf(MixerPreview &preview)
{
    return static_cast<MaquetteEditor *>(preview.findChild<QWidget *>("maquette-editor"));
}
// Row of a part in the structure (default) or in the settings table.
QTreeWidgetItem *rowOf(QWidget *editor, const MaquettePick &part, const char *tree = "maquette-structure")
{
    for (QTreeWidgetItemIterator it(editor->findChild<QTreeWidget *>(tree)); *it; ++it)
        if ((*it)->data(0, Qt::UserRole).toInt() == part.kind && (*it)->data(0, Qt::UserRole + 1).toString() == part.id)
            return *it;
    return nullptr;
}
QToolButton *shapeButton(QWidget &window, const QString &shape)
{
    return window.findChild<QToolButton *>("maquette-shape-" + shape);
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
// Stands for the browser: keeps the addresses it is given.
struct Browser : QObject
{
    Q_OBJECT
public:
    QStringList urls;
    Q_INVOKABLE void open(const QUrl &url) { urls << url.toString(); }
};
// Answer of GET /api/github.
QVariantMap destination(const QString &repository, const QString &ref)
{
    return {{"revision", 0},
            {"tokenSet", true},
            {"repository", repository},
            {"ref", ref},
            {"runs", "https://github.com/" + repository + "/actions/workflows/portable.yml"},
            {"releases", "https://github.com/" + repository + "/releases"},
            {"official", repository == "timox/SCMixer-Builder"},
            {"environment", QStringList{}},
            {"file", "github.json"}};
}
void openExports(MixerPreview &preview)
{
    for (auto *menu : preview.findChildren<QMenu *>())
        if (menu->actions().contains(preview.findChild<QAction *>("launch-portable-build")))
            emit menu->aboutToShow();
}
// Editor window over the Mix starting template, with the requests it sends to the engine.
struct Window
{
    QQmlEngine engine;
    std::unique_ptr<MixerPreview> preview;
    MaquetteEditor *editor = nullptr;
    MixerPreview::ModelAction action = MixerPreview::ModelAction::Executable;
    QVariantMap body;
    ApiClient::Callback reply;
    QStringList sheets;
    explicit Window(const std::function<void(QJsonObject &)> &change = {})
    {
        auto model = portableModel();
        if (change)
            change(model);
        static const int id = qmlRegisterSingletonType(QUrl::fromLocalFile(DESKTOP_SOURCES "/qml/theme/Theme.qml"),
                                                       "Test.Editor.Theme", 1, 0, "Theme");
        auto *theme = engine.singletonInstance<QObject *>(id);
        preview = std::make_unique<MixerPreview>(
            "Mix", QJsonDocument(model).toJson(), theme,
            [this](const QString &scope, const QString &stage, const QString &) {
                sheets << scope + "/" + stage;
                return true;
            },
            QString(64, 'a'), [](const QString &) {},
            [this](auto operation, QObject *, const QVariantMap &sent, ApiClient::Callback done) {
                action = operation;
                body = sent;
                reply = std::move(done);
            });
        editor = editorOf(*preview);
        preview->resize(1600, 900);
        preview->show();
        QApplication::processEvents();
    }
    void answer(const ApiClient::Result &result) { std::exchange(reply, {})(result); }
    // Widgets of the unfolded deck.
    QFrame *panel(const QString &family) const
    {
        for (auto *frame : editor->surface()->findChildren<QFrame *>("brick-panel"))
            if (frame->property("portableDsp") == family && frame->isVisibleTo(editor))
                return frame;
        return nullptr;
    }
    Mixer::Knob *control(const QString &family) const
    {
        for (auto *knob : bricks<Mixer::Knob>(panel(family), "brick-knob"))
            return knob;
        return nullptr;
    }
    QAbstractButton *switchOf(const QString &key) const
    {
        for (auto *button : editor->surface()->findChildren<QAbstractButton *>())
            if (button->property("brickKey") == key && button->isVisibleTo(editor))
                return button;
        return nullptr;
    }
    Mixer::Knob *controlOf(const QString &key) const
    {
        for (auto *knob : bricks<Mixer::Knob>(editor->surface(), "brick-knob"))
            if (knob->property("brickKey") == key && knob->isVisibleTo(editor))
                return knob;
        return nullptr;
    }
    QPoint centre(const QWidget *widget) const
    {
        return editor->marks()->mapFromGlobal(widget->mapToGlobal(widget->rect().center()));
    }
    // A press on the surface, then a drag that would turn a knob outside the edit mode.
    void click(const QWidget *widget, int drag = 0) const
    {
        const auto at = centre(widget);
        QTest::mousePress(editor->marks(), Qt::LeftButton, {}, at);
        QTest::mouseRelease(editor->marks(), Qt::LeftButton, {}, at - QPoint(0, drag));
    }
};
} // namespace

class TestMixerPreview : public QObject
{
    Q_OBJECT
private slots:
    void linkPlayerLibraryKeepsItsLane()
    {
        Window window([](QJsonObject &model) {
            auto graph = model["portable"].toObject();
            auto lanes = graph["lanes"].toArray();
            auto lane = lanes.at(0).toObject();
            lane["file"] = QJsonObject{{"link", true}, {"loop", true}};
            lanes[0] = lane;
            graph["lanes"] = lanes;
            model["portable"] = graph;
        });
        auto *editor = window.editor;
        editor->choose({MaquettePick::Strip, "0"});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-link-player-add"));
        auto *add = window.preview->findChild<QPushButton *>("maquette-link-player-add");
        QVERIFY(add->isEnabled());
        add->click();
        const auto element = editor->document.captions("page:0")["#1"].toObject();
        QCOMPARE(element["kind"].toString(), QString("link-player"));
        QCOMPARE(element["lane"].toString(), QString("s0"));
        QTRY_VERIFY(window.preview->findChild<QComboBox *>("maquette-element-lane"));
        auto *lanes = window.preview->findChild<QComboBox *>("maquette-element-lane");
        QCOMPARE(lanes->count(), 1);
        emit lanes->activated(lanes->currentIndex());
        QCOMPARE(editor->document.captions("page:0")["#1"].toObject(), element);
        QTRY_VERIFY(!window.preview->findChild<QPushButton *>("maquette-link-player-add")->isEnabled());
        int players = 0;
        for (auto *widget : editor->surface()->findChildren<QWidget *>())
            if (dynamic_cast<LinkPlayer *>(widget))
                ++players;
        QCOMPARE(players, 1);
        QVERIFY(editor->surface()->coversControls());
    }

    void vst3UsesCommonMaquette()
    {
        QFile file(DESKTOP_FIXTURES "/vst3-model.json");
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto model = QJsonDocument::fromJson(file.readAll()).object();
        QQmlEngine engine;
        const auto uri = QUrl::fromLocalFile(DESKTOP_SOURCES "/qml/theme/Theme.qml");
        const int id = qmlRegisterSingletonType(uri, "Test.VstModel.Theme", 1, 0, "Theme");
        auto *theme = engine.singletonInstance<QObject *>(id);
        QVERIFY(theme);
        const auto profile = QJsonDocument(model).toJson();
        const auto revision = model["revision"].toString();
        const auto openSheet = [](auto, auto, auto) {
            return true;
        };
        MixerPreview preview("Warm Channel", profile, theme, openSheet, revision, {},
                             [](auto action, auto, auto, ApiClient::Callback done) {
                                 if (action == MixerPreview::ModelAction::Github)
                                     done({destination("prive/Copie", "main"), {}, {}});
                             });
        preview.show();
        auto *editor = editorOf(preview);
        QVERIFY(editor);
        QCOMPARE(preview.findChild<QLabel *>("maquette-delivery-target")->text(), QString("VST3"));
        QVERIFY(editor->surface()->coversControls());
        QVERIFY(preview.findChild<QAction *>("launch-portable-build")->isVisible());
        QVERIFY(!preview.findChild<QAction *>("verify-portable-audio")->isVisible());
        QCOMPARE(preview.findChild<QLineEdit *>("vst3-public-name")->text(), QString("Warm Channel"));
        openExports(preview);
        auto published = preview.findChild<QAction *>("open-portable-releases");
        QVERIFY(published->isVisible() && published->isEnabled());
        Browser browser;
        QDesktopServices::setUrlHandler("https", &browser, "open");
        preview.findChild<QAction *>("open-portable-runs")->trigger();
        published->trigger();
        QDesktopServices::unsetUrlHandler("https");
        QCOMPARE(browser.urls,
                 (QStringList{"https://github.com/prive/Copie/actions/workflows/vst3.yml",
                              "https://github.com/prive/Copie/releases"}));
        QCOMPARE(editor->surface()->configurationTab(), -1);
        const auto graph = model["portable"].toObject();
        const auto family = model["bricks"].toArray().at(0).toObject()["id"].toString();
        const auto op = opOf(graph, 0, family);
        QVERIFY(op >= 0);
        const auto bass = variantControl(graph, 0, op, "bassDb");
        QVERIFY(!bass.isEmpty());
        QVERIFY(control<Mixer::Knob>(&preview, 0, Mixer::valueKey(laneId(graph, 0), op, bass)));
    }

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
            } else if (action == MixerPreview::ModelAction::Github)
                reply({destination("timox/Essai", "essais"), {}, {}});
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
        QCOMPARE(boxes[0]->title(), QString("Platine 1 · 1–2"));
        QCOMPARE(boxes[4]->title(), QString("Master · 1–2"));
        QCOMPARE(boxes[5]->title(), QString("Cue · 3–4"));
        QCOMPARE(preview.findChildren<QWidget *>("brick-meter").size(), 6);
        auto *editor = editorOf(preview);
        // The structure lists the families of the engine catalog with their settings.
        for (const auto &family : catalog)
            QVERIFY(rowOf(editor, {MaquettePick::Family, family.toObject()["id"].toString()}));
        shapeButton(preview, "arc")->click();
        auto *bodyRow = rowOf(editor, {MaquettePick::Setting, eq + "." + body});
        QVERIFY(bodyRow);
        bodyRow->setCheckState(0, Qt::Unchecked);
        editor->choose({MaquettePick::Strip, "1"});
        QTRY_VERIFY(preview.findChild<QPushButton *>("maquette-strip-left"));
        preview.findChild<QPushButton *>("maquette-strip-left")->click();
        QCOMPARE(editor->document.stripOrder(), (QList<int>{1, 0, 2, 3}));
        QTRY_VERIFY([&] {
            const auto knobs = bricks<Mixer::Knob>(editor->surface(), "brick-knob");
            const bool arc = std::any_of(knobs.begin(), knobs.end(), [](const auto *k) {
                return k->property("brickStyle").toInt() == Mixer::Knob::Arc;
            });
            return arc && std::none_of(knobs.begin(), knobs.end(), [&](const auto *k) {
                       return k->property("brickKey") == eq + "." + body;
                   });
        }());
        QVERIFY(preview.findChild<QTextBrowser *>("mixer-notice")->toPlainText().contains("FaustCollision"));
        QVERIFY(preview.findChild<QTextBrowser *>("mixer-notice")->toPlainText().contains(eq + "." + body));
        const auto info = preview.findChild<QTextBrowser *>("mixer-notice")->toPlainText();
        QVERIFY(info.contains("Nom privé") && info.contains("timox.github.io") && info.contains("0.2.34"));
        auto *mixer = editor->surface();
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
        QVERIFY(!associate->isEnabled());
        // A processing dropped on the new tab leaves Mixeur on the four decks.
        editor->choose({MaquettePick::Family, vcf});
        QTRY_VERIFY(preview.findChild<QPushButton *>("maquette-to-tab-1"));
        preview.findChild<QPushButton *>("maquette-to-tab-1")->click();
        QTRY_VERIFY(preview.findChild<QWidget *>("mixer-tab-1")
                    && preview.findChild<QWidget *>("mixer-tab-1")->findChildren<QFrame *>("brick-panel").size() == 4);
        editor->choose({MaquettePick::All, {}});
        QTRY_VERIFY(preview.findChild<QLineEdit *>("maquette-tab-1"));
        auto tabName = preview.findChild<QLineEdit *>("maquette-tab-1");
        tabName->clear();
        QTest::keyClicks(tabName, "Filtre");
        QCOMPARE(editor->document.tabs(), QStringList{"Filtre"});
        // One source strip is unfolded, the maquette still applies to all of them.
        int open = 0;
        for (auto *box : editor->surface()->findChildren<QGroupBox *>("mixer-strip"))
            open += !box->isHidden() && box->property("mixerStrip").toInt() < 4;
        QCOMPARE(open, 2); // Mixeur and Filtre, both on the first deck.
        preview.findChild<QCheckBox *>("maquette-sheets")->setChecked(false);
        editor->choose({MaquettePick::Family, vcf});
        QTRY_COMPARE(preview.findChild<QLabel *>("maquette-title")->text(), QString("SC-DSP - DJ VCF"));
        auto field = preview.findChild<QLineEdit *>("maquette-name");
        field->setFocus();
        QTest::keyClicks(field, "Filtre DJ");
        // Typing a name is one step back.
        editor->undo();
        QCOMPARE(editor->document.titleOf(vcf), QString("SC-DSP - DJ VCF"));
        editor->redo();
        QCOMPARE(editor->document.titleOf(vcf), QString("Filtre DJ"));
        QVERIFY(associate->isEnabled());
        associate->click();
        const auto chosen = QJsonObject::fromVariantMap(maquette["layout"].toMap())["interface"].toObject();
        QCOMPARE(chosen["sheets"].toBool(true), false);
        QCOMPARE(chosen["dsp"].toObject()[vcf].toObject()["label"].toString(), QString("Filtre DJ"));
        auto launch = preview.findChild<QAction *>("launch-portable-build");
        QVERIFY(launch && launch->isEnabled());
        preview.findChild<QAction *>("verify-portable-audio")->setChecked(true);
        // The menu names the repository and the branch before anything leaves, and the build carries them.
        openExports(preview);
        QCOMPARE(preview.findChild<QAction *>("github-target")->text(), QString("Vers timox/Essai · branche essais"));
        QVERIFY(preview.findChild<QAction *>("open-portable-runs")->isEnabled());
        launch->trigger();
        QCOMPARE(built["target"].toMap(), (QVariantMap{{"repository", "timox/Essai"}, {"ref", "essais"}}));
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

    void hostEqualizersBindEachInstance()
    {
        auto graph = portableGraph();
        const int master = 4;
        auto lane = graph["lanes"].toArray().at(master).toObject();
        auto first = lane["ops"].toArray().at(opOf(graph, master, "output.eq")).toObject();
        auto second = first;
        first["id"] = "eq-first";
        second["id"] = "eq-second";
        lane["id"] = "host-main";
        lane["kind"] = "source";
        lane.remove("outputId");
        lane.remove("inputs");
        lane["destinations"] = QJsonArray{};
        lane["ops"] = QJsonArray{first, second};
        graph["lanes"] = QJsonArray{lane};
        graph["host"] = QJsonObject{};
        Bench bench(graph);
        int edits = 0;
        Mixer::Surface mixer([&] { ++edits; }, bench.options);
        QVERIFY(mixer.coversControls());
        const auto previews = mixer.findChildren<QWidget *>("eq-preview");
        QCOMPARE(previews.size(), 2);
        QCOMPARE(previews[0]->property("mixerKey").toString(), QString("output.eq:eq-first"));
        QCOMPARE(previews[1]->property("mixerKey").toString(), QString("output.eq:eq-second"));
        const auto before = bench.store.bind(Mixer::valueKey("host-main", 0, "eqLowFreq"))->load();
        mixer.equalizer(1)->apply({{"lowFreq", 340}});
        QCOMPARE(bench.store.bind(Mixer::valueKey("host-main", 0, "eqLowFreq"))->load(), before);
        QCOMPARE(bench.store.bind(Mixer::valueKey("host-main", 1, "eqLowFreq"))->load(), 340.f);
        const int beforeObservation = edits;
        QString error;
        const auto freq = Mixer::valueKey("host-main", 1, "eqLowFreq");
        const auto range = Mixer::valueKey("host-main", 1, "eqRangeDb");
        QVERIFY2(mixer.observeHostValues({{freq, 420.f}, {range, 0.f}}, error), qPrintable(error));
        QCOMPARE(mixer.equalizer(1)->state().number("lowFreq"), 420.);
        QCOMPARE(mixer.equalizer(1)->state().number("rangeDb"), 0.);
        QCOMPARE(bench.store.bind(freq)->load(), 420.f);
        QCOMPARE(bench.store.bind(range)->load(), 0.f);
        QCOMPARE(bench.store.bind(Mixer::valueKey("host-main", 0, "eqLowFreq"))->load(), before);
        QCOMPARE(edits, beforeObservation);
    }

    void insertedOutputEqualizerHasIndependentStepBypass()
    {
        auto graph = portableGraph();
        const int master = 4;
        auto lane = graph["lanes"].toArray().at(master).toObject();
        auto first = lane["ops"].toArray().at(opOf(graph, master, "output.eq")).toObject();
        first["id"] = "eq-first";
        first["inserted"] = true;
        first["bypass"] = true;
        auto second = first;
        second["id"] = "eq-second";
        lane["id"] = "transit";
        lane["kind"] = "bus";
        lane.remove("outputId");
        lane.remove("inputs");
        lane["destinations"] = QJsonArray{};
        lane["ops"] = QJsonArray{first, second};
        graph["lanes"] = QJsonArray{lane};
        Bench bench(graph);
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        const auto bypass = Mixer::valueKey("transit", 0, "@bypass");
        const auto other = Mixer::valueKey("transit", 1, "@bypass");
        const auto eqBypass = Mixer::valueKey("transit", 0, "eqBypass");
        const float initialEq = bench.store.bind(eqBypass)->load();
        auto *toggle = control<Mixer::Switch>(&mixer, 0, bypass);
        QVERIFY(toggle);
        QCOMPARE(bench.store.bind(bypass)->load(), 1.f);
        toggle->click();
        QCOMPARE(bench.store.bind(bypass)->load(), 0.f);
        QCOMPARE(bench.store.bind(other)->load(), 1.f);
        QCOMPARE(bench.store.bind(eqBypass)->load(), initialEq);
        mixer.equalizer(0)->apply({{"bypass", initialEq == 0}});
        QCOMPARE(bench.store.bind(bypass)->load(), 0.f);
        QCOMPARE(bench.store.bind(other)->load(), 1.f);
        QCOMPARE(bench.store.bind(eqBypass)->load(), initialEq == 0 ? 1.f : 0.f);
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
        curve->addPoint(1000, 0, 3);
        QCOMPARE(value("band1Enabled"), 1.f);
        QCOMPARE(value("band1HighPass"), 1.f);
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

    void equalizerWidthGesture()
    {
        const auto graph = portableGraph();
        const int master = 4;
        const int op = opOf(graph, master, "output.eq");
        Bench bench(graph);
        Mixer::Surface mixer([] {}, bench.options);
        mixer.resize(1200, 900);
        mixer.show();
        mixer.tabWidget()->setCurrentWidget(mixer.findChild<QWidget *>("mixer-eq-tab"));
        mixer.showEqualizer(0);
        auto *editor = mixer.equalizer(0);
        auto *other = mixer.equalizer(1);
        auto *curve = editor->findChild<QWidget *>("eq-curve");
        QVERIFY(curve && other);
        auto *eq = static_cast<Mixer::EqCurve *>(curve);
        eq->addPoint(1800, 0);
        QCoreApplication::processEvents();
        const auto value = [&](const QString &field) {
            const auto name = "eq" + field.left(1).toUpper() + field.mid(1);
            return bench.store.bind(Mixer::valueKey(laneId(graph, master), op, name))->load();
        };
        const auto handle = [&] {
            const auto &state = editor->state();
            const auto area = QRectF(curve->rect()).adjusted(40, 8, -8, -20);
            const double span = std::max(12., std::ceil((state.range() + 3) / 6) * 6);
            const double bottom = state.shape("band1") == 0 ? -span : std::min(-48., -span);
            const double x = area.left() + area.width() * std::log(1800. / 20) / std::log(1000.);
            const double y = area.top() + area.height() * span / (span - bottom);
            return QPointF(x, y).toPoint();
        };
        bool menuSeen = false;
        const auto closeMenu = [&] {
            if (auto *menu = curve->findChild<QMenu *>("eq-point-menu")) {
                menuSeen = menu->isVisible();
                menu->close();
            }
        };
        const auto drag = [&](int dy) {
            const auto start = handle();
            const auto end = start + QPoint(0, dy);
            // Close a wrongly opened menu too, so a regression fails instead of blocking the test.
            QTimer::singleShot(0, curve, closeMenu);
            QTest::mousePress(curve, Qt::RightButton, {}, start);
            QCoreApplication::processEvents();
            QMouseEvent move(QEvent::MouseMove, end, curve->mapToGlobal(end), Qt::NoButton, Qt::RightButton, {});
            QCoreApplication::sendEvent(curve, &move);
            QTimer::singleShot(0, curve, closeMenu);
            QTest::mouseRelease(curve, Qt::RightButton, {}, end);
            QCoreApplication::processEvents();
        };
        const auto frequency = value("band1Freq");
        const auto gain = value("band1Gain");
        const auto bandwidth = value("band1Bandwidth");
        const auto otherBandwidth = other->state().number("band1Bandwidth");
        drag(-48);
        QVERIFY(value("band1Bandwidth") < bandwidth);
        drag(48);
        QVERIFY(std::abs(value("band1Bandwidth") - bandwidth) < 1e-5);
        eq->setShape("band1", 3);
        QCoreApplication::processEvents();
        const auto q = value("band1Q");
        drag(-48);
        QVERIFY(value("band1Q") > q);
        drag(48);
        QVERIFY(std::abs(value("band1Q") - q) < 1e-5);
        QVERIFY(!menuSeen);
        QCOMPARE(value("band1Freq"), frequency);
        QCOMPARE(value("band1Gain"), gain);
        QCOMPARE(other->state().number("band1Bandwidth"), otherBandwidth);
        // A right click remains a menu, without changing the width.
        const auto start = handle();
        QTimer::singleShot(0, curve, closeMenu);
        QTest::mousePress(curve, Qt::RightButton, {}, start);
        QCoreApplication::processEvents();
        QVERIFY(!menuSeen);
        QTimer::singleShot(0, curve, closeMenu);
        QTest::mouseRelease(curve, Qt::RightButton, {}, start);
        QVERIFY(menuSeen);
        QVERIFY(std::abs(value("band1Q") - q) < 1e-5);
        // Left drag still changes frequency, not width.
        const auto end = start + QPoint(20, 0);
        QTest::mousePress(curve, Qt::LeftButton, {}, start);
        QMouseEvent move(QEvent::MouseMove, end, curve->mapToGlobal(end), Qt::NoButton, Qt::LeftButton, {});
        QCoreApplication::sendEvent(curve, &move);
        QTest::mouseRelease(curve, Qt::LeftButton, {}, end);
        QVERIFY(value("band1Freq") > frequency);
        QVERIFY(std::abs(value("band1Q") - q) < 1e-5);
    }

    void sourceEqUsesFullEditorAndStableBindings()
    {
        QFile fixture(DESKTOP_FIXTURES "/source-eq-graph.json");
        QVERIFY(fixture.open(QIODevice::ReadOnly));
        const auto graph = QJsonDocument::fromJson(fixture.readAll()).object();
        const QJsonObject pad{{"kind", "pad"}, {"x", "eq.band1Freq"}, {"y", "eq.low"}};
        const QJsonObject linked{{"kind", "control"}, {"render", "knob"}, {"control", "eq.band1Freq"}};
        const QJsonObject enabled{{"kind", "control"}, {"render", "switch"}, {"control", "eq.band1Enabled"}};
        const QJsonObject cross{{"kind", "control"}, {"render", "knob"}, {"control", "eq.lowMidFreq"}};
        const QJsonObject elements{{"#1", pad}, {"#2", linked}, {"#3", enabled}, {"#4", cross}};
        const QJsonObject styles{{"eq", QJsonObject{{"elements", elements}, {"color", "#123456"}}},
                                 {"output.eq", QJsonObject{{"color", "#654321"}}}};
        const QJsonObject ui{{"dsp", styles}, {"constants", QJsonArray{"eq.midFreq"}}};
        Bench bench(graph, QJsonObject{{"interface", ui}});
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        const int first = opOf(graph, 0, "eq"), second = opOf(graph, 1, "eq");
        QVERIFY(first >= 0 && second >= 0);
        const auto key = [&](int lane, int op, const QString &name) {
            return Mixer::valueKey(laneId(graph, lane), op, name);
        };
        const auto stepKey = [&](int lane, int op) {
            const auto ops = graph["lanes"].toArray().at(lane).toObject()["ops"].toArray();
            return "eq:" + ops.at(op).toObject()["id"].toString();
        };
        auto *a = control<Mixer::EqEditor>(&mixer, 0, stepKey(0, first));
        auto *b = control<Mixer::EqEditor>(&mixer, 1, stepKey(1, second));
        QVERIFY(a && b && a != b);
        QCOMPARE(a->state().number("lowFreq"), 80.);
        QCOMPARE(b->state().number("lowFreq"), 320.);
        QVERIFY(!a->findChild<QWidget *>("eq-midFreq")->isEnabled());
        QVERIFY(a->findChild<QWidget *>("eq-curve"));
        const auto master = mixer.equalizer(0);
        QVERIFY(master && master != a && master != b);
        QCOMPARE(master->state().number("lowFreq"), 200.);
        QCOMPARE(a->findChild<QWidget *>("eq-midFreq")->property("brickAccent").toString(), QString("#123456"));
        QCOMPARE(master->findChild<QWidget *>("eq-midFreq")->property("brickAccent").toString(), QString("#654321"));
        QVERIFY(mixer.findChild<QWidget *>("mixer-eq-tab"));
        auto *frame = a->parentWidget();
        while (frame && !frame->property("stackItem").isValid())
            frame = frame->parentWidget();
        QVERIFY(frame);
        auto *xy = static_cast<Mixer::Pad *>(frame->findChild<QWidget *>("brick-pad"));
        auto *view = static_cast<Mixer::Knob *>(frame->findChild<QWidget *>("brick-linked-knob"));
        auto *toggle = static_cast<Mixer::Switch *>(frame->findChild<QWidget *>("brick-linked-switch"));
        QVERIFY(xy && view && toggle);
        // No hidden primary knob for an inactive point: the X/Y surface uses the canonical binding.
        QVERIFY(!xy->axis(0));
        QVERIFY(!a->findChild<QWidget *>("eq-band1Freq"));
        const auto freq = key(0, first, "band1Freq");
        const auto crossover = key(0, first, "lowMidFreq");
        const auto &bindings = mixer.controlBindings();
        const auto crossBinding = std::find_if(bindings.cbegin(), bindings.cend(),
                                               [&](const Mixer::Binding &one) { return one.key == crossover; });
        QVERIFY(crossBinding != bindings.cend());
        Mixer::Knob *crossView = nullptr;
        for (auto *widget : frame->findChildren<QWidget *>("brick-linked-knob"))
            if (widget->accessibleName() == crossBinding->title)
                crossView = static_cast<Mixer::Knob *>(widget);
        QVERIFY(crossView && crossView != view);
        const auto otherFreq = key(1, second, "band1Freq");
        const auto savedOther = bench.store.bind(otherFreq)->load();
        xy->resize(200, 200);
        QTest::mouseClick(xy, Qt::LeftButton, {}, xy->pointOf(.25, .75).toPoint());
        QVERIFY(std::abs(view->range().toUnit(view->value()) - .25) < .01);
        QVERIFY(std::abs(bench.store.bind(key(0, first, "low"))->load() - .75f) < .01);
        QCOMPARE(bench.store.bind(otherFreq)->load(), savedOther);
        toggle->click();
        QCOMPARE(bench.store.bind(key(0, first, "band1Enabled"))->load(), 1.f);
        a->choose("band1");
        QTRY_VERIFY(a->findChild<QWidget *>("eq-band1Freq"));
        view->setValueNotify(1700);
        QCOMPARE(bench.store.bind(freq)->load(), 1700.f);
        QVERIFY(std::abs(a->state().number("band1Freq") - 1700.) < 1e-4);
        a->choose({});
        QTRY_VERIFY(!a->findChild<QWidget *>("eq-band1Freq"));
        QString error;
        // This real source graph has physical I/O, not a host bus. Keep the two contracts distinct.
        QVERIFY(!mixer.observeHostValues({{freq, 2100.f}}, error));
        QVERIFY(!error.isEmpty());
        QCOMPARE(bench.store.bind(freq)->load(), 1700.f);
        const auto refreshValue = [&](const QString &field, float value) {
            const auto binding = std::find_if(bindings.cbegin(), bindings.cend(),
                                              [&](const Mixer::Binding &one) { return one.key == field; });
            QVERIFY(binding != bindings.cend());
            bench.store.bind(field)->store(value);
            binding->refresh();
        };
        refreshValue(freq, 2100.f);
        QVERIFY(std::abs(view->value() - 2100.) < 1e-4);
        QCOMPARE(a->state().number("band1Freq"), 2100.);
        QCOMPARE(bench.store.bind(otherFreq)->load(), savedOther);
        // A rejected crossover must refresh from the accepted state, not the attempted external value.
        const auto savedCross = bench.store.bind(crossover)->load();
        bench.store.bind(crossover)->store(6000.f);
        crossBinding->refresh();
        QCOMPARE(bench.store.bind(crossover)->load(), savedCross);
        QCOMPARE(crossView->value(), double(savedCross));
        // A zero gain range has no travel but must not overwrite the saved normalized gain.
        const auto gain = key(0, first, "low");
        const auto range = key(0, first, "rangeDb");
        const auto savedGain = bench.store.bind(gain)->load();
        refreshValue(range, 0.f);
        QVERIFY(std::isfinite(a->displayScale("low").toUnit(a->displayValue("low"))));
        QTest::mouseClick(xy, Qt::LeftButton, {}, xy->pointOf(.25, .1).toPoint());
        QCOMPARE(bench.store.bind(gain)->load(), savedGain);
        refreshValue(range, 12.f);
        QVERIFY(std::abs(a->displayValue("low") - (double(savedGain) * 2 - 1) * 12) < 1e-4);
    }

    void fullyFrozenSourceEqDoesNotConstructEditors()
    {
        QFile fixture(DESKTOP_FIXTURES "/source-eq-graph.json");
        QVERIFY(fixture.open(QIODevice::ReadOnly));
        const auto graph = QJsonDocument::fromJson(fixture.readAll()).object();
        const int first = opOf(graph, 0, "eq"), second = opOf(graph, 1, "eq");
        QVERIFY(first >= 0 && second >= 0);
        const auto ops = graph["lanes"].toArray().at(0).toObject()["ops"].toArray();
        const auto source = ops.at(first).toObject();
        QJsonArray constants;
        for (const auto &item : source["controls"].toArray())
            constants.append("eq." + item.toObject()["control"].toString());
        const QJsonObject ui{{"constants", constants}};
        Bench bench(graph, QJsonObject{{"interface", ui}});
        const auto key = Mixer::valueKey(laneId(graph, 0), first, "lowFreq");
        bench.store.bind(key)->store(700.f);
        bench.options.keepValues = true;
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        QCOMPARE(bench.store.bind(key)->load(), 80.f);
        // Only the two historical Master/Cue editors remain; no hidden source editor or mirrored control.
        QCOMPARE(mixer.findChildren<QWidget *>("eq-editor").size(), 2);
        QVERIFY(mixer.equalizer(0) && mixer.equalizer(1));
        QCOMPARE(mixer.equalizer(0)->state().number("lowFreq"), 200.);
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
                               {"id", "split-first-strip-sum"},
                               {"bus", 0},
                               {"left", 1},
                               {"right", 2},
                               {"args", QJsonObject{{"leftGain", 1}, {"rightGain", .5}}}});
        const int sum = int(ops.size()) - 1;
        // A filter whose cutoff (0..1) follows minHz and maxHz, as described by the engine.
        ops.append(QJsonObject{{"kind", "hpHPF"},
                               {"id", "band-conversion-filter"},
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
        const QJsonObject linked{{"kind", "control"}, {"render", "fader"}, {"shape", "marker"},
                                 {"lane", "s0"},      {"op", "b2"},        {"control", "band.level"}};
        const QJsonObject page{
            {"columns", 8}, {"cells", QJsonObject{{"#1", 0}}}, {"elements", QJsonObject{{"#1", linked}}}};
        Bench bench(graph,
                    QJsonObject{{"interface",
                                 QJsonObject{{"pages", QJsonObject{{"0", page}}},
                                             {"constants", QJsonArray{"output.eq.eqLowSolo"}},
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
        QCOMPARE(bandColumns.at(1)->title(), QString("Platine 1 · Paire 3–4"));
        QVERIFY(bandColumns.at(0)->findChildren<QFrame *>("brick-panel").size() == 1);
        auto level = control<Mixer::Fader>(bandColumns.at(1), 0, Mixer::valueKey(id, sum, "rightGain"));
        QVERIFY(level);
        QVERIFY(std::abs(level->value() + 6.0206) < .001);
        const auto linkedFaders = bricks<Mixer::Fader>(&mixer, "brick-linked-fader");
        QCOMPARE(linkedFaders.size(), 1);
        auto *view = linkedFaders.first();
        QCOMPARE(view->accessibleName(), QString("Branche · Paire 3–4"));
        QCOMPARE(view->value(), level->value());
        view->setValueNotify(0);
        QCOMPARE(level->value(), 0.);
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, sum, "leftGain"))->load(), 1.f);
        const auto lower = level->range().fromUnit(.25);
        level->setValueNotify(lower);
        QCOMPARE(view->value(), lower);
        level->setValueNotify(0);
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, sum, "rightGain"))->load(), 1.f);
        // Frozen in the editor while it was being tried: back to the level of the model.
        auto edited = bench.options;
        edited.keepValues = true;
        edited.layout = QJsonObject{{"interface", QJsonObject{{"constants", QJsonArray{"band.level"}}}}};
        edited.frozen = [](const QString &, const QStringList &) {
            return new QWidget;
        };
        Mixer::Surface frozenLevel([] {}, edited);
        QCOMPARE(bench.store.bind(Mixer::valueKey(id, sum, "rightGain"))->load(), .5f);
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
        const auto &bindings = mixer.controlBindings();
        auto match = [&mute](const Mixer::Binding &one) {
            return one.key == mute;
        };
        const auto binding = std::find_if(bindings.cbegin(), bindings.cend(), match);
        QVERIFY(binding != bindings.cend());
        QCOMPARE(binding->position(), 1.);
        binding->apply(0.);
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
            "Mix", payload, theme, [](auto, auto, auto) { return false; }, revision,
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
        Browser opened;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        auto connectEngine = [&] {
            emit channel.connected();
            emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        };
        connectEngine();
        const auto before = transport.requests.size();
        mixer.observeModel(api, "preset-1");
        QCOMPARE(transport.requests.size(), before);
        emit channel.disconnected();
        QVERIFY(!launch->isEnabled());
        connectEngine();
        const auto snapshot = transport.requests.size() - 1;
        QCOMPARE(transport.requests.at(snapshot).url.path(), QString("/api/models/preset-1"));
        QCOMPARE(transport.requests.size(), before + 2);
        QVERIFY(!launch->isEnabled());
        const QJsonObject modelState{{"id", "preset-1"}, {"maquette", confirmed}};
        auto fresh = modelState;
        fresh["executable"] = QJsonObject{{"version", "1.0.0-build.9"}, {"executable", "Mix.exe"}, {"current", true}};
        emit channel.textReceived(
            QString::fromUtf8(QJsonDocument(QJsonObject{{"type", "models.changed"}, {"data", fresh}}).toJson()));
        transport.reply(snapshot, 200, QJsonDocument(modelState).toJson());
        const auto labels = mixer.findChildren<QLabel *>("maquette-build");
        QCOMPARE(labels.size(), 1);
        QVERIFY(std::any_of(labels.begin(), labels.end(), [](auto *l) { return l->text().contains("1.0.0-build.9"); }));
        QVERIFY(launch->isEnabled());
        emit channel.disconnected();
        connectEngine();
        transport.reply(transport.requests.size() - 1, 200, QJsonDocument(modelState).toJson());
        QVERIFY(launch->isEnabled());
        QVERIFY(
            std::none_of(labels.begin(), labels.end(), [](auto *l) { return l->text().contains("1.0.0-build.9"); }));
        // The destination read before the outage is forgotten: nothing leaves until it is known again.
        action = MixerPreview::ModelAction::Executable;
        const auto unknown = errors.size();
        launch->trigger();
        QCOMPARE(errors.size(), unknown + 1);
        QVERIFY(action == MixerPreview::ModelAction::Executable);
        QVERIFY(!mixer.findChild<QAction *>("open-portable-runs")->isEnabled());
        openExports(mixer);
        QVERIFY(action == MixerPreview::ModelAction::Github);
        auto *published = mixer.findChild<QAction *>("open-portable-releases");
        QVERIFY(published && !published->isEnabled());
        std::exchange(reply, {})({destination("timox/SCMixer-Builder", "main"), {}, {}});
        // The official repository is public, and says so before anything leaves.
        auto *shown = mixer.findChild<QAction *>("github-target");
        QCOMPARE(shown->text(), QString("Vers timox/SCMixer-Builder · branche main · dépôt public"));
        QVERIFY(shown->toolTip().contains("copie privée"));
        QVERIFY(published->isEnabled() && published->toolTip().contains("timox/SCMixer-Builder"));
        // Settings saved in another window are followed.
        auto elsewhere = QJsonObject::fromVariantMap(destination("prive/Copie", "main"));
        elsewhere["revision"] = 2;
        emit channel.textReceived(
            QString::fromUtf8(QJsonDocument(QJsonObject{{"type", "github.changed"}, {"data", elsewhere}}).toJson()));
        QCOMPARE(shown->text(), QString("Vers prive/Copie · branche main"));
        QVERIFY(shown->toolTip().isEmpty() || !shown->toolTip().contains("public"));
        // Two pages: the trials of Actions and the published portables, both of the copy.
        QDesktopServices::setUrlHandler("https", &opened, "open");
        mixer.findChild<QAction *>("open-portable-runs")->trigger();
        published->trigger();
        QDesktopServices::unsetUrlHandler("https");
        QCOMPARE(opened.urls,
                 (QStringList{"https://github.com/prive/Copie/actions/workflows/portable.yml",
                              "https://github.com/prive/Copie/releases"}));
        // An address that is not the page of the repository shown is not opened.
        for (const char *bad :
             {"http://github.com/prive/Copie/releases", "https://exemple.org/prive/Copie/releases",
              "https://github.com/timox/SCMixer-Builder/releases", "https://x@github.com/prive/Copie/releases",
              "https://github.com/prive/Copie/releases?token=x"}) {
            elsewhere["revision"] = elsewhere["revision"].toInt() + 1;
            elsewhere["releases"] = bad;
            emit channel.textReceived(QString::fromUtf8(
                QJsonDocument(QJsonObject{{"type", "github.changed"}, {"data", elsewhere}}).toJson()));
            QVERIFY2(!published->isEnabled(), bad);
        }
        launch->trigger();
        QVERIFY(action == MixerPreview::ModelAction::Build);
        QCOMPARE(request["target"].toMap()["repository"].toString(), QString("prive/Copie"));
        QCOMPARE(request["layoutRevision"].toString(), savedRevision);
        QCOMPARE(request["verifyAudio"].toBool(), false);
        std::exchange(reply, {})({{}, "GITHUB_TOKEN_MISSING", "Jeton GitHub absent."});
        QVERIFY(errors.last().contains("GITHUB_TOKEN_MISSING"));
        // A reply without request id is not taken as a launched build.
        const auto reported = errors.size();
        launch->trigger();
        std::exchange(reply, {})({QVariantMap{}, {}, {}});
        QCOMPARE(errors.size(), reported + 1);
        auto *fabricate = mixer.findChild<QPushButton *>("fabrication-launch");
        QVERIFY(fabricate && fabricate->isEnabled());
        fabricate->click();
        QVERIFY(action == MixerPreview::ModelAction::Github);
        QVERIFY(!fabricate->isEnabled());
        auto directTarget = destination("prive/Copie", "main");
        directTarget["revision"] = elsewhere["revision"].toInt() + 1;
        std::exchange(reply, {})({directTarget, {}, {}});
        QVERIFY(action == MixerPreview::ModelAction::Build);
        QCOMPARE(request["target"].toMap(), (QVariantMap{{"repository", "prive/Copie"}, {"ref", "main"}}));
        QCOMPARE(request["layoutRevision"].toString(), savedRevision);
        std::exchange(reply, {})({QVariantMap{{"request", "scmixer-0123abcd"}, {"characters", 7109}}, {}, {}});
        QVERIFY(mixer.findChild<QLabel *>("mixer-preview-status")->text().contains("scmixer-0123abcd"));
        auto *editor = editorOf(mixer);
        QTRY_VERIFY(shapeButton(mixer, "bars"));
        shapeButton(mixer, "bars")->click();
        QTRY_VERIFY(static_cast<Mixer::Fader *>(editor->surface()->findChild<QWidget *>("brick-fader"))->printsValue());
        // Two tabs with the same name are refused at the place of the action.
        for (int i = 0; i < 2; ++i) {
            QVERIFY(editor->document.addTab());
            editor->choose({MaquettePick::Family, "mix"});
            editor->choose({MaquettePick::All, {}});
        }
        QTRY_VERIFY(mixer.findChild<QLineEdit *>("maquette-tab-2"));
        auto second = mixer.findChild<QLineEdit *>("maquette-tab-2");
        second->selectAll();
        QTest::keyClicks(second, editor->document.tabs().first());
        auto refusal = mixer.findChild<QLabel *>("maquette-tab-error");
        QVERIFY(!refusal->isHidden() && refusal->text().contains("onglet"));
        QVERIFY(editor->document.tabs().at(0) != editor->document.tabs().at(1));
        mixer.findChild<QPushButton *>("maquette-remove-tab-2")->click();
        QCOMPARE(editor->document.tabs().size(), 1);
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
    // ---- Editor: one pick for the structure and the surface, one history, one document.
    void pickIsSharedByBothSides()
    {
        Window window;
        auto *editor = window.editor;
        const auto eq = familyOf("DJ EQ 4"), vcf = familyOf("DJ VCF");
        // From the structure to the surface: the panel of the unfolded deck is marked.
        editor->findChild<QTreeWidget *>("maquette-structure")
            ->setCurrentItem(rowOf(editor, {MaquettePick::Family, vcf}));
        QCOMPARE(editor->picked(), (MaquettePick{MaquettePick::Family, vcf}));
        auto marked = [&] {
            return editor->marks()->marked();
        };
        QTRY_COMPARE(marked().size(), 1);
        auto *panel = window.panel(vcf);
        QVERIFY(panel);
        QCOMPARE(marked().first().size(), panel->size());
        // From the surface to the structure: a control picks its setting and does not move.
        auto *knob = window.control(eq);
        QVERIFY(knob);
        const auto key = knob->property("brickKey").toString();
        const double before = knob->value();
        window.click(knob, 40);
        QCOMPARE(editor->picked(), (MaquettePick{MaquettePick::Setting, key}));
        QCOMPARE(window.control(eq)->value(), before);
        QTRY_COMPARE(editor->findChild<QTreeWidget *>("maquette-structure")->currentItem(),
                     rowOf(editor, {MaquettePick::Setting, key}));
        QTRY_COMPARE(window.preview->findChild<QLabel *>("maquette-title")->text(), editor->document.nameOf(key));
        QVERIFY(!editor->document.dirty());
        // The title of the panel picks the whole processing.
        window.click(window.panel(eq)->findChild<QLabel *>("brick-panel-title"));
        QCOMPARE(editor->picked(), (MaquettePick{MaquettePick::Family, eq}));
        // The equalizer of the outputs has its own page: it opens with the pick.
        editor->choose({MaquettePick::Setting, "output.eq.eqBand3Freq"});
        QCOMPARE(editor->pageName(), QString("Égaliseur des sorties"));
        QTRY_COMPARE(marked().size(), 1);
        QCOMPARE(rowOf(editor, {MaquettePick::Setting, "output.eq.eqBand3Freq"})->parent()->text(0),
                 QString("Point 3"));
        // Foot of an output strip, outside any panel.
        editor->choose({MaquettePick::Setting, "output.mix.mute"});
        QTRY_COMPARE(marked().size(), 2);
    }

    void frozenSettingStaysReachable()
    {
        Window window;
        auto *editor = window.editor;
        const auto vcf = familyOf("DJ VCF");
        const auto &family = *editor->document.family(vcf);
        QStringList keys;
        for (const auto &param : family.params)
            keys << param.key;
        const auto last = keys.last();
        rowOf(editor, {MaquettePick::Setting, last})->setCheckState(0, Qt::Unchecked);
        QVERIFY(editor->document.frozen(last));
        editor->choose({MaquettePick::Setting, last});
        // No control any more, but its name in the list of the panel is marked and picks it.
        QTRY_VERIFY(!window.controlOf(last));
        QTRY_COMPARE(editor->marks()->marked().size(), 1);
        // A processing whose settings are all frozen keeps its panel in the editor, not in the portable.
        editor->document.freeze(keys, true);
        editor->undo();
        editor->redo();
        QTRY_VERIFY(window.panel(vcf) && window.panel(vcf)->findChild<QWidget *>("frozen-chips"));
        Bench bench(portableGraph(), editor->document.layout());
        Mixer::Surface portable([] {}, bench.options);
        QVERIFY(portable.coversControls());
        QVERIFY(portable.findChildren<QWidget *>("frozen-chips").isEmpty());
        for (auto *frame : portable.findChildren<QFrame *>("brick-panel"))
            QVERIFY(frame->property("portableDsp") != vcf);
    }

    void tryingMovesTheSoundNotTheMaquette()
    {
        Window window;
        auto *editor = window.editor;
        const auto eq = familyOf("DJ EQ 4");
        window.preview->findChild<QPushButton *>("maquette-mode-try")->click();
        QVERIFY(!editor->marks()->isVisibleTo(editor));
        auto *knob = window.control(eq);
        const auto key = knob->property("brickKey").toString();
        const double model = knob->value();
        knob->setValueNotify(model - 6);
        QVERIFY(!editor->document.dirty());
        // The value being tried outlives a redrawn surface, and still returns to the model's.
        editor->document.rename("mix.balance", "Panoramique");
        editor->undo();
        editor->redo();
        QTRY_VERIFY(window.controlOf("mix.balance")
                    && window.controlOf("mix.balance")->accessibleName() == "Panoramique");
        knob = window.controlOf(key);
        QCOMPARE(knob->value(), model - 6);
        QTest::mouseDClick(knob, Qt::LeftButton);
        QCOMPARE(knob->value(), model);
    }

    void frozenSwitchesGoBackToTheModel()
    {
        Window window;
        auto *editor = window.editor;
        const auto vcf = familyOf("DJ VCF");
        window.preview->findChild<QPushButton *>("maquette-mode-try")->click();
        for (const auto &key : {vcf + ".active", QString("mix.cue"), QString("output.mix.mute")}) {
            QTRY_VERIFY(window.switchOf(key));
            const bool model = window.switchOf(key)->isChecked();
            window.switchOf(key)->click();
            QCOMPARE(window.switchOf(key)->isChecked(), !model);
            rowOf(editor, {MaquettePick::Setting, key})->setCheckState(0, Qt::Unchecked);
            QTRY_VERIFY(!window.switchOf(key));
            editor->undo();
            QTRY_VERIFY(window.switchOf(key));
            QCOMPARE(window.switchOf(key)->isChecked(), model);
        }
    }

    void editingLeavesTheKeyboardOutOfTheControls()
    {
        Window window;
        auto *editor = window.editor;
        const auto eq = familyOf("DJ EQ 4");
        auto *knob = window.control(eq);
        const double model = knob->value();
        QTest::keyClick(knob, Qt::Key_Up);
        QCOMPARE(knob->value(), model);
        auto *active = window.switchOf(eq + ".active");
        const bool on = active->isChecked();
        QTest::keyClick(active, Qt::Key_Space);
        QCOMPARE(active->isChecked(), on);
        window.sheets.clear();
        QTest::keyClick(window.panel(eq)->findChild<QToolButton *>("brick-sheet"), Qt::Key_Space);
        QCOMPARE(window.sheets.size(), 1);
        window.preview->findChild<QPushButton *>("maquette-mode-try")->click();
        QTest::keyClick(knob, Qt::Key_Up);
        QVERIFY(knob->value() > model);
        QTest::keyClick(active, Qt::Key_Space);
        QCOMPARE(active->isChecked(), !on);
    }

    void equalizerSheetOpensWhileEditing()
    {
        Window window;
        window.editor->choose({MaquettePick::Family, "output.eq"});
        QCOMPARE(window.editor->pageName(), QString("Égaliseur des sorties"));
        QApplication::processEvents();
        window.sheets.clear();
        // Whatever lies under the pointer there: the button itself, not covered by the marks.
        auto *sheet = window.editor->surface()->tabWidget()->currentWidget()->findChild<QToolButton *>("brick-sheet");
        auto *preview = window.preview.get();
        QTest::mouseClick(preview->childAt(sheet->mapTo(preview, sheet->rect().center())), Qt::LeftButton);
        QCOMPARE(window.sheets, (QStringList{"output/eq"}));
    }

    void stripsArePickedOnBothSides()
    {
        Window window;
        auto *editor = window.editor;
        auto *tree = editor->findChild<QTreeWidget *>("maquette-structure");
        editor->surface()->tabWidget()->setCurrentIndex(1);
        tree->setCurrentItem(rowOf(editor, {MaquettePick::Strip, "2"}));
        QCOMPARE(editor->picked(), (MaquettePick{MaquettePick::Strip, "2"}));
        QCOMPARE(editor->pageName(), QString("Mixeur"));
        QTRY_COMPARE(editor->marks()->marked().size(), 1);
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-strip-left"));
        // The title of the unfolded strip, back to its row.
        for (auto *box : editor->surface()->findChildren<QGroupBox *>("mixer-strip"))
            if (box->property("mixerStrip").toInt() == 0) {
                const QPoint title(box->width() / 2, 6);
                QTest::mouseClick(editor->marks(), Qt::LeftButton, {},
                                  editor->marks()->mapFromGlobal(box->mapToGlobal(title)));
            }
        QCOMPARE(editor->picked(), (MaquettePick{MaquettePick::Strip, "0"}));
        QTRY_COMPARE(tree->currentItem(), rowOf(editor, {MaquettePick::Strip, "0"}));
    }

    void equalizerScrollsWhileEditing()
    {
        Window window;
        window.preview->resize(1200, 700);
        window.editor->choose({MaquettePick::Family, "output.eq"});
        QApplication::processEvents();
        auto *tabs = window.editor->surface()->tabWidget();
        auto *area = Mixer::Surface::scrollOf(tabs->currentWidget());
        QVERIFY(area);
        area->widget()->setMinimumHeight(3000);
        QTRY_VERIFY(area->verticalScrollBar()->maximum() > 0);
        auto *marks = window.editor->marks();
        QTRY_COMPARE(marks->size(), area->viewport()->size());
        const QPointF at(marks->rect().center());
        QWheelEvent wheel(at, marks->mapToGlobal(at), {}, {0, -240}, Qt::NoButton, Qt::NoModifier, Qt::NoScrollPhase,
                          false);
        QApplication::sendEvent(marks, &wheel);
        QVERIFY(area->verticalScrollBar()->value() > 0);
    }

    void roomIsTheOneOfThePortablePage()
    {
        Window window;
        QTRY_VERIFY(window.editor->availableSize().isValid());
        const auto room = window.editor->availableSize();
        // The bar of the portable, its tabs, its state and margins stand around the page.
        QVERIFY(room.height() < Mixer::portableWindow.height() - 80);
        QVERIFY(room.height() > 400);
        QVERIFY(room.width() < Mixer::portableWindow.width());
    }

    void savedMuteCountsTheLane()
    {
        auto graph = portableGraph();
        auto lanes = graph["lanes"].toArray();
        QCOMPARE(Mixer::Surface([] {}, Bench(graph).options).savedText("mix.mute"), QString("Non"));
        auto mute = [&](int index) {
            auto lane = lanes[index].toObject();
            lane["mute"] = true;
            lanes[index] = lane;
            graph["lanes"] = lanes;
        };
        mute(0);
        QCOMPARE(Mixer::Surface([] {}, Bench(graph).options).savedText("mix.mute"), QString("Selon la tranche"));
        for (int i = 1; i < lanes.size(); ++i)
            if (lanes[i].toObject()["kind"] == "source")
                mute(i);
        QCOMPARE(Mixer::Surface([] {}, Bench(graph).options).savedText("mix.mute"), QString("Oui"));
    }

    void frozenCrossoverNeverLeavesTheEqualizerApart()
    {
        Bench bench(portableGraph());
        const auto graph = portableGraph();
        const int master = [&] {
            for (int i = 0; i < graph["lanes"].toArray().size(); ++i)
                if (graph["lanes"].toArray()[i].toObject()["kind"] == "output")
                    return i;
            return -1;
        }();
        const int op = opOf(graph, master, "output.eq");
        const auto low = Mixer::valueKey(laneId(graph, master), op, "eqLowMidFreq");
        const auto high = Mixer::valueKey(laneId(graph, master), op, "eqMidHighFreq");
        const float lowModel = *bench.store.bind(low), highModel = *bench.store.bind(high);
        *bench.store.bind(low) = highModel + 1000;
        *bench.store.bind(high) = highModel + 4000;
        bench.options.keepValues = true;
        bench.options.layout
            = QJsonObject{{"interface", QJsonObject{{"constants", QJsonArray{"output.eq.eqMidHighFreq"}}}}};
        Mixer::Surface surface([] {}, bench.options);
        QCOMPARE(bench.store.bind(high)->load(), highModel);
        QCOMPARE(bench.store.bind(low)->load(), lowModel);
    }

    void aProcessingOfAFoldedStripOpensIt()
    {
        const auto vcf = familyOf("DJ VCF");
        // The filter only stands on the third deck.
        Window window([&](QJsonObject &model) {
            auto graph = model["portable"].toObject();
            auto lanes = graph["lanes"].toArray();
            for (int i = 0; i < lanes.size(); ++i) {
                auto lane = lanes[i].toObject();
                auto ops = lane["ops"].toArray();
                for (int o = 0; o < ops.size(); ++o)
                    if (auto step = ops[o].toObject(); i != 2 && step["family"] == vcf) {
                        step.remove("family");
                        ops[o] = step;
                    }
                lane["ops"] = ops;
                lanes[i] = lane;
            }
            graph["lanes"] = lanes;
            model["portable"] = graph;
        });
        QVERIFY(!window.panel(vcf));
        window.editor->choose({MaquettePick::Family, vcf});
        QTRY_VERIFY(window.panel(vcf));
        QTRY_COMPARE(window.editor->marks()->marked().size(), 1);
    }

    void redrawingKeepsTheEqualizerShown()
    {
        Window window;
        auto *editor = window.editor;
        editor->choose({MaquettePick::Family, "output.eq"});
        QTRY_VERIFY(editor->neededSize().isValid());
        const auto page = editor->neededSize();
        editor->surface()->showEqualizer(1);
        // Not its address: the next surface may be given the same one.
        const QPointer<QWidget> before = editor->surface();
        editor->document.rename("mix.balance", "Panoramique");
        editor->undo();
        editor->redo();
        QTRY_VERIFY(!before && editor->surface());
        QCOMPARE(editor->surface()->shownEqualizer(), 1);
        // The announced size follows the page, even without a new pick.
        QTRY_COMPARE(editor->neededSize(), page);
        editor->surface()->tabWidget()->setCurrentIndex(0);
        QTRY_VERIFY(editor->neededSize() != page);
    }

    void sameDisplayedNameKeepsTwoGroups()
    {
        Window window;
        auto &document = window.editor->document;
        const auto eq = familyOf("DJ EQ 4"), vcf = familyOf("DJ VCF");
        document.editStyle(eq, "label", "Effets");
        document.editStyle(vcf, "label", "Effets");
        window.preview->findChild<QPushButton *>("maquette-view-settings")->click();
        const auto heads
            = window.editor->findChild<QTreeWidget *>("maquette-table")->findItems("Effets", Qt::MatchExactly);
        QCOMPARE(heads.size(), 2);
        heads.first()->setCheckState(3, Qt::Unchecked);
        QCOMPARE(document.list("constants").size(), document.family(eq)->params.size());
    }

    void movingTabCarriesGridAndStrips()
    {
        Window window;
        auto &doc = window.editor->document;
        doc.editUi([](QJsonObject &ui) {
            ui = QJsonDocument::fromJson("{\"tabs\":[\"A\",\"B\",\"C\"],\"dsp\":{\"input\":{\"tab\":2}},\"blocks\":{"
                                         "\"s0\":{\"tab\":1}},\"pages\":{\"1\":{\"columns\":3}}}")
                     .object();
        });
        QVERIFY(doc.moveTab(1, 3));
        QCOMPARE(doc.tabs(), QStringList({"B", "C", "A"}));
        QCOMPARE(doc.blockTab("s0"), 3);
        QCOMPARE(doc.tab("input"), 1);
        QCOMPARE(doc.table("page:3")["columns"].toInt(), 3);
        QVERIFY(!doc.moveTab(3, 0));
        window.editor->undo();
        QCOMPARE(doc.blockTab("s0"), 1);
    }

    void themeAndPageDimensionsAreUndoable()
    {
        Window window;
        auto *editor = window.editor;
        auto &doc = editor->document;
        auto *theme = editor->findChild<QPushButton *>("maquette-theme");
        QVERIFY(theme);
        QTimer::singleShot(0, editor, [editor] {
            auto *dialog = editor->findChild<QDialog *>();
            if (!dialog)
                return;
            auto *preset = dialog->findChild<QComboBox *>();
            preset->setCurrentIndex(2);
            emit preset->activated(2);
            dialog->accept();
        });
        theme->click();
        QCOMPARE(doc.ui().value("theme")["name"].toString(), QString("Cuivre"));
        QCOMPARE(doc.ui().value("knob").toString(), QString("cap"));
        QTRY_VERIFY(editor->surface()->styleSheet().contains("#30251e"));
        auto *dimensions = editor->findChild<QPushButton *>("maquette-dimensions");
        QVERIFY(dimensions);
        QTimer::singleShot(0, editor, [editor] {
            auto *dialog = editor->findChild<QDialog *>();
            if (!dialog)
                return;
            const auto sizes = dialog->findChildren<QSpinBox *>();
            sizes.first()->setValue(1001);
            sizes.last()->setValue(577);
            dialog->accept();
        });
        dimensions->click();
        auto total = [](const QJsonObject &lines) {
            int sum = 0;
            for (const auto &value : lines)
                sum += value.toInt();
            return sum;
        };
        QCOMPARE(total(doc.table("page:0")["columnWidths"].toObject()), 1001);
        QCOMPARE(total(doc.table("page:0")["rowHeights"].toObject()), 577);
        editor->undo();
        QVERIFY(!doc.table("page:0").contains("columnWidths"));
        editor->undo();
        QVERIFY(!doc.ui().contains("theme"));
    }

    void addingHistoryFromPalette()
    {
        Window window;
        auto *editor = window.editor;
        auto *button = editor->findChild<QPushButton *>("maquette-spectrogram-add");
        QVERIFY(button);
        button->click();
        const auto elements = editor->document.captions("page:0");
        QCOMPARE(elements["#1"].toObject()["kind"].toString(), QString("spectrogram"));
        QTRY_COMPARE(editor->surface()->laneHistory.size(), 1);
        QVERIFY(editor->surface()->laneMeters[0].isEmpty());
        QVERIFY(!editor->findChild<QAbstractButton *>("maquette-meter-needle"));
    }

    void historyIsNeverAMeter()
    {
        Window window(splitFirstStrip);
        auto *editor = window.editor;
        editor->document.editUi([](QJsonObject &ui) {
            ui = QJsonDocument::fromJson(
                     "{\"probe\":\"spectrum\",\"probes\":{\"s0\":[\"entry:b0\"]},\"probeModes\":{\"s0\":{\"entry:b0\":"
                     "\"spectrogram\"}},\"pages\":{\"0\":{\"elements\":{\"#1\":{\"kind\":\"spectrogram\",\"lane\":"
                     "\"s0\",\"at\":\"entry:b0\"}}}},\"stacks\":{\"s0.b0\":[\"level\",\"probe:entry:b0\"]}}")
                     .object();
        });
        editor->undo();
        editor->redo();
        QTRY_COMPARE(editor->surface()->pointScope.size(), 1);
        auto *surface = editor->surface();
        QCOMPARE(surface->pointScope.first()->objectName(), QString("brick-spectrogram"));
        QCOMPARE(surface->pointHistory.value(0).size(), 1);
        QCOMPARE(surface->pointHistory.value(0).first()->objectName(), QString("brick-spectrogram"));
        QVERIFY(surface->pointMeters.first().isEmpty());
        surface->feedPoint(0, {});
        auto *box = surface->pointScope.first()->parentWidget()->parentWidget();
        QCOMPARE(box->property("blockKey").toString(), QString("s0.b0"));
        auto *stack = box->layout();
        auto *level = box->findChild<QWidget *>("brick-fader")->parentWidget();
        QVERIFY(stack->indexOf(level) >= 0);
        QVERIFY(stack->indexOf(level) < stack->indexOf(surface->pointScope.first()->parentWidget()));
        editor->marks()->context(level, level->mapToGlobal(QPoint()));
        auto *menu = editor->marks()->findChild<QMenu *>("maquette-context");
        QVERIFY(menu);
        for (auto *action : menu->actions())
            if (action->text() == "Descendre")
                action->trigger();
        menu->close();
        QCOMPARE(editor->document.ui().value("stacks")["s0.b0"][0].toString(), QString("probe:entry:b0"));
        QVERIFY(!editor->document.ui()["stacks"].toObject().contains("s0.b1"));
    }

    // Each Scope keeps its own presentation: last spectrum, or successive
    // spectrogram columns.
    void scopeViewsReadTheirOwnData()
    {
        const Mixer::Colors colors;
        Mixer::Scope spectrum(colors, true, 104), history(colors, false, 104);
        spectrum.setFixedSize(310, 31 + spectrum.fontMetrics().height() + 4);
        history.setFixedSize(200, 31 + history.fontMetrics().height() + 4);
        const auto draw = [](Mixer::Scope &scope) {
            QImage image(scope.size(), QImage::Format_RGB32);
            scope.render(&image);
            return image;
        };
        StereoProbe::Frame frame{};
        frame.bands[0] = 1.;
        spectrum.feed(frame);
        history.feed(frame);
        QCOMPARE(draw(spectrum).pixelColor(5, 15), colors.accent);
        QCOMPARE(draw(history).pixelColor(199, 30), QColor(139, 220, 220));
        frame.bands[0] = 0.;
        frame.bands[1] = 1.;
        spectrum.feed(frame);
        history.feed(frame);
        const auto latest = draw(spectrum);
        QCOMPARE(latest.pixelColor(5, 15), colors.inset);
        QCOMPARE(latest.pixelColor(15, 15), colors.accent);
        const auto trace = draw(history);
        QCOMPARE(trace.pixelColor(198, 30), QColor(139, 220, 220));
        QCOMPARE(trace.pixelColor(199, 30), QColor(14, 22, 27));
        QCOMPARE(trace.pixelColor(199, 29), QColor(139, 220, 220));
        spectrum.reset();
        history.reset();
        QCOMPARE(draw(spectrum).pixelColor(15, 15), colors.inset);
        QCOMPARE(draw(history).pixelColor(199, 30), colors.inset);
    }

    void removingATabKeepsTheOneShown()
    {
        Window window;
        auto *editor = window.editor;
        for (const char *name : {"A", "B", "C"}) {
            QVERIFY(editor->document.addTab());
            QCOMPARE(editor->document.renameTab(int(editor->document.tabs().size()) - 1, name), QString());
        }
        editor->document.freeze({"mix.balance"}, true);
        editor->undo();
        auto *preview = window.preview.get();
        QTRY_COMPARE(editor->surface()->tabWidget()->tabText(2), QString("B"));
        editor->choose({MaquettePick::All, {}});
        editor->surface()->tabWidget()->setCurrentIndex(2);
        QTRY_VERIFY(preview->findChild<QPushButton *>("maquette-remove-tab-1"));
        preview->findChild<QPushButton *>("maquette-remove-tab-1")->click();
        QTRY_COMPARE(editor->surface()->tabWidget()->tabText(1), QString("B"));
        QCOMPARE(editor->pageName(), QString("B"));
        editor->undo();
        QTRY_COMPARE(editor->surface()->tabWidget()->tabText(1), QString("A"));
        QCOMPARE(editor->pageName(), QString("B"));
    }

    void orderAndLargeControls()
    {
        const auto graph = portableGraph();
        const auto vcf = familyOf("DJ VCF");
        const int op = opOf(graph, 0, vcf);
        const auto key = [&](const char *label) {
            return vcf + "." + variantControl(graph, 0, op, label);
        };
        const auto cutoff = key("centerHz"), quality = key("filterQ"), low = key("lowMix");
        Window window;
        auto &document = window.editor->document;
        const auto catalog = document.order(vcf);
        QVERIFY(document.place(quality, cutoff));
        QCOMPARE(document.order(vcf).mid(0, 3), (QStringList{quality, cutoff, low}));
        QVERIFY(document.enlarge(quality, true));
        Bench bench(graph, document.layout());
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        auto cell = [&](const QString &setting) {
            for (auto *widget : mixer.findChildren<QWidget *>("brick-knob"))
                if (widget->property("mixerStrip").toInt() == 0 && widget->property("brickKey") == setting) {
                    auto *grid = static_cast<Mixer::Panel *>(widget->parentWidget())->grid;
                    int row = 0, column = 0, rows = 0, columns = 0;
                    grid->getItemPosition(grid->indexOf(widget), &row, &column, &rows, &columns);
                    return QRect(column, row, columns, rows);
                }
            return QRect();
        };
        // Two cells by two, then the following ones in the free cells.
        QCOMPARE(cell(quality), QRect(0, 0, 2, 2));
        QCOMPARE(cell(cutoff), QRect(2, 0, 1, 1));
        QCOMPARE(cell(low), QRect(3, 0, 1, 1));
        QCOMPARE(cell(catalog.at(3)), QRect(2, 1, 1, 1));
        // A frozen setting keeps its rank.
        document.freeze({cutoff}, true);
        document.freeze({cutoff}, false);
        QCOMPARE(document.order(vcf).at(1), cutoff);
        // Back to the order of the catalog: nothing is left in the maquette.
        QVERIFY(document.place(cutoff, quality));
        document.enlarge(quality, false);
        QCOMPARE(document.layout(), QJsonObject{});
        QVERIFY(!document.place("mix.volume", "mix.balance"));
    }

    // The value of a constant is chosen in the maquette: the graph of the model keeps its own.
    void circuitStudioDoesNotEditFrozenValues()
    {
        Window window([](QJsonObject &model) { model["circuit"] = true; });
        auto *editor = window.editor;
        auto &document = editor->document;
        const QString key = "mix.balance";
        QVERIFY(document.presentationOnly());
        editor->choose({MaquettePick::Setting, key});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-freeze"));
        window.preview->findChild<QPushButton *>("maquette-freeze")->click();
        QVERIFY(document.frozen(key));
        QVERIFY(!document.setValue(key, 0.5));
        QVERIFY(document.values().isEmpty());
        QVERIFY(!window.preview->findChild<QLineEdit *>("maquette-value"));
        QVERIFY(!window.preview->findChild<QWidget *>("maquette-value-bar"));
        editor->undo();
        QVERIFY(!document.frozen(key));
        QTRY_VERIFY(window.controlOf(key));
        window.preview->findChild<QPushButton *>("maquette-mode-try")->click();
        auto *knob = window.controlOf(key);
        const auto initial = knob->value();
        knob->setValueNotify(initial + 10);
        QVERIFY(knob->value() != initial);
        QVERIFY(!document.dirty());
        QVERIFY(document.values().isEmpty());
    }

    void frozenValuesAreEdited()
    {
        Window window;
        auto *editor = window.editor;
        auto &document = editor->document;
        const auto vcf = familyOf("DJ VCF");
        const auto key = vcf + "." + variantControl(portableGraph(), 0, opOf(portableGraph(), 0, vcf), "centerHz");
        editor->choose({MaquettePick::Setting, key});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-freeze"));
        // A setting with a control keeps the value of the model.
        QVERIFY(!window.preview->findChild<QLineEdit *>("maquette-value"));
        QVERIFY(!document.setValue(key, 500));
        window.preview->findChild<QPushButton *>("maquette-freeze")->click();
        QTRY_VERIFY(window.preview->findChild<QLineEdit *>("maquette-value"));
        auto *field = window.preview->findChild<QLineEdit *>("maquette-value");
        QCOMPARE(field->text(), QString("1000"));
        auto type = [&](const QString &text) {
            field->setText(text);
            QTest::keyClick(field, Qt::Key_Return);
        };
        const auto folded = editor->surface()->findChildren<QWidget *>("folded-strip").size();
        type("2500,5");
        QTest::qWait(250);
        QCOMPARE(editor->surface()->findChildren<QWidget *>("folded-strip").size(), folded);
        QCOMPARE(folded, 3);
        QCOMPARE(document.values()[key].toDouble(), 2500.5);
        QCOMPARE(rowOf(editor, {MaquettePick::Setting, key})->text(1), QString("2501"));
        // Out of range: refused at the place of the action, nothing changes.
        type("90000");
        QVERIFY(!window.preview->findChild<QLabel *>("maquette-value-error")->isHidden());
        QCOMPARE(document.values()[key].toDouble(), 2500.5);
        // Every strip takes the value, in a copy: the surface shows it when the setting has its control again.
        const auto valued = MaquetteValues::applied(portableGraph(), document.values());
        for (int lane = 0; lane < 4; ++lane) {
            const auto place = Mixer::valueKey(laneId(valued, lane), opOf(valued, lane, vcf), key.section('.', -1));
            QCOMPARE(Mixer::graphValue(valued, place), 2500.5f);
            QCOMPARE(Mixer::graphValue(portableGraph(), place), 1000.f);
        }
        auto *back = window.preview->findChild<QPushButton *>("maquette-value-model");
        QVERIFY(back->isEnabled() && back->text().contains("1000"));
        back->click();
        QVERIFY(document.values().isEmpty() && document.frozen(key));
        // Turning the bar is one step, and showing the setting again forgets the value.
        QTRY_VERIFY(window.preview->findChild<QWidget *>("maquette-value-bar"));
        auto *bar = static_cast<Mixer::Fader *>(window.preview->findChild<QWidget *>("maquette-value-bar"));
        for (const double value : {2000., 3000., 4000.})
            bar->setValueNotify(value);
        QCOMPARE(document.values()[key].toDouble(), 4000.);
        editor->undo();
        QVERIFY(document.values().isEmpty());
        editor->redo();
        document.freeze({key}, false);
        QVERIFY(document.layout().isEmpty());
        editor->undo();
        editor->undo();
        QTRY_VERIFY(!window.controlOf(key) && document.frozen(key));
        document.freeze({key}, false);
        editor->choose({MaquettePick::Family, vcf});
        document.rename("mix.balance", "Panoramique");
        editor->undo();
        editor->redo();
        QTRY_VERIFY(window.controlOf(key));
        QCOMPARE(window.controlOf(key)->value(), 1000.);
    }

    void frozenSwitchesAndLevelsTakeAValue()
    {
        const auto graph = portableGraph();
        const auto vcf = familyOf("DJ VCF");
        Window window;
        auto *editor = window.editor;
        for (const auto &key : {vcf + ".active", QString("mix.cue"), QString("mix.mute"), QString("output.mix.mute")}) {
            const double model = MaquetteValues::valueOf(graph, key);
            editor->document.freeze({key}, true);
            editor->choose({MaquettePick::Setting, key});
            QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-value-model"));
            QTRY_COMPARE(window.preview->findChild<QLabel *>("maquette-title")->text(), editor->document.nameOf(key));
            const char *other = model != 0 ? "maquette-value-off" : "maquette-value-on";
            QTRY_VERIFY(window.preview->findChild<QPushButton *>(other)
                        && !window.preview->findChild<QPushButton *>(other)->isChecked());
            window.preview->findChild<QPushButton *>(other)->click();
            QCOMPARE(editor->document.values()[key].toDouble(), 1 - model);
            const auto valued = MaquetteValues::applied(graph, editor->document.values());
            QCOMPARE(MaquetteValues::valueOf(valued, key), 1 - model);
        }
        // A level is typed in decibels and stored as the gain the SynthDef reads.
        const Mixer::Surface::Conversion volume = MaquetteValues::describe(graph, "mix.volume").conversion();
        QCOMPARE(MaquetteValues::parse("−6 dB", volume.scale), std::optional<double>(-6));
        QVERIFY(std::abs(volume.toAudio(-6) - .501187f) < 1e-5);
        QCOMPARE(volume.toAudio(*MaquetteValues::parse("−∞", volume.scale)), 0.f);
        QVERIFY(!MaquetteValues::parse("fort", volume.scale) && !MaquetteValues::parse("12", volume.scale));
        // The table writes the values of the frozen settings too.
        editor->document.freeze({"input.controlLag"}, true);
        window.preview->findChild<QPushButton *>("maquette-view-settings")->click();
        rowOf(editor, {MaquettePick::Setting, "input.controlLag"}, "maquette-table")->setText(1, "0.25 s");
        QCOMPARE(editor->document.values()["input.controlLag"].toDouble(), .25);
    }

    void sizesLabelsAndCells()
    {
        const auto graph = portableGraph();
        const auto vcf = familyOf("DJ VCF"), eq = familyOf("DJ EQ 4");
        Window window;
        auto &document = window.editor->document;
        const auto keys = document.order(vcf);
        document.resize(keys[0], "wide");
        document.pin(keys[1], 7);
        document.editStyle(vcf, "columns", 3);
        document.editUi([](QJsonObject &ui) { ui["labelSize"] = 18; });
        document.editStyle(vcf, "scale", "large");
        document.editStyle(vcf, "labelPlace", "below");
        Bench bench(graph, document.layout());
        Mixer::Surface mixer([] {}, bench.options);
        mixer.setStyleSheet(Mixer::style());
        mixer.ensurePolished();
        QVERIFY(mixer.coversControls());
        auto find = [&](const QString &key) -> QWidget * {
            for (auto *widget : mixer.findChildren<QWidget *>("brick-knob"))
                if (widget->property("mixerStrip").toInt() == 0 && widget->property("brickKey") == key)
                    return widget;
            return nullptr;
        };
        auto cell = [&](const QString &key) {
            auto *widget = find(key);
            auto *grid = static_cast<Mixer::Panel *>(widget->parentWidget())->grid;
            int row = 0, column = 0, rows = 0, columns = 0;
            grid->getItemPosition(grid->indexOf(widget), &row, &column, &rows, &columns);
            return QRect(column, row, columns, rows);
        };
        QCOMPARE(cell(keys[0]), QRect(0, 0, 2, 1));
        QCOMPARE(cell(keys[1]), QRect(1, 2, 1, 1));
        QCOMPARE(cell(keys[2]), QRect(2, 0, 1, 1));
        QCOMPARE(cell(keys[3]), QRect(0, 1, 1, 1));
        // The whole name fits once its size is chosen, and the scale of a processing is its own.
        QVERIFY(find(keys[4])->sizeHint().height() > find(document.order(eq)[0])->sizeHint().height());
        for (const auto &key : keys)
            QVERIFY(find(key)->minimumSizeHint().width() > 60);
        // The size chosen for the whole maquette reaches the processings that have none.
        Bench standard(graph);
        Mixer::Surface plain([] {}, standard.options);
        plain.setStyleSheet(Mixer::style());
        plain.ensurePolished();
        for (auto *widget : plain.findChildren<QWidget *>("brick-knob"))
            if (widget->property("brickKey") == document.order(eq)[0])
                QVERIFY(find(document.order(eq)[0])->sizeHint().height() > widget->sizeHint().height());
        // A drop on a placed control exchanges both, and one step puts them back.
        const auto before = document.layout();
        QVERIFY(document.place(keys[2], keys[1]));
        QCOMPARE(document.cell(keys[2]), 7);
        QCOMPARE(document.cell(keys[1]), -1);
        document.undo();
        QCOMPARE(document.layout(), before);
        // One size at a time.
        document.resize(keys[0], "large");
        QVERIFY(document.large(keys[0]) && !document.ui().contains("sizes"));
        document.resize(keys[0], "huge");
        QCOMPARE(document.size(keys[0]), QString("huge"));
        QVERIFY(!document.large(keys[0]));
        // Nothing is cut at the narrowest width of the properties.
        auto *area = window.preview->findChild<QScrollArea *>("maquette-properties-area");
        for (const auto &part : {MaquettePick{MaquettePick::Family, vcf}, MaquettePick{MaquettePick::Setting, keys[0]},
                                 MaquettePick{MaquettePick::All, {}}}) {
            window.editor->choose(part);
            QTest::qWait(50);
            QVERIFY2(area->widget()->minimumSizeHint().width() <= area->minimumWidth() - 24,
                     qPrintable(part.id + QString::number(area->widget()->minimumSizeHint().width())));
        }
        // The map of the panel places the picked control.
        window.editor->choose({MaquettePick::Setting, keys[4]});
        QTRY_COMPARE(window.preview->findChild<QLabel *>("maquette-title")->text(), document.nameOf(keys[4]));
        auto *map = static_cast<MaquettePalettes::CellMap *>(window.preview->findChild<QWidget *>("maquette-cells"));
        QVERIFY(map);
        const int free = 3 * (map->height() / map->cellHeight) - 1;
        QTest::mouseClick(map, Qt::LeftButton, {}, map->centreOf(free));
        QCOMPARE(document.cell(keys[4]), free);
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-cells-auto"));
        window.preview->findChild<QPushButton *>("maquette-cells-auto")->click();
        QCOMPARE(document.cell(keys[4]), -1);
    }

    // An empty line is inserted, sized and removed around controls that keep their place.
    void emptyLinesOfAPanel()
    {
        const auto vcf = familyOf("DJ VCF");
        Window window;
        auto &document = window.editor->document;
        const auto keys = document.order(vcf);
        auto map = [&] {
            return static_cast<MaquettePalettes::CellMap *>(window.preview->findChild<QWidget *>("maquette-cells"));
        };
        auto sameRow = [&](int a, int b) {
            return document.cell(keys[a]) / 4 == document.cell(keys[b]) / 4;
        };
        window.editor->choose({MaquettePick::Family, vcf});
        QTRY_COMPARE(window.preview->findChild<QLabel *>("maquette-title")->text(), document.titleOf(vcf));
        // The sign between the first two rows.
        QTest::mouseClick(map(), Qt::LeftButton, {}, map()->headerOf({true, 1}, true));
        QCOMPARE(document.cell(keys[0]), 0);
        QCOMPARE(document.cell(keys[4]), 8);
        QVERIFY(sameRow(0, 3));
        QTRY_VERIFY(window.preview->findChild<QWidget *>("maquette-line-size"));
        QCOMPARE(window.preview->findChild<QLabel *>("maquette-line-name")->text(), QString("Ligne 2"));
        auto *bar = static_cast<Mixer::Fader *>(window.preview->findChild<QWidget *>("maquette-line-size"));
        bar->setValueNotify(70);
        QCOMPARE(document.style(vcf)["rowHeights"].toObject(), (QJsonObject{{"1", 70}}));
        auto gridOf = [&] {
            return static_cast<Mixer::Panel *>(window.panel(vcf))->grid;
        };
        QTRY_COMPARE(gridOf()->rowMinimumHeight(1), 70);
        // A line that holds a control is not removed; an empty one takes its size away.
        QVERIFY(!document.removeLine(vcf, {{keys[0], QRect(0, 0, 1, 1)}}, 4, true, 0));
        window.preview->findChild<QPushButton *>("maquette-line-remove")->click();
        QCOMPARE(document.cell(keys[4]), 4);
        QVERIFY(!document.style(vcf).contains("rowHeights"));
        // An empty column widens the panel by one, each control in its row.
        QTRY_COMPARE(map()->rowCount(), 3);
        QTest::mouseClick(map(), Qt::LeftButton, {}, map()->headerOf({false, 1}, true));
        QCOMPARE(document.columns(vcf), 5);
        QCOMPARE(document.cell(keys[1]), 2);
        QCOMPARE(document.cell(keys[4]), 5);
        // Fewer columns: what still fits keeps its row and its column.
        QVERIFY(document.setColumns(vcf, 5, 3));
        QCOMPARE(document.cell(keys[1]), 2);
        QCOMPARE(document.cell(keys[4]), 3);
        QCOMPARE(document.cell(keys[2]), -1);
        QVERIFY(document.flow(vcf));
        QCOMPARE(document.cell(keys[1]), -1);
        // A control dragged in the map leaves its cell empty behind it.
        QTRY_VERIFY(!window.preview->findChild<QPushButton *>("maquette-cells-auto"));
        const auto from = map()->centreOf(0), to = map()->centreOf(3 * 2);
        QTest::mousePress(map(), Qt::LeftButton, {}, from);
        QMouseEvent move(QEvent::MouseMove, to, map()->mapToGlobal(to), Qt::NoButton, Qt::LeftButton, {});
        QApplication::sendEvent(map(), &move);
        QTest::mouseRelease(map(), Qt::LeftButton, {}, to);
        QCOMPARE(document.cell(keys[0]), 6);
        QCOMPARE(document.cell(keys[1]), 1);
        // Controls of different sizes: an exchange that would cover a third one is refused, and nothing moves.
        MaquetteDocument plain(portableModel()["bricks"].toArray(), {"A"});
        const MaquetteDocument::Rects cells{
            {keys[0], QRect(0, 0, 2, 1)}, {keys[1], QRect(2, 0, 1, 1)}, {keys[2], QRect(3, 0, 1, 1)}};
        QVERIFY(!plain.put(vcf, cells, 4, keys[0], 2));
        QVERIFY(plain.layout().isEmpty());
        QVERIFY(plain.put(vcf, cells, 4, keys[0], 5));
        QCOMPARE(plain.cell(keys[2]), 3);
        // No line goes through a control of several cells.
        const auto kept = plain.layout();
        QVERIFY(!plain.insertLine(vcf, cells, 4, false, 1));
        QCOMPARE(plain.layout(), kept);
        QVERIFY(plain.insertLine(vcf, cells, 4, false, 2));
        QCOMPARE(plain.cell(keys[1]), 3);
        // However low its row, a control keeps the room of its texts.
        for (const QString shape :
             {"classic", "drag", "arc", "dots", "needle", "blade", "machined", "halo", "slider", "column"}) {
            Mixer::Look look;
            look.labelSize = 24;
            Mixer::Knob knob("Seuil", {}, .5, {}, Mixer::Knob::styleOf(shape), look);
            knob.setRowHeight(8);
            const int height = static_cast<QWidget &>(knob).sizeHint().height();
            QVERIFY2(height >= QFontMetrics(look.label(knob.font(), knob.font())).height() + 6, qPrintable(shape));
            if (shape != "blade" && shape != "slider" && shape != "arc" && shape != "drag")
                QVERIFY2(height >= 2 * 24 + 22, qPrintable(shape));
        }
        // A row lower than its controls draws them smaller.
        QVERIFY(document.sizeLine(vcf, true, 0, 62));
        Bench bench(portableGraph(), document.layout());
        Mixer::Surface mixer([] {}, bench.options);
        for (auto *knob : mixer.findChildren<QWidget *>("brick-knob"))
            if (knob->property("brickKey") == keys[1])
                QCOMPARE(knob->sizeHint().height(), 62);
    }

    // A shape chosen on one control stays on it. Sharing it with the whole processing is a separate action.
    void oneControlHasItsOwnShape()
    {
        const auto vcf = familyOf("DJ VCF");
        Window window;
        auto &document = window.editor->document;
        const auto keys = document.order(vcf);
        auto drawn = [&](const QString &key) {
            auto *knob = window.controlOf(key);
            return knob ? int(knob->drawnAs()) : -1;
        };
        const int before = drawn(keys[1]);
        window.editor->choose({MaquettePick::Setting, keys[0]});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-shape-share"));
        shapeButton(*window.preview, "needle")->click();
        QCOMPARE(document.shape(keys[0]), QString("needle"));
        QVERIFY(!document.style(vcf).contains("knob"));
        QTRY_COMPARE(drawn(keys[0]), int(Mixer::Knob::styleOf("needle")));
        QCOMPARE(drawn(keys[1]), before);
        // The processing says that one of its settings stands apart, and can bring it back.
        window.editor->choose({MaquettePick::Family, vcf});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-shape-same-knob"));
        window.preview->findChild<QPushButton *>("maquette-shape-same-knob")->click();
        QVERIFY(document.shape(keys[0]).isEmpty());
        QTRY_COMPARE(drawn(keys[0]), before);
        // Shared on request.
        document.setShape(keys[0], "halo");
        window.editor->choose({MaquettePick::Setting, keys[0]});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-shape-share"));
        window.preview->findChild<QPushButton *>("maquette-shape-share")->click();
        QCOMPARE(document.style(vcf)["knob"].toString(), QString("halo"));
        QVERIFY(document.shape(keys[0]).isEmpty());
        QTRY_COMPARE(drawn(keys[1]), int(Mixer::Knob::styleOf("halo")));
    }

    // Texts written on one or several cells of a table.
    void captionsOnCells()
    {
        const auto vcf = familyOf("DJ VCF");
        Window window;
        auto &document = window.editor->document;
        auto map = [&] {
            return static_cast<MaquettePalettes::CellMap *>(window.preview->findChild<QWidget *>("maquette-cells"));
        };
        window.editor->choose({MaquettePick::Family, vcf});
        QTRY_COMPARE(window.preview->findChild<QLabel *>("maquette-title")->text(), document.titleOf(vcf));
        // Two free cells of the fourth row.
        map()->drawn(QRect(0, 3, 2, 1));
        QCOMPARE(document.captions(vcf).keys(), QStringList{"#1"});
        QCOMPARE(document.table(vcf)["cells"].toObject()["#1"].toInt(), 12);
        QTRY_VERIFY(window.preview->findChild<QLineEdit *>("maquette-caption-text"));
        auto *field = window.preview->findChild<QLineEdit *>("maquette-caption-text");
        field->setText("");
        QTest::keyClicks(field, "Coupure {tranche}");
        QCOMPARE(document.captions(vcf)["#1"].toObject()["text"].toString(), QString("Coupure {tranche}"));
        auto label = [&]() -> QLabel * {
            for (auto *found : window.editor->surface()->findChildren<QLabel *>("brick-caption"))
                if (found->isVisibleTo(window.editor))
                    return found;
            return nullptr;
        };
        QTRY_VERIFY(label() && label()->text().startsWith("Coupure ") && !label()->text().contains('{'));
        auto *grid = static_cast<Mixer::Panel *>(window.panel(vcf))->grid;
        int row = 0, column = 0, rows = 0, columns = 0;
        grid->getItemPosition(grid->indexOf(label()), &row, &column, &rows, &columns);
        QCOMPARE(QRect(column, row, columns, rows), QRect(0, 3, 2, 1));
        // Three cells wide, then on the right.
        window.preview->findChild<QAbstractButton *>("maquette-caption-w-3")->click();
        QCOMPARE(document.captions(vcf)["#1"].toObject()["span"].toArray(), (QJsonArray{3, 1}));
        QTRY_VERIFY(window.preview->findChild<QAbstractButton *>("maquette-caption-right"));
        window.preview->findChild<QAbstractButton *>("maquette-caption-right")->click();
        QTRY_VERIFY(label() && label()->alignment().testFlag(Qt::AlignRight));
        // A table made narrower than its caption cuts it: the maquette can still be saved.
        QVERIFY(document.setColumns(vcf, 4, 2));
        QCOMPARE(document.captions(vcf)["#1"].toObject()["span"].toArray(), (QJsonArray{2, 1}));
        document.undo();
        window.editor->undo();
        window.editor->redo();
        // The table still moves the caption like any other element, and removing it frees its cells.
        map()->moved("#1", 16);
        QCOMPARE(document.table(vcf)["cells"].toObject()["#1"].toInt(), 16);
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-caption-remove"));
        window.preview->findChild<QPushButton *>("maquette-caption-remove")->click();
        QVERIFY(document.captions(vcf).isEmpty());
        QVERIFY(!document.table(vcf)["cells"].toObject().contains("#1"));
        // A page takes captions too.
        window.editor->choose({MaquettePick::Strip, "0"});
        QTRY_VERIFY(window.preview->findChild<QCheckBox *>("maquette-measure--1"));
        window.preview->findChild<QPushButton *>("maquette-caption-add")->click();
        QCOMPARE(document.captions("page:0").size(), 1);
        QTRY_VERIFY(window.editor->surface()->findChild<QWidget *>("mixer-table"));
        QVERIFY(window.editor->surface()->coversControls());
    }

    // Meters and surfaces with two axes are elements of the tables, like the captions.
    void metersAndSurfaces()
    {
        const auto vcf = familyOf("DJ VCF");
        Window window;
        auto *editor = window.editor;
        auto &document = editor->document;
        const auto keys = document.order(vcf);
        editor->choose({MaquettePick::Family, vcf});
        QTRY_COMPARE(window.preview->findChild<QLabel *>("maquette-title")->text(), document.titleOf(vcf));
        window.preview->findChild<QPushButton *>("maquette-meter-add")->click();
        QCOMPARE(document.captions(vcf)["#1"].toObject()["kind"].toString(), QString("meter"));
        // One measure on each deck, after the processing of the panel.
        QTRY_COMPARE(editor->surface()->pointMeters.size(), 4);
        for (const auto &added : editor->surface()->pointMeters)
            QCOMPARE(added.size(), 1);
        StereoProbe::Frame frame{};
        frame.levels[0] = .5;
        frame.peak = 1;
        editor->surface()->feedPoint(1, frame);
        QCOMPARE(editor->surface()->pointMeters[1][0]->left(), .5);
        QCOMPARE(editor->surface()->pointMeters[1][0]->clipCount(), 1);
        QCOMPARE(editor->surface()->pointMeters[0][0]->left(), 0.);
        // A spectrum at the same moment shares the measure.
        const auto ops = portableGraph()["lanes"][0]["ops"].toArray();
        int at = -1;
        for (int i = 0; i < ops.size(); ++i)
            if (ops[i]["family"] == vcf)
                at = i;
        QVERIFY(document.setProbes({{"s0", {Mixer::pointId(portableGraph()["lanes"][0].toObject(), at), "end"}}}));
        editor->undo();
        editor->redo();
        QTRY_VERIFY(editor->surface()->pointScope[0]);
        QCOMPARE(editor->surface()->pointScope.size(), 4);
        QTRY_VERIFY(window.preview->findChild<QAbstractButton *>("maquette-meter-needle"));
        window.preview->findChild<QAbstractButton *>("maquette-meter-needle")->click();
        QTRY_COMPARE(int(editor->surface()->pointMeters[0][0]->drawnAs()), int(Mixer::Meter::Needle));
        // The same cells can hold a surface: its axes are controls of the panel at first.
        window.preview->findChild<QAbstractButton *>("maquette-element-pad")->click();
        const auto pad = [&]() -> Mixer::Pad * {
            for (auto *found : bricks<Mixer::Pad>(editor->surface(), "brick-pad"))
                if (found->isVisibleTo(editor))
                    return found;
            return nullptr;
        };
        QTRY_VERIFY(pad() && pad()->axis(0) && pad()->axis(1));
        QCOMPARE(document.captions(vcf)["#1"].toObject()["x"].toString(), keys[0]);
        QTRY_VERIFY(window.preview->findChild<QComboBox *>("maquette-pad-y"));
        auto *axis = window.preview->findChild<QComboBox *>("maquette-pad-y");
        axis->setCurrentIndex(axis->findData("mix.volume"));
        emit axis->activated(axis->currentIndex());
        QTRY_VERIFY(pad() && pad()->axis(1) && pad()->axis(1)->objectName() == "brick-fader");
        QVERIFY(editor->surface()->coversControls());
        // A frozen setting leaves its axis without control, the other one still turns.
        document.freeze({keys[0]}, true);
        editor->undo();
        editor->redo();
        QTRY_VERIFY(pad() && !pad()->axis(0) && pad()->axis(1));
        // On a page, the lane and the moment are chosen.
        editor->choose({MaquettePick::Strip, "1"});
        QTRY_VERIFY(window.preview->findChild<QCheckBox *>("maquette-measure--1"));
        window.preview->findChild<QPushButton *>("maquette-meter-add")->click();
        QCOMPARE(document.captions("page:0")["#1"].toObject()["lane"].toString(), QString("s1"));
        QTRY_COMPARE(editor->surface()->laneMeters[1].size(), 1);
        QTRY_VERIFY(window.preview->findChild<QComboBox *>("maquette-element-lane"));
        auto *lanes = window.preview->findChild<QComboBox *>("maquette-element-lane");
        lanes->setCurrentIndex(lanes->findData("o0"));
        emit lanes->activated(lanes->currentIndex());
        QTRY_COMPARE(editor->surface()->laneMeters[4].size(), 1);
        QTRY_VERIFY(window.preview->findChild<QAbstractButton *>("maquette-meter-numeric"));
        window.preview->findChild<QAbstractButton *>("maquette-meter-numeric")->click();
        QTRY_COMPARE(int(editor->surface()->laneMeters[4][0]->drawnAs()), int(Mixer::Meter::Numeric));
        QCOMPARE(document.captions("page:0")["#1"].toObject()["shape"].toString(), QString("numeric"));
        QTRY_VERIFY(window.preview->findChild<QAbstractButton *>("maquette-meter-peak"));
        window.preview->findChild<QAbstractButton *>("maquette-meter-peak")->click();
        QTRY_COMPARE(int(editor->surface()->laneMeters[4][0]->drawnAs()), int(Mixer::Meter::Peak));
        auto *peaks = editor->surface()->laneMeters[4][0];
        QCOMPARE(peaks->samplePeak(), -1.);
        QCOMPARE(peaks->estimatedPeak(), -1.);
        frame.peak = .9;
        frame.truePeak = 1.15;
        editor->surface()->feed(4, frame);
        QCOMPARE(peaks->samplePeak(), .9);
        QCOMPARE(peaks->estimatedPeak(), 1.15);
        QCOMPARE(peaks->clipCount(), 0); // inter-sample estimate does not count as a sample clip
        frame.peak = 1.1;
        frame.truePeak = -1;
        editor->surface()->feed(4, frame);
        QCOMPARE(peaks->samplePeak(), 1.1);
        QCOMPARE(peaks->estimatedPeak(), -1.);
        QCOMPARE(peaks->clipCount(), 1);
        editor->surface()->resetMeters();
        QCOMPARE(peaks->samplePeak(), -1.);
        QCOMPARE(peaks->estimatedPeak(), -1.);
        QCOMPARE(peaks->clipCount(), 0);
        QCOMPARE(document.captions("page:0")["#1"].toObject()["shape"].toString(), QString("peak"));
        QTRY_VERIFY(window.preview->findChild<QAbstractButton *>("maquette-meter-signal"));
        window.preview->findChild<QAbstractButton *>("maquette-meter-signal")->click();
        QTRY_COMPARE(int(editor->surface()->laneMeters[4][0]->drawnAs()), int(Mixer::Meter::Signal));
        QCOMPARE(document.captions("page:0")["#1"].toObject()["shape"].toString(), QString("signal"));
        auto *signal = editor->surface()->laneMeters[4][0];
        const QStringList unavailable{"—", "—", "—", "—"};
        QCOMPARE(signal->signalReadings(), unavailable);
        frame.rms = .5;
        frame.offset = .125;
        frame.correlation = -.75;
        frame.invalid = 0;
        editor->surface()->feed(4, frame);
        QCOMPARE(signal->signalReadings(), (QStringList{"−6.0", "12.50", "−0.75", "Non"}));
        frame.channels = 4;
        frame.rms = 0;
        frame.offset = 0;
        frame.correlation = -2;
        frame.invalid = 1;
        editor->surface()->feed(4, frame);
        QCOMPARE(signal->signalReadings(), (QStringList{"−∞", "0.00", "—", "Oui"}));
        editor->surface()->resetMeters();
        QCOMPARE(signal->signalReadings(), unavailable);
        QTRY_VERIFY(window.preview->findChild<QAbstractButton *>("maquette-meter-clip"));
        window.preview->findChild<QAbstractButton *>("maquette-meter-clip")->click();
        QTRY_COMPARE(int(editor->surface()->laneMeters[4][0]->drawnAs()), int(Mixer::Meter::Clip));
        QCOMPARE(document.captions("page:0")["#1"].toObject()["shape"].toString(), QString("clip"));
        auto *clip = editor->surface()->laneMeters[4][0];
        frame.channels = 2;
        frame.peak = .9;
        frame.truePeak = 1.2;
        editor->surface()->feed(4, frame);
        QCOMPARE(clip->clipCount(), 0);
        const auto dark = clip->grab().toImage();
        frame.peak = 1;
        editor->surface()->feed(4, frame);
        QCOMPARE(clip->clipCount(), 1);
        QVERIFY(clip->grab().toImage() != dark);
        frame.peak = .1;
        editor->surface()->feed(4, frame);
        QCOMPARE(clip->clipCount(), 1);
        QTest::mouseClick(clip, Qt::LeftButton, {}, clip->rect().center());
        QCOMPARE(clip->clipCount(), 0);
        QCOMPARE(clip->grab().toImage(), dark);
    }

    // The surface moves the controls, and follows them.
    void surfaceTurnsTwoControls()
    {
        const auto graph = portableGraph();
        const auto vcf = familyOf("DJ VCF");
        MaquetteDocument plain(portableModel()["bricks"].toArray(), {"A"});
        const auto keys = plain.order(vcf);
        Bench bench(
            graph,
            QJsonObject{
                {"interface",
                 QJsonObject{{"dsp",
                              QJsonObject{{vcf,
                                           QJsonObject{{"elements",
                                                        QJsonObject{{"#1",
                                                                     QJsonObject{{"kind", "pad"},
                                                                                 {"x", keys[0]},
                                                                                 {"y", "mix.volume"},
                                                                                 {"span", QJsonArray{2, 2}}}}}}}}}}}}});
        Mixer::Surface mixer([] {}, bench.options);
        QVERIFY(mixer.coversControls());
        const auto pads = bricks<Mixer::Pad>(&mixer, "brick-pad");
        QCOMPARE(pads.size(), 4);
        auto *pad = pads[0];
        pad->resize(200, 200);
        auto *x = pad->axis(0), *y = pad->axis(1);
        QVERIFY(x && y);
        const auto unit = [](Mixer::ValueControl *control) {
            return control->range().toUnit(control->value());
        };
        const double startX = unit(x), startY = unit(y);
        QTest::mousePress(pad, Qt::LeftButton, {}, pad->pointOf(.25, .75).toPoint());
        QVERIFY(std::abs(unit(x) - .25) < .01 && std::abs(unit(y) - .75) < .01);
        // Shift: ten times finer, from the point.
        const auto from = pad->pointOf(.25, .75);
        for (const double step : {0., .5}) {
            QMouseEvent move(QEvent::MouseMove, from + QPointF(step * (pad->pointOf(1, 0) - pad->pointOf(0, 0)).x(), 0),
                             QPointF(), Qt::NoButton, Qt::LeftButton, Qt::ShiftModifier);
            QApplication::sendEvent(pad, &move);
        }
        QVERIFY(std::abs(unit(x) - .30) < .012);
        QTest::keyClick(pad, Qt::Key_Up);
        QVERIFY(unit(y) > .75);
        QTest::mouseDClick(pad, Qt::LeftButton, {}, pad->pointOf(.5, .5).toPoint());
        QVERIFY(std::abs(unit(x) - startX) < 1e-6 && std::abs(unit(y) - startY) < 1e-6);
        // A meter keeps its drawing in a cell of any shape.
        for (const auto shape : {Mixer::Meter::Bars, Mixer::Meter::Leds, Mixer::Meter::Needle, Mixer::Meter::Numeric,
                                 Mixer::Meter::Peak, Mixer::Meter::Signal, Mixer::Meter::Clip})
            for (const QSize size : {QSize(18, 90), QSize(24, 24), QSize(300, 40), QSize(80, 160)}) {
                Mixer::Meter meter({}, shape);
                meter.resize(size);
                StereoProbe::Frame frame{};
                frame.levels[0] = .5;
                frame.levels[1] = .25;
                frame.peak = .5;
                frame.truePeak = .6;
                meter.feed(frame);
                QVERIFY(!meter.grab().isNull());
                frame.channels = 4;
                frame.levels[0] = frame.levels[1] = 0;
                frame.levels[2] = .625;
                frame.levels[3] = .25;
                frame.peak = .625;
                frame.truePeak = -1;
                meter.feed(frame);
                if (shape == Mixer::Meter::Peak) {
                    QCOMPARE(meter.samplePeak(), .625);
                    QCOMPARE(meter.estimatedPeak(), -1.);
                } else if (shape != Mixer::Meter::Signal && shape != Mixer::Meter::Clip) {
                    QCOMPARE(meter.channelCount(), 4);
                    QCOMPARE(meter.channelLevel(2), .625);
                    QCOMPARE(meter.channelLevel(3), .25);
                }
                QVERIFY(!meter.grab().isNull());
            }
    }

    void instanceAtelierSendsExposureThroughApi()
    {
        QFile file(DESKTOP_FIXTURES "/vst3-model.json");
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto model = QJsonDocument::fromJson(file.readAll()).object();
        const auto lane = model["portable"]["lanes"].toArray().at(0);
        const auto op = lane["ops"].toArray().at(0);
        const auto control = op["controls"].toArray().at(0).toObject();
        const auto id = op["id"].toString();
        const auto parameter = control["control"].toString();
        const QJsonObject target{{"instanceId", id}, {"parameterId", parameter}};
        auto candidate = control;
        candidate.insert("instanceId", id);
        candidate.insert("parameterId", parameter);
        candidate.insert("value", op["args"][parameter]);
        const auto key = Mixer::valueKey(lane["id"].toString(), 0, parameter);
        const auto identity
            = QString::fromUtf8(QJsonDocument(QJsonArray{id, parameter}).toJson(QJsonDocument::Compact));
        Window window([&](QJsonObject &value) {
            value = model;
            value["circuit"] = true;
            value["parameterSlots"] = QJsonArray{QJsonObject{{"key", key}, {"identity", identity}}};
            value["publicInterface"] = QJsonObject{{"status", "defined"},
                                                   {"exposureMode", "automatic"},
                                                   {"parameters", QJsonArray{}},
                                                   {"availableParameters", QJsonArray{candidate}}};
            auto saved = value["maquette"].toObject();
            saved["layout"] = QJsonObject{{"interface",
                                           QJsonObject{{"presentationMode", "explicit"},
                                                       {"pages", QJsonObject{{"0", QJsonObject{{"columns", 4}}}}}}}};
            value["maquette"] = saved;
        });
        QVERIFY(window.editor);
        auto *tree = window.preview->findChild<QTreeWidget *>("maquette-instance-parameters");
        QVERIFY(tree);
        QCOMPARE(tree->topLevelItemCount(), 1);
        auto *row = tree->topLevelItem(0)->child(0);
        QVERIFY(row);
        tree->setCurrentItem(row);
        auto *add = window.preview->findChild<QPushButton *>("maquette-instance-widget-add");
        QVERIFY(add && add->isEnabled());
        add->click();
        const auto layout = window.editor->document.layout();
        QCOMPARE(layout["interface"]["pages"]["0"]["elements"]["#1"]["target"].toObject(), target);
        QVERIFY(window.editor->document.dirty());
        QTRY_COMPARE(tree->topLevelItem(0)->child(0)->text(3), QString("1"));
        auto *expose = window.preview->findChild<QPushButton *>("maquette-public-interface-save");
        // Even an unchanged automatic selection can be frozen explicitly.
        QVERIFY(expose && expose->isEnabled());
        tree->topLevelItem(0)->child(0)->setCheckState(4, Qt::Checked);
        // A layout-only event must not discard the user's pending override.
        const QJsonObject automatic{{"status", "defined"}, {"exposureMode", "automatic"}, {"parameters", QJsonArray{}}};
        window.editor->instances->setHostInterface(automatic);
        QCOMPARE(tree->topLevelItem(0)->child(0)->checkState(4), Qt::Checked);
        QVERIFY(expose->isEnabled());
        expose->click();
        QCOMPARE(window.action, MixerPreview::ModelAction::PublicInterface);
        QCOMPARE(QJsonArray::fromVariantList(window.body.value("parameters").toList()), QJsonArray{target});
        // The API selection is independent of the graphic binding.
        QCOMPARE(window.editor->document.layout(), layout);
        const auto revision = QString(64, 'b');
        const QJsonObject publicInterface{{"status", "defined"},
                                          {"availableParameters", QJsonArray{candidate}},
                                          {"parameters", QJsonArray{QJsonObject{{"targets", QJsonArray{target}}}}}};
        const QJsonObject changed{{"id", model["id"]}, {"revision", revision}, {"publicInterface", publicInterface}};
        window.answer({changed.toVariantMap(), {}, {}});
        auto *associate = window.preview->findChild<QPushButton *>("associate-mixer-layout");
        QVERIFY(!associate->isEnabled());
        window.preview->applyModelChange(
            QJsonObject{{"id", model["id"]}, {"maquette", QJsonObject{{"revision", revision}}}, {"circuit", changed}});
        QVERIFY(associate->isEnabled());
        QCOMPARE(window.editor->document.layout(), layout);
        window.preview->findChild<QPushButton *>("associate-mixer-layout")->click();
        QCOMPARE(window.action, MixerPreview::ModelAction::Save);
        QCOMPARE(window.body.value("revision").toString(), revision);
        QCOMPARE(QJsonObject::fromVariantMap(window.body.value("layout").toMap()), layout);
    }

    // The explicit atelier binds two copies of one definition by instance identity,
    // reusing the existing primary and not exposing any implicit control.
    void instancePresentationUsesIndependentBindings()
    {
        const auto graph = portableGraph();
        const auto family = familyOf("DJ VCF");
        MaquetteDocument plain(portableModel()["bricks"].toArray(), {"A", "B"});
        const auto parameter = plain.order(family).first().section('.', -1);
        QJsonArray targets, bindings;
        QStringList keys;
        for (int lane = 0; lane < 2; ++lane) {
            const int index = opOf(graph, lane, family);
            QVERIFY(index >= 0);
            const auto operation = graph["lanes"].toArray().at(lane)["ops"].toArray().at(index);
            const auto instanceId = operation["id"].toString();
            QVERIFY(!instanceId.isEmpty());
            const QJsonObject target{{"instanceId", instanceId}, {"parameterId", parameter}};
            const auto key = Mixer::valueKey(laneId(graph, lane), index, parameter);
            keys << key;
            targets.append(target);
            bindings.append(QJsonObject{
                {"key", key},
                {"identity",
                 QString::fromUtf8(QJsonDocument(QJsonArray{instanceId, parameter}).toJson(QJsonDocument::Compact))}});
        }
        QVERIFY(targets.at(0) != targets.at(1));
        const QJsonObject controls{
            {"#1", QJsonObject{{"kind", "control"}, {"render", "knob"}, {"target", targets.at(0)}, {"label", "A"}}},
            {"#2", QJsonObject{{"kind", "control"}, {"render", "knob"}, {"target", targets.at(1)}, {"label", "B"}}}};
        const QJsonObject page{{"columns", 2}, {"cells", QJsonObject{{"#1", 0}, {"#2", 1}}}, {"elements", controls}};
        const QJsonObject visual{{"presentationMode", "explicit"}, {"pages", QJsonObject{{"0", page}}}};
        Bench bench(graph, QJsonObject{{"interface", visual}});
        bench.options.parameterSlots = bindings;
        Mixer::Surface mixer([] {}, bench.options);
        mixer.show();
        QVERIFY(mixer.coversControls());
        const auto views = bricks<Mixer::Knob>(&mixer, "brick-linked-knob");
        QCOMPARE(views.size(), 2);
        const auto before = bench.store.bind(keys.at(1))->load();
        auto *first = views.at(0);
        if (first->accessibleName() != "A")
            first = views.at(1);
        QCOMPARE(first->accessibleName(), QString("A"));
        first->setValueNotify(first->range().fromUnit(.25));
        QCOMPARE(bench.store.bind(keys.at(1))->load(), before);
        auto *primary = control<Mixer::ValueControl>(&mixer, 0, keys.at(0));
        QVERIFY(primary && !primary->isVisible());
        QCOMPARE(primary->value(), first->value());
        QCOMPARE(std::count_if(mixer.controlBindings().cbegin(), mixer.controlBindings().cend(),
                               [&](const Mixer::Binding &binding) { return binding.key == keys.at(0); }),
                 1);
    }

    // A freely placed knob/fader is only a view of the existing control, not a second DSP binding.
    void linkedControlUsesOriginalParameter()
    {
        const auto graph = portableGraph();
        const auto family = familyOf("DJ VCF");
        MaquetteDocument plain(portableModel()["bricks"].toArray(), {"A"});
        const auto param = plain.order(family).first();
        const auto opIndex = opOf(graph, 0, family);
        const auto op = graph["lanes"].toArray().at(0)["ops"].toArray().at(opIndex).toObject();
        const QJsonObject element{{"kind", "control"}, {"render", "fader"}, {"shape", "marker"},
                                  {"lane", "s0"},      {"op", op["id"]},    {"control", param}};
        auto knob = element;
        knob["render"] = "knob";
        knob["shape"] = "center";
        const QJsonObject active{{"kind", "control"}, {"render", "switch"}, {"shape", "power"},
                                 {"lane", "s0"},      {"op", op["id"]},     {"control", family + ".active"}};
        const QJsonObject page{{"columns", 8},
                               {"cells", QJsonObject{{"#1", 0}, {"#2", 1}, {"#3", 2}}},
                               {"elements", QJsonObject{{"#1", element}, {"#2", knob}, {"#3", active}}}};
        const QJsonObject ui{{"pages", QJsonObject{{"0", page}}}};
        Bench bench(graph, QJsonObject{{"interface", ui}});
        int edits = 0;
        Mixer::Surface mixer([&] { ++edits; }, bench.options);
        QVERIFY(mixer.coversControls());
        const auto key = Mixer::valueKey(laneId(graph, 0), opIndex, param.section('.', -1));
        auto *original = control<Mixer::ValueControl>(&mixer, 0, key);
        const auto views = bricks<Mixer::Fader>(&mixer, "brick-linked-fader");
        const auto knobs = bricks<Mixer::Knob>(&mixer, "brick-linked-knob");
        QCOMPARE(views.size(), 1);
        QCOMPARE(knobs.size(), 1);
        QVERIFY(original);
        auto *view = views.first();
        const auto first = original->range().fromUnit(.25);
        view->setValueNotify(first);
        QCOMPARE(original->value(), first);
        QCOMPARE(knobs.first()->value(), first);
        QCOMPARE(edits, 1);
        const auto second = original->range().fromUnit(.75);
        original->setValueNotify(second);
        QCOMPARE(view->value(), second);
        QCOMPARE(knobs.first()->value(), second);
        QCOMPARE(edits, 2);
        knobs.first()->setValueNotify(first);
        QCOMPARE(original->value(), first);
        QCOMPARE(view->value(), first);
        QCOMPARE(edits, 3);
        const auto bypass = Mixer::valueKey(laneId(graph, 0), opIndex, "@bypass");
        auto *primarySwitch = control<Mixer::Switch>(&mixer, 0, bypass);
        const auto switches = bricks<Mixer::Switch>(&mixer, "brick-linked-switch");
        QCOMPARE(switches.size(), 1);
        QVERIFY(primarySwitch);
        auto *linkedSwitch = switches.first();
        // The reference DJ VCF starts bypassed; both views must reflect that state.
        QCOMPARE(bench.store.bind(bypass)->load(), 1.f);
        QVERIFY(!primarySwitch->isChecked() && !linkedSwitch->isChecked());
        linkedSwitch->click();
        QCOMPARE(bench.store.bind(bypass)->load(), 0.f);
        QVERIFY(primarySwitch->isChecked() && linkedSwitch->isChecked());
        QCOMPARE(edits, 4);
        const auto &bindings = mixer.controlBindings();
        QCOMPARE(std::count_if(bindings.cbegin(), bindings.cend(),
                               [&](const Mixer::Binding &one) { return one.key == bypass; }),
                 1);
        const auto binding = std::find_if(bindings.cbegin(), bindings.cend(),
                                          [&](const Mixer::Binding &one) { return one.key == bypass; });
        binding->apply(0.);
        QVERIFY(!primarySwitch->isChecked() && !linkedSwitch->isChecked());
        QCOMPARE(bench.store.bind(bypass)->load(), 1.f);
        QCOMPARE(edits, 5);
        // An external value refresh must also update the view without writing or another notification.
        bench.store.bind(bypass)->store(0.f);
        binding->refresh();
        QVERIFY(primarySwitch->isChecked() && linkedSwitch->isChecked());
        QCOMPARE(bench.store.bind(bypass)->load(), 0.f);
        QCOMPARE(edits, 5);
        mixer.findChildren<QPushButton *>("reset-strip").first()->click();
        QVERIFY(!primarySwitch->isChecked() && !linkedSwitch->isChecked());
        QCOMPARE(bench.store.bind(bypass)->load(), 1.f);
        QCOMPARE(edits, 6);
        Window window;
        auto *editor = window.editor;
        editor->choose({MaquettePick::Strip, "0"});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-linked-switch-add"));
        auto *add = window.preview->findChild<QPushButton *>("maquette-linked-switch-add");
        QVERIFY(add->isEnabled());
        add->click();
        QCOMPARE(editor->document.captions("page:0")["#1"].toObject()["render"].toString(), QString("switch"));
        QTRY_VERIFY(window.preview->findChild<QComboBox *>("maquette-linked-target"));
        auto *target = window.preview->findChild<QComboBox *>("maquette-linked-target");
        const int chosen = target->findData(op["id"].toString() + ":" + family + ".active");
        QVERIFY(chosen >= 0);
        target->setCurrentIndex(chosen);
        emit target->activated(chosen);
        QCOMPARE(editor->document.captions("page:0")["#1"].toObject()["control"].toString(), family + ".active");
        if (const auto path = qEnvironmentVariable("MIXER_LINKED_GRAB"); !path.isEmpty()) {
            mixer.resize(1600, 900);
            mixer.show();
            QVERIFY(QTest::qWaitForWindowExposed(&mixer));
            QVERIFY(mixer.grab().save(path));
        }
    }

    // A page keeps its captions when its last lane leaves, and stays valid when its table goes back to its lanes.
    void captionsOutliveTheLanes()
    {
        Window window;
        auto *editor = window.editor;
        auto &document = editor->document;
        editor->choose({MaquettePick::Strip, "0"});
        QTRY_VERIFY(window.preview->findChild<QCheckBox *>("maquette-measure--1"));
        QVERIFY(document.setColumns("page:0", 6, 8));
        editor->undo();
        editor->redo();
        QTRY_COMPARE(static_cast<MaquettePalettes::CellMap *>(window.preview->findChild<QWidget *>("maquette-cells"))
                         ->columnCount(),
                     8);
        static_cast<MaquettePalettes::CellMap *>(window.preview->findChild<QWidget *>("maquette-cells"))
            ->drawn(QRect(0, 1, 8, 1));
        QCOMPARE(document.captions("page:0")["#1"].toObject()["span"].toArray(), (QJsonArray{8, 1}));
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-cells-auto"));
        window.preview->findChild<QPushButton *>("maquette-cells-auto")->click();
        QCOMPARE(document.captions("page:0")["#1"].toObject()["span"].toArray(), (QJsonArray{6, 1}));
        QVERIFY(document.addTab());
        for (const char *key : {"s0", "s1", "s2", "s3", "o0", "o1"})
            document.editBlock(key, "tab", 1);
        editor->undo();
        editor->redo();
        QTRY_VERIFY(editor->surface()->blocksOf(0).isEmpty());
        QCOMPARE(editor->surface()->findChildren<QLabel *>("brick-caption").size(), 1);
        QVERIFY(editor->surface()->tabWidget()->isTabVisible(0));
    }

    // The moments measured are chosen lane by lane; the end of the lane is the standard.
    void measuresArePlaced()
    {
        const auto eq = familyOf("DJ EQ 4");
        Window window;
        auto *editor = window.editor;
        auto &document = editor->document;
        const auto ops = portableGraph()["lanes"][0]["ops"].toArray();
        int at = -1;
        for (int i = 0; i < ops.size(); ++i)
            if (ops[i]["family"] == eq)
                at = i;
        editor->choose({MaquettePick::Strip, "0"});
        const auto name = QString("maquette-measure-%1").arg(at);
        QTRY_VERIFY(window.preview->findChild<QCheckBox *>(name));
        QVERIFY(window.preview->findChild<QCheckBox *>("maquette-measure--1")->isChecked());
        window.preview->findChild<QCheckBox *>(name)->click();
        QCOMPARE(document.probes("s0"),
                 (QStringList{"end", Mixer::pointId(portableGraph()["lanes"][0].toObject(), at)}));
        QTRY_COMPARE(editor->surface()->pointScope.size(), 1);
        QVERIFY(editor->surface()->scope[0]);
        // The end can be left out.
        QTRY_VERIFY(window.preview->findChild<QCheckBox *>("maquette-measure--1"));
        window.preview->findChild<QCheckBox *>("maquette-measure--1")->click();
        QTRY_VERIFY(!editor->surface()->scope[0]);
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-measure-all"));
        window.preview->findChild<QPushButton *>("maquette-measure-all")->click();
        QTRY_COMPARE(editor->surface()->pointScope.size(), 4);
        // Ranked like the compiled model: lanes, then operations.
        for (auto *scope : editor->surface()->pointScope)
            QVERIFY(scope);
        editor->surface()->feedPoint(3, {});
        editor->surface()->feed(0, {});
        // Too many measures are refused.
        QStringList many;
        for (int i = 0; i < 33; ++i)
            many << "op:" + QString::number(i);
        QVERIFY(!document.setProbes({{"s0", many}}));
    }

    // One moment too many, for a spectrum as for a meter: nothing changes and the editor says why.
    void tooManyMeasuresAreExplained()
    {
        const auto eq = familyOf("DJ EQ 4"), vcf = familyOf("DJ VCF");
        Window window([&](QJsonObject &model) {
            auto graph = model["portable"].toObject();
            auto lanes = graph["lanes"].toArray();
            auto lane = lanes[0].toObject();
            auto ops = lane["ops"].toArray();
            auto step = ops[opOf(portableGraph(), 0, eq)].toObject();
            for (int i = 0; i < 33; ++i) {
                step["id"] = "limit-" + QString::number(i);
                ops.append(step);
            }
            lane["ops"] = ops;
            lanes[0] = lane;
            graph["lanes"] = lanes;
            model["portable"] = graph;
        });
        auto *editor = window.editor;
        auto &document = editor->document;
        QString said;
        editor->message = [&](const QString &text) {
            said = text;
        };
        const int first = int(portableGraph()["lanes"][0]["ops"].toArray().size());
        QStringList points;
        for (int i = 0; i < 32; ++i)
            points << "op:limit-" + QString::number(i);
        QVERIFY(document.setProbes({{"s0", points}}));
        const auto kept = document.layout();
        editor->choose({MaquettePick::Strip, "0"});
        const auto name = QString("maquette-measure-%1").arg(first + 32);
        QTRY_VERIFY(window.preview->findChild<QCheckBox *>(name));
        window.preview->findChild<QCheckBox *>(name)->click();
        QVERIFY(said.contains("32"));
        QCOMPARE(document.layout(), kept);
        said.clear();
        editor->choose({MaquettePick::Family, vcf});
        QTRY_COMPARE(window.preview->findChild<QLabel *>("maquette-title")->text(), document.titleOf(vcf));
        window.preview->findChild<QPushButton *>("maquette-meter-add")->click();
        QVERIFY(said.contains("32"));
        QCOMPARE(document.layout(), kept);
    }

    // MIDI and OSC in the base of the maquette: one message and one address per control, changed, exported, imported.
    // A source that is an audio file has its player at the head of its strip, still in the editor.
    void playerOfAnAudioFile()
    {
        auto graph = portableModel()["portable"].toObject();
        auto lanes = graph["lanes"].toArray();
        auto lane = lanes.at(0).toObject();
        lane["inputs"] = QJsonArray();
        lane["file"] = QJsonObject{{"loop", true}};
        lanes[0] = lane;
        graph["lanes"] = lanes;
        Mixer::Options options;
        options.graph = graph;
        options.eqContract = portableModel()["portableEq"].toObject();
        Mixer::Surface surface([] {}, options);
        QCOMPARE(surface.files.keys(), QList<int>{0});
        auto *player = surface.files.value(0);
        QVERIFY(player->loops());
        QVERIFY(!player->findChild<QPushButton *>("file-play")->isEnabled());
        player->setFile("/musique/essai.wav");
        player->setEngine(true);
        player->at(65, 130, true);
        QVERIFY(player->findChild<QPushButton *>("file-play")->isEnabled());
        QCOMPARE(player->findChild<QLabel *>("file-time")->text(), QString("1:05 / 2:10"));
        QCOMPARE(player->findChild<QSlider *>("file-place")->value(), 500);
        // The keys and a drag ask for one position; the moves told by the engine ask for none.
        QList<double> sought;
        player->sought = [&](double seconds) {
            sought << seconds;
        };
        auto *place = player->findChild<QSlider *>("file-place");
        player->at(13, 130, true);
        QVERIFY(sought.isEmpty());
        QTest::keyClick(place, Qt::Key_Right);
        QCOMPARE(sought, QList<double>{14.3});
        place->setSliderDown(true);
        place->setValue(500);
        place->setValue(700);
        place->setSliderDown(false);
        QCOMPARE(sought, (QList<double>{14.3, 91}));
        // A file that cannot be read says so beside its name.
        player->fail("Fichier illisible");
        QVERIFY(!player->findChild<QLabel *>("file-error")->isHidden());
        // A position observation does not acknowledge the failed command.
        player->at(0, 130, false);
        QVERIFY(!player->findChild<QLabel *>("file-error")->isHidden());
        player->setFile("/musique/essai.wav");
        player->at(0, 130, false);
        QVERIFY(player->findChild<QLabel *>("file-error")->isHidden());
        player->setEngine(false);
        QVERIFY(!player->findChild<QPushButton *>("file-play")->isEnabled());
    }
    void explicitFilePlayersReuseTransport()
    {
        auto graph = portableGraph();
        auto lanes = graph["lanes"].toArray();
        auto lane = lanes.at(0).toObject();
        lane["inputs"] = QJsonArray();
        lane["file"] = QJsonObject{{"loop", true}};
        const auto laneId = lane["id"].toString();
        const auto sourceOp = lane["sourceId"].toString() + "#file";
        auto ops = lane["ops"].toArray();
        ops.append(QJsonObject{{"kind", "laneFile"}, {"id", "reader"}, {"args", QJsonObject{{"loop", 0}}}});
        lane["ops"] = ops;
        lanes[0] = lane;
        graph["lanes"] = lanes;
        const QJsonObject elements{
            {"#1", QJsonObject{{"kind", "file-player"}, {"laneId", laneId}, {"opId", sourceOp}}},
            {"#2", QJsonObject{{"kind", "file-player"}, {"laneId", laneId}, {"opId", "reader"}}}};
        const QJsonObject page{{"columns", 2}, {"cells", QJsonObject{{"#1", 0}, {"#2", 1}}}, {"elements", elements}};
        Mixer::Options options;
        options.graph = graph;
        options.eqContract = portableModel()["portableEq"].toObject();
        options.layout = QJsonObject{
            {"interface", QJsonObject{{"presentationMode", "explicit"}, {"pages", QJsonObject{{"0", page}}}}}};
        Mixer::Surface surface([] {}, options);
        surface.show();
        QSet<QString> readers;
        for (auto *child : surface.findChildren<QWidget *>())
            if (auto *player = dynamic_cast<FilePlayer *>(child)) {
                QVERIFY(player->isVisibleTo(&surface));
                QVERIFY(player->findChild<QPushButton *>("file-choose"));
                readers.insert(player->property("fileOpId").toString());
            }
        QCOMPARE(readers, (QSet<QString>{sourceOp, "reader"}));
        QVERIFY(surface.files.value(0)->isVisibleTo(&surface));
    }
    void controllersOfTheBase()
    {
        Window window;
        auto *editor = window.editor;
        auto &document = editor->document;
        auto panel = [&] {
            return editor->surface()->controlPanel();
        };
        QVERIFY(panel());
        QVERIFY(document.control().isEmpty());
        auto *tabs = editor->surface()->tabWidget();
        tabs->setCurrentIndex(editor->surface()->configurationTab() + 1);
        QCOMPARE(tabs->tabText(tabs->currentIndex()), QString("MIDI / OSC"));
        QVERIFY(tabs->currentWidget()->isAncestorOf(panel()));
        panel()->findChild<QCheckBox *>("control-midi")->click();
        panel()->findChild<QCheckBox *>("control-osc")->click();
        QCOMPARE(document.control()["engines"].toArray(), (QJsonArray{"midi", "osc"}));
        // Seen as a MIDI device: only with MIDI, and kept by the maquette only when it is on.
        auto device = [&] {
            return panel()->findChild<QCheckBox *>("control-device");
        };
        QVERIFY(!device()->isHidden() && !document.control().contains("device"));
        device()->click();
        QVERIFY(document.control()["device"].toBool());
        device()->click();
        QVERIFY(!document.control().contains("device"));
        const auto &map = panel()->controls();
        QVERIFY(map.bindings().size() > 100);
        // Every control of the surface has its message and its own address.
        QSet<QString> messages, addresses;
        for (const auto &one : map.bindings()) {
            const auto link = map.at(one.name);
            QVERIFY2(!link.midi.empty(), qPrintable(one.name));
            messages << link.midi.text();
            addresses << link.osc;
            QVERIFY2(Mixer::ControlMap::address(link.osc), qPrintable(link.osc));
        }
        QCOMPARE(messages.size(), map.bindings().size());
        QCOMPARE(addresses.size(), map.bindings().size());
        const auto volume = map.bindings().first();
        QCOMPARE(volume.control, QString("volume"));
        QCOMPARE(map.at(volume.name).midi.text(), QString("CC 7 · canal 1"));
        QCOMPARE(volume.audio(0), 0.f);
        QVERIFY(volume.audio(.25) < volume.audio(.75));

        // One control moved to another message: only the difference is saved.
        auto *table = panel()->findChild<QTreeWidget *>("control-table");
        table->setCurrentItem(table->topLevelItem(0));
        panel()->findChild<QSpinBox *>("control-number")->setValue(74);
        auto *path = panel()->findChild<QLineEdit *>("control-path");
        path->setText("/é");
        emit path->editingFinished();
        QCOMPARE(path->text(), map.at(volume.name).osc);
        path->setText("/platine/1");
        emit path->editingFinished();
        const auto rows = document.control()["map"].toObject();
        QCOMPARE(rows.keys(), QStringList{volume.name});
        QCOMPARE(rows[volume.name]["midi"]["number"].toInt(), 74);
        QCOMPARE(rows[volume.name]["osc"].toString(), QString("/platine/1"));

        // The exported map comes back, changed elsewhere or not. A wrong line changes nothing.
        const auto file = map.file("Essai");
        panel()->findChild<QPushButton *>("control-automatic")->click();
        QVERIFY(!document.control().contains("map"));
        panel()->load(file);
        QCOMPARE(document.control()["map"].toObject(), rows);
        auto edited = QJsonDocument::fromJson(file).object();
        auto lines = edited["controls"].toArray();
        auto second = lines[1].toObject();
        second["midi"] = QJsonObject{{"type", "cc"}, {"channel", 17}, {"number", 1}, {"mode", "absolute"}};
        lines[1] = second;
        edited["controls"] = lines;
        panel()->load(QJsonDocument(edited).toJson());
        QCOMPARE(document.control()["map"].toObject(), rows);
        QVERIFY(panel()->findChild<QLabel *>("control-note")->text().contains("n’a pas changé"));
        second["midi"] = QJsonValue::Null;
        lines[1] = second;
        lines.append(QJsonObject{{"id", "parti:volume"}, {"osc", "/a"}});
        edited["controls"] = lines;
        panel()->load(QJsonDocument(edited).toJson());
        QCOMPARE(document.control()["map"].toObject().size(), 2);
        QVERIFY(panel()->findChild<QLabel *>("control-note")->text().contains("1 absents"));

        // An undo gives the panel its former map back.
        const auto now = document.control();
        editor->undo();
        QVERIFY(document.control() != now);
        QTRY_COMPARE(panel()->state()["map"].toObject(), document.control()["map"].toObject());
        QVERIFY(editor->surface()->coversControls());
    }

    // Ports saved by the first version of the panel.
    void savedPortsKeepTheirName()
    {
        const Mixer::ControlPanel panel({},
                                        {{"inputs", QJsonArray{"Xone:K3\tXone:K3", "Interface\tEntrée 1"}},
                                         {"outputs", QJsonArray{"TimoxVasio (2)"}}},
                                        "Essai", false);
        QCOMPARE(panel.state()["inputs"].toArray(), (QJsonArray{"Xone:K3", "Interface Entrée 1"}));
        QCOMPARE(panel.state()["outputs"].toArray(), (QJsonArray{"TimoxVasio (2)"}));
    }

    // OSC between the console and SuperCollider.
    void engineMessages()
    {
        const auto bytes = ScEngine::encode("/mx/set", {12, .5f, QString("Xone:K3"), true});
        QCOMPARE(bytes.size() % 4, 0);
        QByteArray path;
        QVariantList read;
        QVERIFY(ScEngine::decode(bytes, path, read));
        QCOMPARE(path, QByteArray("/mx/set"));
        QCOMPARE(read, (QVariantList{12, .5f, QString("Xone:K3"), 1}));
        read.clear();
        QVERIFY(!ScEngine::decode(bytes.left(bytes.size() - 6), path, read));
        QVERIFY(!ScEngine::decode("bruit", path, read));
    }

    // One tab per lane, as the engine proposes it, and the settings of the base in a tab of their own.
    void oneTabPerLane()
    {
        const QJsonObject proposal{{"interface",
                                    QJsonObject{{"tabs", QJsonArray{"Entrée", "Platine 1", "Platine 2", "Sortie"}},
                                                {"dsp", QJsonObject{{"input", QJsonObject{{"tab", 1}}}}},
                                                {"blocks",
                                                 QJsonObject{{"s0", QJsonObject{{"tab", 2}}},
                                                             {"s1", QJsonObject{{"tab", 3}}},
                                                             {"s2", QJsonObject{{"tab", 3}}},
                                                             {"s3", QJsonObject{{"tab", 3}}},
                                                             {"o0", QJsonObject{{"tab", 4}}},
                                                             {"o1", QJsonObject{{"tab", 4}}}}}}}};
        Window window([&](QJsonObject &model) { model["proposal"] = proposal; });
        auto *editor = window.editor;
        auto &document = editor->document;
        editor->choose({MaquettePick::All, {}});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-by-lane"));
        window.preview->findChild<QPushButton *>("maquette-by-lane")->click();
        QTRY_VERIFY(!editor->surface()->tabWidget()->isTabVisible(0));
        auto *surface = editor->surface();
        QCOMPARE(surface->blocksOf(2).size(), 1);
        QCOMPARE(surface->tabWidget()->tabText(surface->configurationTab()), QString("Configuration"));
        QVERIFY(surface->coversControls());
        // The only strip of its tab is not folded.
        QCOMPARE(document.blockTab("s0"), 2);
        editor->choose({MaquettePick::Strip, "0"});
        QTRY_COMPARE(editor->surface()->tabWidget()->currentIndex(), 2);
        // A renamed strip renames its tab.
        const auto old = document.stripName(0);
        QCOMPARE(old, QString("Platine 1"));
        document.renameStrip(0, "Kick");
        QCOMPARE(document.tabs()[1], QString("Kick"));
        // Cut to the length of a tab, its name stays one that can be saved, and still follows.
        document.renameStrip(0, QString(23, 'A') + " gauche");
        QCOMPARE(document.tabs()[1], QString(23, 'A'));
        document.renameStrip(0, QString(23, 'A') + QString::fromUcs4(U"\U0001F3A7"));
        QCOMPARE(document.tabs()[1], QString(23, 'A'));
        document.renameStrip(0, "Kick");
        QCOMPARE(document.tabs()[1], QString("Kick"));
        // A removed tab gives its lanes back to Mixeur, and the others keep theirs.
        document.removeTab(1);
        QCOMPARE(document.blockTab("s0"), 0);
        QCOMPARE(document.blockTab("s1"), 2);
        editor->undo();
        editor->redo();
        QTRY_VERIFY(editor->surface()->tabWidget()->isTabVisible(0));
        // Back to a single page.
        editor->choose({MaquettePick::All, {}});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-one-page"));
        window.preview->findChild<QPushButton *>("maquette-one-page")->click();
        QVERIFY(document.tabs().isEmpty());
        QCOMPARE(document.stripName(0), QString("Kick"));
    }

    // The two panels on the left stay where the hand left them.
    void editingKeepsThePlaceInTheProperties()
    {
        const auto vcf = familyOf("DJ VCF");
        Window window;
        auto *area = window.preview->findChild<QScrollArea *>("maquette-properties-area");
        auto *tree = window.editor->findChild<QTreeWidget *>("maquette-structure");
        window.editor->choose({MaquettePick::Family, vcf});
        QTRY_COMPARE(window.preview->findChild<QLabel *>("maquette-title")->text(),
                     window.editor->document.titleOf(vcf));
        QTest::qWait(50);
        auto *bar = area->verticalScrollBar();
        QVERIFY(bar->maximum() > 400);
        bar->setValue(400);
        auto *before = area->widget();
        window.preview->findChild<QToolButton *>("maquette-label-below")->click();
        QTRY_VERIFY(area->widget() != before);
        QTest::qWait(50);
        QCOMPARE(bar->value(), 400);
        // The button that had the keyboard has it again.
        auto *columns = window.preview->findChild<QPushButton *>("maquette-columns-3");
        window.preview->activateWindow();
        columns->setFocus();
        const int offset = bar->value();
        before = area->widget();
        QTest::keyClick(columns, Qt::Key_Space);
        QTRY_VERIFY(area->widget() != before);
        QTest::qWait(50);
        QCOMPARE(QApplication::focusWidget() ? QApplication::focusWidget()->objectName() : QString(),
                 QString("maquette-columns-3"));
        QCOMPARE(bar->value(), offset);
        // From the panel to one of its controls: the table stays under the mouse.
        auto map = [&] {
            return static_cast<MaquettePalettes::CellMap *>(area->widget()->findChild<QWidget *>("maquette-cells"));
        };
        bar->setValue(map()->mapTo(area->widget(), QPoint()).y() - 100);
        const int top = map()->mapTo(area->viewport(), QPoint()).y();
        QTest::mouseClick(map(), Qt::LeftButton, {}, map()->centreOf(1));
        QTRY_COMPARE(window.editor->picked().kind, MaquettePick::Setting);
        QTRY_VERIFY(area->widget()->findChild<QWidget *>("maquette-up"));
        QTest::qWait(50);
        QCOMPARE(map()->mapTo(area->viewport(), QPoint()).y(), top);
        // The structure keeps its offset and what was closed in it.
        window.preview->resize(1600, 420);
        QTest::qWait(50);
        tree->topLevelItem(1)->setExpanded(false);
        tree->verticalScrollBar()->setValue(3);
        const int scrolled = tree->verticalScrollBar()->value();
        window.editor->document.freeze({window.editor->document.order(vcf)[5]}, true);
        window.editor->undo();
        QTest::qWait(50);
        QVERIFY(!tree->topLevelItem(1)->isExpanded());
        QCOMPARE(tree->verticalScrollBar()->value(), scrolled);
    }

    // A band has its title, its color and its place; its title may repeat with variables.
    void bandsAreParts()
    {
        const auto eq = familyOf("DJ EQ 4");
        Window window(splitFirstStrip);
        auto *editor = window.editor;
        auto &document = editor->document;
        auto band = [&](int index) -> QGroupBox * {
            for (auto *box : editor->surface()->findChildren<QGroupBox *>("mixer-band"))
                if (box->property("blockKey") == QString("s0.b%1").arg(index))
                    return box;
            return nullptr;
        };
        QCOMPARE(band(0)->title(), QString("Platine 1 · Bande 1"));
        document.renameStrip(0, "Kick {n}/{total}");
        editor->undo();
        editor->redo();
        QTRY_COMPARE(band(1)->title(), QString("Kick 1/4 · Bande 2"));
        // Its title on the surface, its row in the structure.
        QTest::mouseClick(editor->marks(), Qt::LeftButton, {},
                          editor->marks()->mapFromGlobal(band(1)->mapToGlobal(QPoint(band(1)->width() / 2, 6))));
        QCOMPARE(editor->picked(), (MaquettePick{MaquettePick::Block, "s0.b1"}));
        QCOMPARE(editor->marks()->marked().size(), 1);
        QTRY_VERIFY(window.preview->findChild<QToolButton *>("maquette-variable-tranche"));
        QVERIFY(rowOf(editor, {MaquettePick::Block, "s0.b1"}));
        QVERIFY(rowOf(editor, {MaquettePick::Block, "o0"}));
        window.preview->findChild<QToolButton *>("maquette-variable-n")->click();
        window.preview->findChild<QToolButton *>("maquette-variable-tranche")->click();
        QCOMPARE(document.block("s0.b1")["label"].toString(), QString("{n}{tranche}"));
        window.preview->findChild<QPushButton *>("maquette-band-title-all")->click();
        QTRY_COMPARE(band(0)->title(), QString("1Kick 1/4"));
        QCOMPARE(band(1)->title(), QString("2Kick 1/4"));
        // The title of a repeated processing names its band instead of a number.
        document.editStyle(eq, "label", "EQ {bande}");
        document.rename(eq + ".mxVar0", "G {bande} {inconnu}");
        editor->undo();
        editor->redo();
        QTest::qWait(50);
        QCOMPARE(band(1)->findChild<QLabel *>("brick-panel-title")->text(), QString("EQ Bande 2"));
        for (auto *knob : band(1)->findChildren<QWidget *>("brick-knob"))
            if (knob->property("brickKey") == eq + ".mxVar0")
                QCOMPARE(knob->accessibleName(), QString("G Bande 2 {inconnu}"));
        // The equalizer of an output, drawn outside a panel, names itself too.
        document.rename("output.eq.eqLow", "{traitement} G");
        document.rename("band.level", "{traitement} {n}");
        editor->undo();
        editor->redo();
        QTest::qWait(50);
        for (auto *fader : band(1)->findChildren<QWidget *>("brick-fader"))
            QCOMPARE(fader->accessibleName(), QString("Bandes et paires 2"));
        QStringList named;
        for (auto *widget : editor->surface()->findChildren<QWidget *>())
            if (widget->accessibleName().endsWith(" G"))
                named << widget->accessibleName();
        QVERIFY(named.contains("Égaliseur G"));
        // A name that contains a brace is not read as a variable.
        QCOMPARE((Mixer::Naming{"{bande}", "x", {}, 1, 1}.expand("{tranche}", {})), QString("{bande}"));
        QVERIFY(editor->surface()->coversControls());
    }

    // Existing branch columns share one cell; the parent and its controls stay outside the selector.
    void branchViewSelector()
    {
        const auto vcf = familyOf("DJ VCF");
        Window window([&](QJsonObject &model) {
            splitFirstStrip(model);
            auto graph = model["portable"].toObject();
            auto lanes = graph["lanes"].toArray();
            auto lane = lanes.at(0).toObject();
            auto ops = lane["ops"].toArray();
            auto filter = ops.at(opOf(graph, 0, vcf)).toObject();
            filter["bus"] = 2;
            ops[opOf(graph, 0, vcf)] = filter;
            lane["ops"] = ops;
            lanes[0] = lane;
            graph["lanes"] = lanes;
            model["portable"] = graph;
        });
        auto *editor = window.editor;
        editor->choose({MaquettePick::Strip, "0"});
        editor->choose({MaquettePick::All, {}});
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-selector"));
        const int before = editor->surface()->pageBlocksOf(0).size();
        QTimer::singleShot(0, window.preview.get(), [&] {
            auto *dialog = window.preview->findChild<QDialog *>("maquette-selector-dialog");
            QVERIFY(dialog);
            auto *list = dialog->findChild<QListWidget *>("maquette-selector-members");
            QVERIFY(list);
            for (int i = 0; i < list->count(); ++i)
                if (list->item(i)->data(Qt::UserRole).toString().startsWith("s0.b"))
                    list->item(i)->setCheckState(Qt::Checked);
            dialog->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
        });
        QTest::mouseClick(window.preview->findChild<QPushButton *>("maquette-selector"), Qt::LeftButton);
        QTRY_VERIFY(editor->surface()->findChild<QStackedWidget *>("mixer-view-stack"));
        auto *surface = editor->surface();
        QCOMPARE(editor->document.selector(0), (QStringList{"s0.b0", "s0.b1"}));
        QCOMPARE(surface->pageBlocksOf(0).size(), before - 1);
        auto *stack = surface->findChild<QStackedWidget *>("mixer-view-stack");
        auto *choice = surface->findChild<QTabBar *>("mixer-view-choice");
        QCOMPARE(stack->count(), 2);
        auto *first = stack->widget(0);
        auto *second = stack->widget(1);
        QGroupBox *common = nullptr;
        for (auto *box : surface->blocksOf(0))
            if (box->property("blockKey") == "s0")
                common = box;
        QVERIFY(common && common->isVisibleTo(surface));
        QVERIFY(!stack->isAncestorOf(common));
        QVERIFY(surface->coversControls());
        const auto layout = editor->document.layout();
        int edited = 0;
        surface->valuesEdited = [&edited](const QStringList &) {
            ++edited;
        };
        QTest::mouseClick(editor->marks(), Qt::LeftButton, {},
                          editor->marks()->mapFromGlobal(choice->mapToGlobal(choice->tabRect(1).center())));
        QCOMPARE(stack->currentWidget(), second);
        QVERIFY(common->isVisibleTo(surface));
        QCOMPARE(stack->widget(0), first);
        choice->setFocus();
        QTest::keyClick(choice, Qt::Key_Left);
        QCOMPARE(stack->currentWidget(), first);
        // Selecting a processing or setting located exclusively in a hidden view must reveal its column.
        const MaquettePick family{MaquettePick::Family, vcf};
        QVERIFY(!editor->marks()->shows(family));
        editor->choose(family);
        QCOMPARE(stack->currentWidget(), second);
        QVERIFY(editor->marks()->shows(family));
        choice->setCurrentIndex(0);
        const MaquettePick setting{MaquettePick::Setting, vcf + ".mxVar0"};
        QVERIFY(!editor->marks()->shows(setting));
        editor->choose(setting);
        QCOMPARE(stack->currentWidget(), second);
        QVERIFY(editor->marks()->shows(setting));
        QCOMPARE(editor->document.layout(), layout);
        QCOMPARE(edited, 0);
        QVERIFY(!window.reply);
        editor->undo();
        QTRY_VERIFY(!editor->surface()->findChild<QStackedWidget *>("mixer-view-stack"));
        QCOMPARE(editor->surface()->pageBlocksOf(0).size(), before);
    }

    // Strips, bands and outputs of a page in a table of several rows.
    void blocksOfAPage()
    {
        Window window(splitFirstStrip);
        auto *editor = window.editor;
        auto &document = editor->document;
        editor->choose({MaquettePick::Strip, "0"});
        QTRY_VERIFY(window.preview->findChild<QWidget *>("maquette-band-1"));
        auto map = [&] {
            return static_cast<MaquettePalettes::CellMap *>(window.preview->findChild<QWidget *>("maquette-cells"));
        };
        // Two bands, four strips, two outputs on one row; the picked strip goes below its bands.
        QTest::mouseClick(map(), Qt::LeftButton, {}, map()->centreOf(8));
        QCOMPARE(document.table("page:0")["cells"].toObject()["s0"].toInt(), 8);
        QTRY_VERIFY(editor->surface()->findChild<QWidget *>("mixer-table"));
        auto cell = [&](const QString &key) {
            auto *grid = static_cast<QGridLayout *>(editor->surface()->findChild<QWidget *>("mixer-table")->layout());
            for (auto *box : editor->surface()->blocksOf(0))
                if (box->property("blockKey") == key) {
                    int row = 0, column = 0, rows = 0, columns = 0;
                    grid->getItemPosition(grid->indexOf(box), &row, &column, &rows, &columns);
                    return QRect(column, row, columns, rows);
                }
            return QRect();
        };
        QCOMPARE(cell("s0"), QRect(0, 1, 1, 1));
        QCOMPARE(cell("s0.b1"), QRect(1, 0, 1, 1));
        QVERIFY(editor->surface()->coversControls());
        // The strip takes the width of its two bands.
        QTRY_VERIFY(window.preview->findChild<QPushButton *>("maquette-span-w-2"));
        window.preview->findChild<QPushButton *>("maquette-span-w-2")->click();
        QTRY_COMPARE(cell("s0"), QRect(0, 1, 2, 1));
        // A folded strip keeps its cell, and a drop exchanges two blocks.
        QCOMPARE(editor->surface()->findChildren<QWidget *>("folded-strip").size(), 3);
        QVERIFY(editor->marks()->accepts({MaquettePick::Block, "s0.b0"}, {MaquettePick::Block, "s0.b1"}));
        editor->marks()->dropped({MaquettePick::Block, "s0.b0"}, {MaquettePick::Block, "s0.b1"});
        QTRY_COMPARE(cell("s0.b0"), QRect(1, 0, 1, 1));
        // A drop without room is explained, on the surface as in the table.
        QString said;
        editor->message = [&](const QString &text) {
            said = text;
        };
        const auto kept = document.layout();
        editor->marks()->dropped({MaquettePick::Strip, "0"}, {MaquettePick::Strip, "2"});
        QCOMPARE(document.layout(), kept);
        QVERIFY(!said.isEmpty());
        // The tables follow their tabs when one is removed.
        document.addTab();
        document.addTab();
        document.sizeLine("page:2", true, 0, 90);
        document.removeTab(0);
        QCOMPARE(document.table("page:1")["rowHeights"].toObject()["0"].toInt(), 90);
        QVERIFY(document.flow("page:0"));
        QVERIFY(!document.ui()["pages"].toObject().contains("0"));
    }

    // More blocks than a table has columns: they wrap, and can be moved.
    void crowdedPage()
    {
        Window window([](QJsonObject &model) {
            auto graph = model["portable"].toObject();
            auto lanes = graph["lanes"].toArray();
            for (int i = 0; i < 26; ++i) {
                auto lane = lanes.at(0).toObject();
                lane["id"] = QString("lane-more-%1").arg(i);
                lanes.insert(0, lane);
            }
            graph["lanes"] = lanes;
            model["portable"] = graph;
        });
        QVERIFY(window.editor->surface()->blocksOf(0).size() > 24);
        auto *map = static_cast<MaquettePalettes::CellMap *>(
            window.preview->findChild<QWidget *>("maquette-properties-area")->findChild<QWidget *>("maquette-cells"));
        QCOMPARE(map->rowCount(), 3);
        map->moved("s0", 2 * 24);
        QCOMPARE(window.editor->document.table("page:0")["columns"].toInt(), 24);
        QTRY_VERIFY(window.editor->surface()->findChild<QWidget *>("mixer-table"));
    }

    // Homonyms are told apart in the lists, and may be named by their identifier in the portable.
    void homonymsAndIdentifiers()
    {
        const auto vcf = familyOf("DJ VCF");
        Window window;
        auto &document = window.editor->document;
        const auto keys = document.order(vcf);
        document.rename(keys[0], "Seuil");
        document.rename(keys[1], "Seuil");
        QCOMPARE(document.listName(keys[0]), QString("Seuil · mxVar0"));
        QCOMPARE(document.listName(keys[2]), document.param(keys[2])->name);
        document.editStyle(vcf, "names", "id");
        QCOMPARE(document.nameOf(keys[2]), QString("mxVar2"));
        QCOMPARE(document.nameOf(keys[0]), QString("Seuil"));
        // The name of the engine is then a choice like another.
        document.rename(keys[2], document.param(keys[2])->name);
        QCOMPARE(document.label(keys[2]), document.param(keys[2])->name);
        Bench bench(portableGraph(), document.layout());
        Mixer::Surface mixer([] {}, bench.options);
        for (auto *knob : mixer.findChildren<QWidget *>("brick-knob"))
            if (knob->property("brickKey") == keys[3])
                QCOMPARE(knob->accessibleName(), QString("mxVar3"));
    }

    // Every shape of fader and of switch covers the settings and follows the hand.
    void faderAndSwitchShapes()
    {
        const auto graph = portableGraph();
        for (const QString shape : {"console", "fill", "bars", "hslim", "hled", "hconsole", "hblade"}) {
            const auto style = Mixer::Fader::styleOf(shape);
            QVERIFY(style != Mixer::Fader::Classic);
            Bench bench(graph, {{"interface", QJsonObject{{"fader", shape}}}});
            Mixer::Surface mixer([] {}, bench.options);
            QVERIFY2(mixer.coversControls(), qPrintable(shape));
            for (const int labels : {0, 24}) {
                Mixer::Look look;
                look.labelSize = labels;
                Mixer::Scale scale;
                scale.min = -60;
                scale.max = 6;
                scale.unit = "dB";
                Mixer::Fader fader("Volume", scale, -20, {}, style, look);
                auto &widget = static_cast<QWidget &>(fader);
                widget.resize(widget.sizeHint());
                const bool flat = Mixer::Fader::liesDown(style);
                // A click near the end of the travel takes the fader there.
                QTest::mouseClick(&widget, Qt::LeftButton, {},
                                  flat ? QPoint(widget.width() - 4, widget.height() * 3 / 4)
                                       : QPoint(widget.width() / 2, 4));
                QVERIFY2(fader.value() > 0, qPrintable(shape));
                QVERIFY(!widget.grab().isNull());
            }
        }
        for (const QString shape : {"lamp", "segments", "key", "rocker", "power"}) {
            Bench bench(graph, {{"interface", QJsonObject{{"switch", shape}}}});
            Mixer::Surface mixer([] {}, bench.options);
            QVERIFY2(mixer.coversControls(), qPrintable(shape));
            Mixer::Look look;
            look.toggle = Mixer::Switch::styleOf(shape);
            QVERIFY(look.toggle);
            // Named after its states, then after its setting: the drawing says whether it is on.
            for (const QString off : {"Contourné", "Actif"}) {
                Mixer::Switch toggle("État", "Actif", off, false, {}, look);
                toggle.resize(static_cast<QWidget &>(toggle).sizeHint());
                const auto before = toggle.grab().toImage();
                QTest::mouseClick(&toggle, Qt::LeftButton);
                QVERIFY(toggle.isChecked());
                QVERIFY2(toggle.grab().toImage() != before, qPrintable(shape));
            }
        }
    }

    // Shapes validated on December 25, 2026: every one covers the settings, follows the hand and keeps its texts
    // apart.
    void readableShapes()
    {
        const auto graph = portableGraph();
        const auto vcf = familyOf("DJ VCF");
        for (const QString shape : {"blade", "machined", "halo", "slider", "column"}) {
            const auto style = Mixer::Knob::styleOf(shape);
            QVERIFY(style != Mixer::Knob::Classic);
            MaquetteDocument document(portableModel()["bricks"].toArray(), {"A", "B", "C", "D"});
            document.editUi([&](QJsonObject &ui) { ui["knob"] = shape; });
            const auto keys = document.order(vcf);
            document.resize(keys[0], "large");
            document.resize(keys[1], "wide");
            document.resize(keys[2], "huge");
            Bench bench(graph, document.layout());
            Mixer::Surface mixer([] {}, bench.options);
            QVERIFY2(mixer.coversControls(), qPrintable(shape));
            for (const auto &size : {QSize(1, 1), QSize(2, 1), QSize(2, 2), QSize(3, 3)})
                for (const int labels : {0, 9, 24}) {
                    Mixer::Look look;
                    look.columns = size.width();
                    look.rows = size.height();
                    look.labelSize = labels;
                    Mixer::Scale scale;
                    scale.min = -30;
                    scale.max = 6;
                    scale.unit = "dB";
                    Mixer::Knob knob("Présence", scale, -12, {}, style, look);
                    auto &widget = static_cast<QWidget &>(knob);
                    widget.resize(widget.sizeHint());
                    QCOMPARE(widget.minimumSizeHint(), widget.sizeHint());
                    QVERIFY(widget.height() >= widget.fontMetrics().height() + 12);
                    // Towards the right for the shapes that lie down, upwards for the others.
                    const bool flat = shape == "blade" || shape == "slider";
                    const auto from = widget.rect().center(), to = from + (flat ? QPoint(9, 0) : QPoint(0, -9));
                    QTest::mousePress(&widget, Qt::LeftButton, {}, from);
                    QMouseEvent move(QEvent::MouseMove, to, widget.mapToGlobal(to), Qt::NoButton, Qt::LeftButton, {});
                    QApplication::sendEvent(&widget, &move);
                    QVERIFY2(knob.value() > -12, qPrintable(shape));
                    QVERIFY(!widget.grab().isNull());
                }
        }
    }

    void palettesPaintTheWholeMaquette()
    {
        Window window;
        auto &document = window.editor->document;
        QTRY_VERIFY(window.preview->findChild<QToolButton *>("maquette-harmony-distinct"));
        window.preview->findChild<QToolButton *>("maquette-harmony-distinct")->click();
        const auto &colors = MaquettePalettes::harmonies().last().colors;
        for (qsizetype i = 0; i < document.families().size(); ++i)
            QCOMPARE(document.style(document.families()[i].id)["color"].toString(), colors[i % colors.size()]);
        QTRY_VERIFY(window.preview->findChild<QToolButton *>("maquette-harmony-distinct")->isChecked());
        window.preview->findChild<QToolButton *>("maquette-harmony-theme")->click();
        QVERIFY(document.layout().isEmpty());
        // Every accent offered stays apart from the panels of the portable (WCAG 1.4.11, 3:1).
        auto luminance = [](const QColor &color) {
            auto linear = [](double v) {
                return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4);
            };
            return .2126 * linear(color.redF()) + .7152 * linear(color.greenF()) + .0722 * linear(color.blueF());
        };
        auto offered = MaquettePalettes::shades();
        for (const auto &harmony : MaquettePalettes::harmonies())
            offered += harmony.colors;
        for (const auto &shade : offered)
            QVERIFY2((luminance(QColor(shade)) + .05) / (luminance(QColor("#1b242b")) + .05) >= 3, qPrintable(shade));
    }

    // The surface leaves the editor and comes back with its pick, its drops and its history.
    void surfaceDetachesAndReturns()
    {
        Window window;
        auto *editor = window.editor;
        auto *detach = window.preview->findChild<QPushButton *>("maquette-detach");
        QPointer<QWidget> surface = editor->surface();
        detach->click();
        QVERIFY(editor->isDetached() && editor->tableShown() && detach->isChecked());
        auto *own = surface->window();
        QCOMPARE(own->objectName(), QString("maquette-surface-window"));
        QVERIFY(own->isVisible() && !own->styleSheet().isEmpty());
        const auto vcf = familyOf("DJ VCF");
        editor->choose({MaquettePick::Family, vcf});
        QTRY_COMPARE(editor->marks()->marked().size(), 1);
        QVERIFY(editor->marks()->isVisible());
        // A click on the detached surface picks in the structure of the editor.
        auto *title = [&]() -> QWidget * {
            for (auto *frame : editor->surface()->findChildren<QFrame *>("brick-panel"))
                if (frame->property("portableDsp") == "mix" && frame->isVisible())
                    return frame->findChild<QLabel *>("brick-panel-title");
            return nullptr;
        }();
        QVERIFY(title);
        window.click(title);
        QCOMPARE(editor->picked(), (MaquettePick{MaquettePick::Family, "mix"}));
        editor->document.rename("mix.balance", "Panoramique");
        editor->undo();
        editor->redo();
        QTRY_VERIFY(editor->surface() && !surface);
        QCOMPARE(editor->surface()->window(), own);
        // Closing its window puts it back.
        own->close();
        QTRY_VERIFY(!editor->isDetached());
        QVERIFY(!detach->isChecked() && !editor->tableShown());
        QCOMPARE(editor->surface()->window(), static_cast<QWidget *>(window.preview.get()));
        QVERIFY(editor->surface()->isVisible());
        // The editor closed while detached takes the window with it.
        detach->click();
        QPointer<QWidget> last = editor->surface()->window();
        window.preview.reset();
        QVERIFY(last.isNull());
    }

    // Two windows show the same settings: the event of the engine updates them, without losing what is being typed.
    void githubSettingsFollowTheOtherWindows()
    {
        Window window;
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        window.preview->observeModel(api, "preset-1");
        window.preview->findChild<QAction *>("github-settings")->trigger();
        auto *dialog = window.preview->findChild<QDialog *>("github-dialog");
        auto *repository = dialog->findChild<QLineEdit *>("github-repository");
        auto *branch = dialog->findChild<QLineEdit *>("github-ref");
        auto *state = dialog->findChild<QLabel *>("github-state");
        QVariantMap now{{"revision", 1}, {"tokenSet", true},  {"repository", "timox/SCMixer"},
                        {"ref", "main"}, {"environment", {}}, {"file", "github.json"}};
        window.answer({now, {}, {}});
        auto publish = [&](int revision, const QString &repo, const QString &ref) {
            auto data = now;
            data["id"] = "github";
            data["revision"] = revision;
            data["repository"] = repo;
            data["ref"] = ref;
            emit channel.textReceived(QString::fromUtf8(
                QJsonDocument(QJsonObject{{"type", "github.changed"}, {"data", QJsonObject::fromVariantMap(data)}})
                    .toJson()));
        };
        publish(2, "timox/Essai", "main");
        QCOMPARE(repository->text(), QString("timox/Essai"));
        // An event older than what is shown changes nothing.
        publish(1, "timox/Ancien", "main");
        QCOMPARE(repository->text(), QString("timox/Essai"));
        // A branch being typed is kept, the conflict is said, the untouched repository is not sent back.
        branch->setText("locale");
        publish(3, "timox/Autre", "distante");
        QCOMPARE(branch->text(), QString("locale"));
        QCOMPARE(repository->text(), QString("timox/Autre"));
        QVERIFY(state->text().contains("distante"));
        dialog->findChild<QPushButton *>("github-save")->click();
        QCOMPARE(window.body, (QVariantMap{{"ref", "locale"}}));
        window.answer({{}, "CONNECTION_LOST", "Le moteur est déconnecté."});
        // An engine that restarts counts from the start: its settings are read again and followed.
        emit channel.disconnected();
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QVERIFY(window.action == MixerPreview::ModelAction::Github);
        now["revision"] = 0;
        now["repository"] = "timox/Relance";
        window.answer({now, {}, {}});
        QCOMPARE(repository->text(), QString("timox/Relance"));
        publish(1, "timox/Suite", "main");
        QCOMPARE(repository->text(), QString("timox/Suite"));
    }

    void githubSettingsAreFoundAndSaved()
    {
        Window window;
        auto *entry = window.preview->findChild<QAction *>("github-settings");
        // Reachable before the maquette is saved: the token is a matter of installation.
        QVERIFY(entry && entry->isEnabled());
        entry->trigger();
        QVERIFY(window.action == MixerPreview::ModelAction::Github);
        auto *dialog = window.preview->findChild<QDialog *>("github-dialog");
        QVERIFY(dialog);
        const QVariantMap none{{"tokenSet", false},
                               {"repository", "timox/SCMixer"},
                               {"ref", "main"},
                               {"environment", QStringList{}},
                               {"file", "github.json"}};
        window.answer({none, {}, {}});
        auto *token = dialog->findChild<QLineEdit *>("github-token");
        QCOMPARE(dialog->findChild<QLineEdit *>("github-repository")->text(), QString("timox/SCMixer"));
        QVERIFY(dialog->findChild<QLabel *>("github-state")->text().contains("Aucun jeton"));
        QCOMPARE(token->echoMode(), QLineEdit::Password);
        token->setText("github_pat_essai");
        dialog->findChild<QPushButton *>("github-save")->click();
        QVERIFY(window.action == MixerPreview::ModelAction::GithubSave);
        // Only what was typed is sent.
        QCOMPARE(window.body, (QVariantMap{{"token", "github_pat_essai"}}));
        auto stored = none;
        stored["tokenSet"] = true;
        window.answer({stored, {}, {}});
        // The token never comes back, and an empty field keeps the stored one.
        QVERIFY(token->text().isEmpty());
        dialog->findChild<QPushButton *>("github-save")->click();
        QVERIFY(!window.body.contains("token"));
        window.answer({{}, "VALIDATION", "Branche invalide."});
        // Emptied on purpose, the repository alone goes back to the default one.
        auto *repository = dialog->findChild<QLineEdit *>("github-repository");
        QVERIFY(repository->placeholderText().contains("timox/SCMixer"));
        repository->clear();
        dialog->findChild<QPushButton *>("github-save")->click();
        QCOMPARE(window.body, (QVariantMap{{"repository", ""}}));
        window.answer({{}, "VALIDATION", "Branche invalide."});
        repository->setText(none["repository"].toString());
        QVERIFY(dialog->findChild<QLabel *>("github-state")->text().contains("Branche invalide"));
        // A value of the environment wins: its field is locked, and named.
        dialog->findChild<QPushButton *>("github-save")->click();
        stored["environment"] = QStringList{"SCMIXER_GITHUB_TOKEN"};
        window.answer({stored, {}, {}});
        QVERIFY(!token->isEnabled() && !dialog->findChild<QPushButton *>("github-remove")->isEnabled());
        QVERIFY(dialog->findChild<QLabel *>("github-state")->text().contains("SCMIXER_GITHUB_TOKEN"));
    }

    void settingsTableFreezesWhatItLists()
    {
        Window window;
        auto *editor = window.editor;
        window.preview->findChild<QPushButton *>("maquette-view-settings")->click();
        QVERIFY(editor->tableShown());
        const int total = 153;
        auto *freeze = window.preview->findChild<QPushButton *>("maquette-freeze-listed");
        QVERIFY(freeze->text().contains(QString::number(total)));
        window.preview->findChild<QLineEdit *>("maquette-filter")->setText("lissage");
        QVERIFY(freeze->text().contains(" 4 "));
        freeze->click();
        QCOMPARE(editor->document.list("constants").size(), 4);
        QVERIFY(editor->document.frozen("mix.controlLag"));
        // A single step back, and the names of the catalog are untouched by a renaming.
        editor->undo();
        QVERIFY(editor->document.list("constants").isEmpty());
        window.preview->findChild<QLineEdit *>("maquette-filter")->setText("Point 3");
        QTRY_COMPARE(editor->findChild<QTreeWidget *>("maquette-table")->topLevelItemCount(), 1);
        auto *group = editor->findChild<QTreeWidget *>("maquette-table")->topLevelItem(0);
        QCOMPARE(group->childCount(), 12);
        group->setCheckState(3, Qt::Unchecked);
        QCOMPARE(editor->document.list("constants").size(), 12);
        editor->document.rename("mix.balance", "Panoramique");
        QCOMPARE(editor->document.param("mix.balance")->name, QString("Balance"));
        QCOMPARE(editor->document.nameOf("mix.balance"), QString("Panoramique"));
    }

    // A real click lets the event loop run between the press, which picks, and the release, which acts.
    void aFirstClickActsOnItsRow()
    {
        Window window;
        auto *editor = window.editor;
        window.preview->findChild<QPushButton *>("maquette-view-settings")->click();
        window.preview->findChild<QLineEdit *>("maquette-filter")->setText("lissage");
        auto *table = editor->findChild<QTreeWidget *>("maquette-table");
        auto click = [](QTreeWidget *tree, QTreeWidgetItem *item, int column, int x = -1) {
            auto at = tree->visualRect(tree->indexFromItem(item, column));
            const auto point = x < 0 ? at.center() : QPoint(at.left() + x, at.center().y());
            QTest::mousePress(tree->viewport(), Qt::LeftButton, {}, point);
            QTest::qWait(20);
            QTest::mouseRelease(tree->viewport(), Qt::LeftButton, {}, point);
            QTest::qWait(20);
        };
        QApplication::processEvents();
        click(table, table->topLevelItem(1)->child(0), 2);
        auto *name = table->viewport()->findChild<QLineEdit *>();
        QVERIFY(name);
        name->setText("Douceur");
        QTest::keyClick(name, Qt::Key_Return);
        QTRY_COMPARE(editor->document.nameOf("mix.controlLag"), QString("Douceur"));
        // The box of a row that was not picked yet.
        QTRY_COMPARE(table->topLevelItem(1)->child(0)->text(2), QString("Douceur"));
        const auto input = editor->document.list("constants").size();
        QTest::qWait(20);
        click(table, table->topLevelItem(0)->child(0), 3, 10);
        QTRY_COMPARE(editor->document.list("constants").size(), input + 1);
    }

    // The Mix leaves its lane with all its foot: fader, meter, switches and reset.
    void mixOnAnotherTab()
    {
        Window window;
        auto *editor = window.editor;
        auto &document = editor->document;
        const int strips = document.strips();
        auto feet = [&](int tab) {
            const auto *page = editor->surface()->tabWidget()->widget(tab);
            return page->findChildren<QPushButton *>("reset-strip").size();
        };
        const auto all = feet(0);
        QVERIFY(document.moveTo("mix", 1));
        editor->undo();
        editor->redo();
        QTRY_COMPARE(feet(1), strips);
        QCOMPARE(feet(0), all - strips);
        const auto *page = editor->surface()->tabWidget()->widget(1);
        QCOMPARE(page->findChildren<QWidget *>("brick-fader").size(), strips);
        QVERIFY(editor->surface()->coversControls());
        QCOMPARE(editor->surface()->blocksOf(1).size(), strips);
        // The volume of the outputs too. The equalizer keeps its page.
        QVERIFY(document.moveTo("output.mix", 1));
        QVERIFY(!document.moveTo("output.eq", 1));
        editor->undo();
        editor->redo();
        QTRY_COMPARE(feet(1), all);
        QCOMPARE(feet(0), 0);
        QVERIFY(editor->surface()->coversControls());
        // Without a spectrum nor another processing, the empty column goes; its lane opens where it stands.
        const auto ops = portableGraph()["lanes"][0]["ops"].toArray();
        for (const QJsonValue op : ops)
            if (const auto family = op["family"].toString(); !family.isEmpty())
                document.moveTo(family, 1);
        QVERIFY(document.setProbes({{"s0", QStringList{}}}));
        editor->undo();
        editor->redo();
        QTRY_COMPARE(editor->surface()->blocksOf(0).size(), all - 1);
        QVERIFY(editor->surface()->coversControls());
        editor->surface()->tabWidget()->setCurrentIndex(0);
        editor->choose({MaquettePick::Strip, "0"});
        QTRY_COMPARE(editor->surface()->tabWidget()->currentIndex(), 1);
    }

    void dropsFollowTheRulesOfTheMaquette()
    {
        Window window;
        auto *editor = window.editor;
        const auto vcf = familyOf("DJ VCF");
        auto drop = [&](QWidget *target, const QPoint &at, const MaquettePick &part) {
            QMimeData data;
            data.setData(maquetteMime, part.encode());
            QDragEnterEvent enter(at, Qt::MoveAction, &data, Qt::LeftButton, Qt::NoModifier);
            QApplication::sendEvent(target, &enter);
            QDropEvent event(at, Qt::MoveAction, &data, Qt::LeftButton, Qt::NoModifier);
            QApplication::sendEvent(target, &event);
        };
        // A processing on « + » opens a tab; the output equalizer keeps its page.
        drop(window.preview->findChild<QToolButton *>("maquette-new-tab"), {4, 4}, {MaquettePick::Family, "output.eq"});
        QVERIFY(editor->document.tabs().isEmpty());
        drop(window.preview->findChild<QToolButton *>("maquette-new-tab"), {4, 4}, {MaquettePick::Family, vcf});
        QCOMPARE(editor->document.tab(vcf), 1);
        QTRY_COMPARE(editor->pageName(), editor->document.tabs().first());
        auto *bar = editor->surface()->tabWidget()->tabBar();
        // The equalizer page takes nothing, Mixeur takes it back.
        drop(bar, bar->tabRect(2).center(), {MaquettePick::Family, vcf});
        QCOMPARE(editor->document.tab(vcf), 1);
        drop(bar, bar->tabRect(0).center(), {MaquettePick::Family, vcf});
        QCOMPARE(editor->document.tab(vcf), 0);
        // Master goes to a new tab, then a strip follows it, and one undo brings each of them back. A band stays put.
        const auto start = editor->document.layout();
        QTRY_COMPARE(editor->pageName(), QString("Mixeur"));
        drop(window.preview->findChild<QToolButton *>("maquette-new-tab"), {4, 4}, {MaquettePick::Block, "s0.b0"});
        QCOMPARE(editor->document.layout(), start);
        const int before = editor->document.tabs().size();
        drop(window.preview->findChild<QToolButton *>("maquette-new-tab"), {4, 4}, {MaquettePick::Block, "o0"});
        QCOMPARE(editor->document.tabs().size(), before + 1);
        QCOMPARE(editor->document.blockTab("o0"), before + 1);
        QTRY_COMPARE(editor->surface()->blocksOf(before + 1).size(), 1);
        bar = editor->surface()->tabWidget()->tabBar();
        drop(bar, bar->tabRect(before + 1).center(), {MaquettePick::Strip, "0"});
        QCOMPARE(editor->document.blockTab("s0"), before + 1);
        QTRY_COMPARE(editor->surface()->blocksOf(before + 1).size(), 2);
        QVERIFY(editor->surface()->coversControls());
        editor->undo();
        editor->undo();
        QCOMPARE(editor->document.layout(), start);
        editor->surface()->tabWidget()->setCurrentIndex(0);
        QTRY_COMPARE(editor->pageName(), QString("Mixeur"));
        // A control dropped on another of its panel takes its place; on another panel, nothing happens.
        QTRY_COMPARE(editor->pageName(), QString("Mixeur"));
        const auto order = editor->document.order(vcf);
        QTRY_VERIFY(window.controlOf(order.at(0)) && window.controlOf(order.at(0))->isVisibleTo(editor));
        auto *overlay = editor->marks();
        drop(overlay, window.centre(window.controlOf(order.at(0))), {MaquettePick::Setting, order.at(2)});
        QCOMPARE(editor->document.order(vcf).at(0), order.at(2));
        const auto kept = editor->document.layout();
        QTRY_VERIFY(window.controlOf(order.at(0)));
        drop(overlay, window.centre(window.controlOf(order.at(0))), {MaquettePick::Setting, "mix.balance"});
        QCOMPARE(editor->document.layout(), kept);
    }

    void anotherMaquetteIsReusedForCommonFamilies()
    {
        const auto vcf = familyOf("DJ VCF");
        MaquetteDocument document(portableModel()["bricks"].toArray(), {"A", "B", "C", "D"});
        document.renameStrip(0, "Micro");
        document.freeze({"mix.balance"}, true);
        const auto order = document.order(vcf);
        QJsonObject other{
            {"bricks",
             QJsonArray{portableModel()["bricks"].toArray().at(1),
                        QJsonObject{{"id", "variant.absent"}, {"name", "Absent"}, {"params", QJsonArray{}}}}},
            {"maquette",
             QJsonObject{{"layout",
                          QJsonObject{{"columnLabels", QJsonObject{{"0", "Autre"}}},
                                      {"interface",
                                       QJsonObject{{"knob", "dots"},
                                                   {"tabs", QJsonArray{"Filtres"}},
                                                   {"constants", QJsonArray{order.at(3), "variant.absent.x"}},
                                                   {"large", QJsonArray{order.at(0)}},
                                                   {"labels", QJsonObject{{order.at(0), "Coupure"}}},
                                                   {"dsp",
                                                    QJsonObject{{vcf, QJsonObject{{"tab", 1}}},
                                                                {"variant.absent", QJsonObject{{"tab", 1}}}}}}}}}}}};
        const auto result = document.adopt(other);
        QCOMPARE(result.taken, 1);
        QCOMPARE(result.ignored, 1);
        QCOMPARE(document.tabs(), QStringList{"Filtres"});
        QCOMPARE(document.tab(vcf), 1);
        // It followed the default shape of its maquette, which is not the default here.
        QCOMPARE(document.style(vcf)["knob"].toString(), QString("dots"));
        QCOMPARE(document.nameOf(order.at(0)), QString("Coupure"));
        QVERIFY(document.large(order.at(0)) && document.frozen(order.at(3)));
        // The rest of this maquette is untouched, and one step undoes everything.
        QCOMPARE(document.stripName(0), QString("Micro"));
        QVERIFY(document.frozen("mix.balance"));
        QVERIFY(document.undo());
        QVERIFY(document.tabs().isEmpty() && !document.frozen(order.at(3)));
    }

    void adoptReadsTheModelsOnceAndReportsFailures()
    {
        Window window;
        auto *preview = window.preview.get();
        auto *status = preview->findChild<QLabel *>("mixer-preview-status");
        preview->findChild<QPushButton *>("maquette-adopt")->click();
        QVERIFY(window.action == MixerPreview::ModelAction::Models);
        window.answer({{}, "CONNECTION_LOST", "Le moteur est déconnecté."});
        QVERIFY(status->text().contains("CONNECTION_LOST"));
        const auto self = portableModel()["id"].toString();
        const QVariantList models{QVariantMap{{"id", self}, {"name", "Ce modèle"}},
                                  QVariantMap{{"id", "preset-77"}, {"name", "Deux platines"}}};
        preview->findChild<QPushButton *>("maquette-adopt")->click();
        window.answer({models, {}, {}});
        auto *menu = preview->findChild<QMenu *>("maquette-models");
        QVERIFY(menu);
        QCOMPARE(menu->actions().size(), 1);
        menu->actions().first()->trigger();
        QVERIFY(window.action == MixerPreview::ModelAction::Model);
        QCOMPARE(window.body["id"].toString(), QString("preset-77"));
        auto model = portableModel().toVariantMap();
        model["maquette"] = QVariantMap{{"layoutRevision", ""}};
        window.answer({model, {}, {}});
        QVERIFY(status->text().contains("n’a pas de maquette"));
        QVERIFY(!window.editor->document.dirty());
    }

    void savingKeepsLaterEditsAndClosingAsks()
    {
        Window window;
        auto *preview = window.preview.get();
        auto &document = window.editor->document;
        const auto revision = QString(64, 'a');
        auto confirm = [&](const QJsonObject &layout, const QString &saved) {
            preview->applyModelChange(QJsonObject{
                {"revision", revision},
                {"maquette", QJsonObject{{"revision", revision}, {"layoutRevision", saved}, {"layout", layout}}}});
        };
        document.rename("mix.balance", "Panoramique");
        window.editor->undo();
        window.editor->redo();
        auto *save = preview->findChild<QPushButton *>("associate-mixer-layout");
        save->click();
        const auto sent = QJsonObject::fromVariantMap(window.body["layout"].toMap());
        // Edited while the engine is answering: no conflict with our own save, the edit stays unsaved.
        document.rename("mix.spread", "Largeur");
        window.answer({QVariantMap{{"revision", revision}, {"layoutRevision", QString(64, 'b')}}, {}, {}});
        confirm(sent, QString(64, 'b'));
        QVERIFY(document.dirty());
        QVERIFY(save->isEnabled());
        QCOMPARE(document.nameOf("mix.spread"), QString("Largeur"));
        // The saved maquette is an undo step of its own, even when the same name is typed again.
        document.rename("mix.spread", "Large");
        window.editor->undo();
        QCOMPARE(document.nameOf("mix.spread"), QString("Largeur"));
        // Closing over unsaved edits asks first.
        int asked = 0;
        auto choice = MixerPreview::Leave::Stay;
        preview->confirmLeave = [&] {
            ++asked;
            return choice;
        };
        QVERIFY(!preview->close());
        QVERIFY(preview->isVisible());
        // Save, then the window closes when the engine has confirmed.
        choice = MixerPreview::Leave::Save;
        QVERIFY(!preview->close());
        const auto last = QJsonObject::fromVariantMap(window.body["layout"].toMap());
        window.answer({QVariantMap{{"revision", revision}, {"layoutRevision", QString(64, 'c')}}, {}, {}});
        QVERIFY(preview->isVisible());
        confirm(last, QString(64, 'c'));
        QVERIFY(!preview->isVisible());
        QCOMPARE(asked, 2);
        // A refused save leaves the window open, with its edits.
        preview->show();
        document.rename("mix.spread", "Ouverture");
        QVERIFY(!preview->close());
        window.answer({{}, "VALIDATION", "Refus."});
        QVERIFY(preview->isVisible());
        QVERIFY(document.dirty());
        choice = MixerPreview::Leave::Discard;
        QVERIFY(preview->close());
    }
};
QTEST_MAIN(TestMixerPreview)
#include "tst_mixerpreview.moc"
