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
QJsonArray multiband(double threshold = -24)
{
    QJsonArray effect{2, 0, 1, 250, 4000};
    for (int i = 0; i < 8; ++i) {
        effect.append(1);
        effect.append(0);
    }
    for (int i = 0; i < 3; ++i)
        for (const auto &v : QJsonArray{1, threshold, 1, .25, 10, 100, 1, 0, 0})
            effect.append(v);
    return effect;
}
// The bricks have no moc: find them by object name, never by type alone.
template<class T> QList<T *> bricks(QWidget *root, const QString &name)
{
    QList<T *> list;
    for (auto *widget : root->findChildren<QWidget *>(name))
        list.append(static_cast<T *>(widget));
    return list;
}
QList<Mixer::ValueControl *> values(QWidget *root)
{
    return bricks<Mixer::ValueControl>(root, "brick-knob") + bricks<Mixer::ValueControl>(root, "brick-fader");
}
template<class T> T *control(QWidget *root, int strip, const QString &key)
{
    for (auto *widget : root->findChildren<QWidget *>())
        if (widget->property("mixerStrip").toInt() == strip && widget->property("mixerKey").toString() == key)
            return static_cast<T *>(widget);
    return nullptr;
}
} // namespace

class TestMixerPreview : public QObject
{
    Q_OBJECT
private slots:
    void fixedLayoutAndExport()
    {
        QJsonArray rows;
        for (int i = 0; i < 6; i++)
            rows.append(QJsonArray{0, 0, 0, 0, 0, 1000, 0.707, 0, -2.125, 0, int(i == 2)});
        QJsonObject data{{"first", QJsonArray{9, 11, 13, 15, 3, 1}}, {"strips", rows}};
        QQmlEngine engine;
        const int id = qmlRegisterSingletonType(QUrl::fromLocalFile(DESKTOP_SOURCES "/qml/theme/Theme.qml"),
                                                "Test.Theme", 1, 0, "Theme");
        auto theme = engine.singletonInstance<QObject *>(id);
        QVERIFY(theme);
        QCoreApplication::setApplicationVersion("0.2.34");
        const auto revision = QString(64, 'a'), savedRevision = QString(64, 'b');
        QVariantMap maquette;
        auto backend = [&](auto action, QObject *owner, const QVariantMap &body, ApiClient::Callback reply) {
            if (action == MixerPreview::ModelAction::Save) {
                maquette = body;
                maquette["layoutRevision"] = savedRevision;
                static_cast<MixerPreview *>(owner)->applyModelChange(
                    QJsonObject{{"revision", revision}, {"maquette", QJsonObject::fromVariantMap(maquette)}});
                reply({maquette, {}, {}});
            } else if (action == MixerPreview::ModelAction::Export) {
                auto exported = data.toVariantMap();
                exported["layout"] = maquette["layout"];
                exported["format"] = "scmixer.mixer.v2";
                exported["model"] = body;
                reply({exported, {}, {}});
            }
        };
        const QJsonArray oneStep{QJsonObject{{"label", "Compresseur multibande"}, {"bypass", false}}};
        QJsonArray columns;
        for (const auto first : {9, 11, 13})
            columns.append(QJsonObject{
                {"name", QString("Entrées %1–%2").arg(first).arg(first + 1)}, {"first", first}, {"steps", oneStep}});
        {
            MixerPreview blocked(
                "Circuit",
                QJsonDocument(QJsonObject{{"columns", columns},
                                          {"problems", QJsonArray{"Paire 9–10 · Compresseur multibande indisponible"}}})
                    .toJson(),
                theme, [](auto, auto, auto) { return false; }, QString(64, 'b'), {}, {}, backend);
            const auto strips = blocked.findChildren<QGroupBox *>("circuit-column");
            QCOMPARE(strips.size(), 3);
            QCOMPARE(strips.at(2)->title(), QString("Entrées 13–14"));
            QVERIFY(blocked.compatibilityError().contains("Paire 9–10"));
            QVERIFY(!blocked.findChild<QPushButton *>("associate-mixer-layout")->isEnabled());
        }
        QStringList sheets;
        QJsonArray previewColumns;
        for (const int first : {9, 11, 13, 15})
            previewColumns.append(
                QJsonObject{{"name", QString("Entrées %1–%2").arg(first).arg(first + 1)}, {"first", first}});
        const auto catalog = portableModel()["bricks"].toArray();
        QVERIFY(!catalog.isEmpty());
        const auto fullPreview = [&] {
            return QJsonDocument(QJsonObject{{"columns", previewColumns},
                                             {"profile", data},
                                             {"bricks", catalog},
                                             {"maquette", QJsonObject::fromVariantMap(maquette)}})
                .toJson();
        };
        MixerPreview preview(
            "Nom privé", fullPreview(), theme,
            [&](QString scope, QString stage, QString) {
                sheets << scope + "/" + stage;
                return stage != "mix";
            },
            revision,
            QJsonArray{
                QJsonObject{{"strip", "Master"}, {"stage", "eq"}, {"settings", QJsonObject{{"highFreq", 8000}}}}},
            {}, backend);
        auto constants = preview.findChild<QPlainTextEdit *>();
        QVERIFY(constants && constants->toPlainText().contains("highFreq = 8000"));
        QVERIFY(!preview.styleSheet().contains("@"));
        QVERIFY(preview.styleSheet().contains(theme->property("fontMono").toString()));
        auto menu = preview.findChild<QMenu *>("mixer-dsp-menu");
        QVERIFY(menu && menu->isEnabled());
        for (auto action : menu->actions())
            action->trigger();
        QCOMPARE(sheets,
                 QStringList({"source/input", "lane/scmixer.djeq", "lane/scmixer.djvcf", "source/mix", "output/eq",
                              "output/mix"}));
        // Every frame of the portable opens its DSP sheet through the engine.
        sheets.clear();
        const auto frames = preview.findChildren<QFrame *>("brick-panel");
        auto vcfFrame = std::find_if(frames.cbegin(), frames.cend(),
                                     [](auto *frame) { return frame->property("portableDsp") == "vcf"; });
        QVERIFY(vcfFrame != frames.cend());
        (*vcfFrame)->findChild<QToolButton *>("brick-sheet")->click();
        QCOMPARE(sheets, QStringList{"lane/scmixer.djvcf"});
        preview.show();
        auto boxes = preview.findChildren<QGroupBox *>("mixer-strip");
        QCOMPARE(boxes.size(), 6);
        QCOMPARE(boxes[0]->title(), QString("Platine 1 · 9–10"));
        QCOMPARE(boxes[4]->title(), QString("Master · 3–4"));
        QCOMPARE(boxes[5]->title(), QString("Cue · 1–2"));
        QCOMPARE(preview.findChildren<QWidget *>("brick-meter").size(), 6);
        for (int i = 0; i < 6; i++)
            QCOMPARE(values(boxes[i]).size(), i < 4 ? 8 : 4);
        const auto customize = preview.findChild<QPushButton *>("customize-mixer-layout");
        QVERIFY(customize);
        QTimer::singleShot(0, [&] {
            auto editor = qobject_cast<QDialog *>(QApplication::activeModalWidget());
            QVERIFY(editor);
            auto closeEditor = qScopeGuard([editor] { editor->reject(); });
            auto live = editor->findChild<QScrollArea *>("live-mixer-layout");
            QVERIFY(live && live->widget());
            // Step 1: the editor lists the DSP families of the engine catalog with their parameters.
            for (const auto &family : catalog)
                QVERIFY(editor->findChild<QGroupBox *>("brick-dsp-" + family.toObject()["id"].toString()));
            editor->findChild<QLineEdit *>("caption-presence")->setText("Prés.");
            auto knob = editor->findChild<QComboBox *>("brick-knob-variant");
            knob->setCurrentIndex(knob->findData("arc"));
            editor->findChild<QCheckBox *>("brick-param-eq.body")->setChecked(false);
            auto order = editor->findChild<QListWidget *>("mixer-column-order");
            QVERIFY(order && order->count() == 4);
            order->setCurrentRow(1);
            editor->findChild<QPushButton *>("column-move-left")->click();
            QCOMPARE(order->item(0)->data(Qt::UserRole).toInt(), 1);
            QTRY_VERIFY([&] {
                const auto knobs = bricks<Mixer::Knob>(live->widget(), "brick-knob");
                const bool arc = std::any_of(knobs.begin(), knobs.end(), [](const auto *k) {
                    return k->accessibleName() == "Prés." && k->property("brickStyle").toInt() == Mixer::Knob::Arc;
                });
                return arc && std::none_of(knobs.begin(), knobs.end(), [](const auto *k) {
                           return k->property("mixerKey").toString().endsWith(".body");
                       });
            }());
            closeEditor.dismiss();
            editor->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
        });
        customize->click();
        QVERIFY(preview.findChild<QTextBrowser *>("mixer-notice")->toPlainText().contains("avant le gain"));
        QVERIFY(preview.findChild<QTextBrowser *>("mixer-notice")->toPlainText().contains("eq.body"));
        const auto info = preview.findChild<QTextBrowser *>("mixer-info")->toPlainText();
        QVERIFY(info.contains("Nom privé") && info.contains("timox.github.io") && info.contains("0.2.34"));
        auto surface = preview.findChild<QScrollArea *>()->widget();
        auto *mixer = static_cast<Mixer::Surface *>(surface);
        QVERIFY(mixer->coversControls());
        auto associate = preview.findChild<QPushButton *>("associate-mixer-layout");
        QVERIFY(associate && associate->isEnabled());
        associate->click();
        MixerPreview reopened(
            "Nom privé", fullPreview(), theme, [](auto, auto, auto) { return false; }, revision, {}, {}, backend);
        QVERIFY(!reopened.findChild<QPushButton *>("associate-mixer-layout")->isEnabled());
        const QJsonObject expected{{"interface", QJsonObject{{"knob", "arc"}, {"constants", QJsonArray{"eq.body"}}}},
                                   {"labels", QJsonObject{{"presence", "Prés."}}},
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
            auto vcf = editor->findChild<QComboBox *>("brick-tab-vcf");
            QTRY_COMPARE(vcf->count(), 2);
            vcf->setCurrentIndex(1);
            auto live = editor->findChild<QScrollArea *>("live-mixer-layout");
            QTRY_VERIFY(live->findChild<QWidget *>("mixer-tab-1")
                        && live->findChild<QWidget *>("mixer-tab-1")->findChildren<QFrame *>("brick-panel").size()
                            == 4);
            closeEditor.dismiss();
            editor->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
        });
        customize->click();
        QVERIFY(associate->isEnabled());
        associate->click();
        auto copy = preview.findChild<QAction *>("copy-portable-json");
        QVERIFY(copy && copy->isEnabled());
        copy->trigger();
        const auto copied = QJsonDocument::fromJson(QApplication::clipboard()->text().toUtf8()).object();
        const auto bricks = copied["layout"].toObject()["interface"].toObject();
        QCOMPARE(bricks["tabs"].toArray(), QJsonArray{"Filtre"});
        QCOMPARE(bricks["dsp"].toObject()["vcf"].toObject()["tab"].toInt(), 1);
    }

    void portableMultibandControls()
    {
        Strip strips[3];
        QJsonArray program{QJsonArray{multiband()}};
        QStringList links;
        Mixer::Options options;
        options.inputs = 1;
        options.program = program;
        options.layout = QJsonObject{
            {"interface",
             QJsonObject{{"tabs", QJsonArray{"Compression"}},
                         {"dsp", QJsonObject{{"multiband", QJsonObject{{"tab", 1}, {"knob", "drag"}}}}}}}};
        options.help = [&](QString dsp, QString field) {
            links << dsp + "/" + field;
        };
        Mixer::Surface mixer(strips, [] {}, options);
        QVERIFY(mixer.coversControls());
        QCOMPARE(strips[0].dynamics.size(), size_t(1));
        auto tab = mixer.findChild<QWidget *>("mixer-tab-1");
        QVERIFY(tab);
        QCOMPARE(mixer.tabWidget()->tabText(1), QString("Compression"));
        const auto knobs = bricks<Mixer::Knob>(tab, "brick-knob");
        QCOMPARE(knobs.size(), 15);
        QVERIFY(std::all_of(knobs.begin(), knobs.end(),
                            [](auto *k) { return k->property("brickStyle").toInt() == Mixer::Knob::Drag; }));
        QCOMPARE(tab->findChildren<QWidget *>("brick-switch").size(), 4);
        QStringList names;
        for (auto *k : knobs)
            if (k->property("mixerKey").toString().endsWith("thresholdDb"))
                names << k->accessibleName();
        QCOMPARE(names, QStringList({"Grave · Seuil", "Médium · Seuil", "Aigu · Seuil"}));
        tab->findChild<QToolButton *>("brick-sheet")->click();
        QCOMPARE(links, QStringList{"multiband/"});
        auto threshold = control<Mixer::Knob>(&mixer, 0, "multiband0.low.thresholdDb");
        threshold->setValueNotify(-10);
        QCOMPARE(strips[0].dynamics[0]->band[0][1].load(), -10.f);
        control<Mixer::Switch>(&mixer, 0, "multiband0.enabled")->click();
        QVERIFY(!strips[0].dynamics[0]->enabled);
        mixer.findChildren<QPushButton *>("reset-strip").first()->click();
        QCOMPARE(strips[0].dynamics[0]->band[0][1].load(), -24.f);
        QCOMPARE(threshold->value(), -24.);
        QVERIFY(strips[0].dynamics[0]->enabled);
    }

    void repeatedEffectsAndConstants()
    {
        Strip strips[4];
        const QJsonArray chain{QJsonArray{0, 1, 1, 0, 0, 0, 0}, QJsonArray{0, 0, 0, 1, 2, 3, 4},
                               QJsonArray{1, 1, 1, 1500, .707, 1, 0, 0, 1, 0}};
        Mixer::Options options;
        options.inputs = 2;
        options.program = QJsonArray{chain, QJsonArray{}};
        options.layout = QJsonObject{{"columnOrder", QJsonArray{1, 0}},
                                     {"columnLabels", QJsonObject{{"0", "Gauche"}}},
                                     {"interface", QJsonObject{{"constants", QJsonArray{"eq.body", "vcf.resonance"}}}}};
        int edits = 0;
        Mixer::Surface mixer(strips, [&] { ++edits; }, options);
        QVERIFY(mixer.coversControls());
        // Each EQ and VCF occurrence owns its controls; the second EQ keeps its saved state (bypassed).
        QCOMPARE(strips[0].effects.size(), size_t(3));
        QCOMPARE(strips[0].effects[1]->v[EffectControls::Enabled].load(), 0.f);
        QCOMPARE(strips[0].effects[1]->v[0].load(), 1.f);
        QVERIFY(!control<Mixer::Knob>(&mixer, 0, "eq0.body") && !control<Mixer::Knob>(&mixer, 0, "vcf0.resonance"));
        control<Mixer::Knob>(&mixer, 0, "eq1.air")->setValueNotify(-12);
        QCOMPARE(strips[0].effects[1]->v[0].load(), -12.f);
        QCOMPARE(strips[0].effects[0]->v[0].load(), 0.f);
        control<Mixer::Switch>(&mixer, 0, "eq1.enabled")->click();
        QCOMPARE(strips[0].effects[1]->v[EffectControls::Enabled].load(), 1.f);
        const auto columns = mixer.findChildren<QGroupBox *>("mixer-strip");
        QCOMPARE(columns.first()->title(), QString("Platine 2"));
        QCOMPARE(columns.at(1)->title(), QString("Gauche"));
        mixer.pair(0, "9–10");
        QCOMPARE(columns.at(1)->title(), QString("Gauche · 9–10"));
        columns.at(1)->findChild<QPushButton *>("reset-strip")->click();
        QCOMPARE(strips[0].effects[1]->v[0].load(), 1.f);
        QCOMPARE(strips[0].effects[1]->v[EffectControls::Enabled].load(), 0.f);
        QCOMPARE(edits, 1);
        // A constant parameter no longer needs a control; a missing one breaks the coverage.
        auto missing = options;
        missing.layout = QJsonObject{};
        Strip others[4];
        Mixer::Surface complete(others, [] {}, missing);
        QVERIFY(complete.expectedControls().contains("s0.eq0.body"));
        QVERIFY(!mixer.expectedControls().contains("s0.eq0.body"));
    }

    void outputEqualizerFollowsScmixer()
    {
        const auto model = portableModel();
        const auto contract = model["portableEq"].toObject();
        QVERIFY(contract["controls"].toObject().contains("lowFreq"));
        Strip strips[3];
        Mixer::Options options;
        options.inputs = 1;
        options.program = QJsonArray{QJsonArray{}};
        options.eqContract = contract;
        auto master = model["profile"].toObject()["outputEq"].toArray().at(0).toObject();
        master["lowFreq"] = 120;
        options.outputEq = QJsonArray{master, model["profile"].toObject()["outputEq"].toArray().at(1)};
        Mixer::Surface mixer(strips, [] {}, options);
        QVERIFY(mixer.coversControls());
        QVERIFY(strips[1].eq && strips[2].eq);
        QCOMPARE(strips[1].eq->find("lowFreq")->load(), 120.f);
        auto *eq = mixer.equalizer(0);
        QVERIFY(eq);
        mixer.resize(1200, 900);
        mixer.show();
        auto *curve = static_cast<Mixer::EqCurve *>(eq->findChild<QWidget *>("eq-curve"));
        QVERIFY(curve);
        QTest::mouseDClick(curve, Qt::LeftButton, {}, QPoint(curve->width() / 2, curve->height() / 3));
        QTRY_VERIFY(eq->findChild<QWidget *>("eq-extra-band"));
        QCOMPARE(strips[1].eq->find("band1Enabled")->load(), 1.f);
        QVERIFY(strips[1].eq->find("band1Gain")->load() > 0);
        auto shape = eq->findChild<QComboBox *>("eq-point-shape");
        shape->setCurrentIndex(3);
        Q_EMIT shape->activated(3);
        QCOMPARE(strips[1].eq->find("band1HighPass")->load(), 1.f);
        QTRY_VERIFY(eq->findChild<QWidget *>("eq-band1Steep"));
        eq->findChild<QPushButton *>("eq-remove-band")->click();
        QTRY_VERIFY(!eq->findChild<QWidget *>("eq-extra-band"));
        QCOMPARE(strips[1].eq->find("band1Enabled")->load(), 0.f);
        static_cast<Mixer::Switch *>(eq->findChild<QWidget *>("eq-lowSolo"))->click();
        QCOMPARE(strips[1].eq->find("lowSolo")->load(), 1.f);
        // The curve follows ~mxEqChain: a soloed low band leaves the treble out.
        QVERIFY(std::abs(eq->state().total(10000)) < .01);
        QVERIFY(std::abs(std::abs(eq->state().total(50)) - 1) < .05);
        auto resets = mixer.findChildren<QPushButton *>("reset-strip");
        auto masterReset = std::find_if(resets.begin(), resets.end(), [](auto *button) {
            return button->parentWidget()->property("mixerStrip").toInt() == 1;
        });
        (*masterReset)->click();
        QCOMPARE(strips[1].eq->find("lowSolo")->load(), 0.f);
        QCOMPARE(strips[1].eq->find("lowFreq")->load(), 120.f);
        // The crossovers keep their order, as required by the engine and the generator.
        static_cast<Mixer::ValueControl *>(eq->findChild<QWidget *>("eq-lowMidFreq"))->setValueNotify(9000);
        QCOMPARE(strips[1].eq->find("lowMidFreq")->load(), 250.f);
        QVERIFY(!eq->findChild<QLabel *>("eq-warning")->isHidden());
        static_cast<Mixer::ValueControl *>(eq->findChild<QWidget *>("eq-lowMidFreq"))->setValueNotify(300);
        QCOMPARE(strips[1].eq->find("lowMidFreq")->load(), 300.f);
        QVERIFY(eq->findChild<QLabel *>("eq-warning")->isHidden());
        // The column preview opens the editor of its bus.
        auto previews = mixer.findChildren<QWidget *>("eq-preview");
        QCOMPARE(previews.size(), 2);
        QTest::mouseClick(previews.at(1), Qt::LeftButton);
        QCOMPARE(mixer.tabWidget()->currentWidget()->objectName(), QString("mixer-eq-tab"));
        QVERIFY(mixer.findChild<QToolButton *>("eq-choose-cue")->isChecked());
        // Kept as a constant: no editor tab, the hidden editors still belong to the surface.
        auto fixed = options;
        fixed.layout = QJsonObject{{"interface", QJsonObject{{"constants", QJsonArray{"output.eq"}}}}};
        Strip others[3];
        Mixer::Surface hidden(others, [] {}, fixed);
        QVERIFY(hidden.coversControls());
        QVERIFY(!hidden.findChild<QWidget *>("mixer-eq-tab"));
        QVERIFY(hidden.equalizer(0) && hidden.equalizer(0)->parent() == &hidden);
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
        Strip strips[6];
        strips[0].p[Level] = -2.125f;
        strips[0].p[Frequency] = 1234.125f;
        strips[0].p[Cue] = 1;
        strips[1].p[Level] = -7;
        int edits = 0;
        Mixer::Surface mixer(strips, [&] { ++edits; }, {});
        QVERIFY(mixer.coversControls());
        const auto first = mixer.findChildren<QGroupBox *>("mixer-strip").first();
        for (auto *knob : values(first))
            knob->setValueNotify(knob->range().min);
        control<Mixer::Switch>(first, 0, "mix.cue")->click();
        QCOMPARE(strips[0].p[Cue].load(), 0.f);
        const int before = edits;
        first->findChild<QPushButton *>("reset-strip")->click();
        QCOMPARE(edits, before + 1);
        QCOMPARE(strips[0].p[Level].load(), -2.125f);
        QCOMPARE(strips[0].p[Frequency].load(), 1234.125f);
        // Double click on the fader: back to the saved level, not to 0 dB.
        auto *level = control<Mixer::Fader>(first, 0, "mix.level");
        level->setValueNotify(-30);
        QTest::mouseDClick(level, Qt::LeftButton);
        QCOMPARE(strips[0].p[Level].load(), -2.125f);
        QCOMPARE(strips[0].p[Cue].load(), 1.f);
        QCOMPARE(strips[1].p[Level].load(), -7.f);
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
        const QJsonObject profile{{"first", QJsonArray{9, 1, 3}},
                                  {"strips",
                                   QJsonArray{QJsonArray{0, 0, 0, 0, 0, 1000, .707, 0, 0, 0, 0},
                                              QJsonArray{0, 0, 0, 0, 0, 1000, .707, 0, 0, 0, 0},
                                              QJsonArray{0, 0, 0, 0, 0, 1000, .707, 0, 0, 0, 0}}}};
        const auto payload
            = QJsonDocument(
                  QJsonObject{{"columns", QJsonArray{QJsonObject{{"name", "Platine 1"}, {"first", 9}}}},
                              {"profile", profile},
                              {"bricks", portableModel()["bricks"]},
                              {"maquette", QJsonObject{{"layout", layout}, {"icon", ""}, {"layoutRevision", ""}}}})
                  .toJson();
        QStringList errors;
        QVariantMap request;
        MixerPreview::ModelAction action = MixerPreview::ModelAction::Executable;
        ApiClient::Callback reply;
        MixerPreview mixer(
            "Mixxx", payload, theme, [](auto, auto, auto) { return false; }, revision, {},
            [&](const QString &error) { errors << error; },
            [&](auto operation, QObject *, const auto &body, auto done) {
                action = operation;
                request = body;
                reply = std::move(done);
            });
        auto copy = mixer.findChild<QAction *>("copy-portable-json");
        auto save = mixer.findChild<QPushButton *>("associate-mixer-layout");
        QVERIFY(copy && save);
        QVERIFY(!copy->isEnabled());
        QCOMPARE(mixer.findChildren<QGroupBox *>("mixer-strip").count(), 3);
        save->click();
        QVERIFY(action == MixerPreview::ModelAction::Save);
        QCOMPARE(request["layout"].toMap(), layout.toVariantMap());
        QVERIFY(!copy->isEnabled());
        std::exchange(reply, {})({{}, "VALIDATION", "Onglet inexistant pour vcf."});
        QCOMPARE(errors.size(), 1);
        QVERIFY(!copy->isEnabled());
        QVERIFY(save->isEnabled());
        save->click();
        std::exchange(reply, {})({QVariantMap{{"revision", revision}, {"layoutRevision", savedRevision}}, {}, {}});
        QVERIFY(!copy->isEnabled());
        auto confirmed = QJsonObject{{"revision", revision}, {"layoutRevision", savedRevision}, {"layout", layout}};
        mixer.applyModelChange(QJsonObject{{"revision", revision}, {"maquette", confirmed}});
        QVERIFY(copy->isEnabled());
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
        QVERIFY(!copy->isEnabled());
        connectEngine();
        const auto snapshot = transport.requests.size() - 1;
        QCOMPARE(transport.requests.at(snapshot).url.path(), QString("/api/models/preset-1"));
        QCOMPARE(transport.requests.size(), opened + 3);
        QVERIFY(!copy->isEnabled());
        const QJsonObject modelState{{"id", "preset-1"}, {"maquette", confirmed}};
        auto fresh = modelState;
        fresh["executable"] = QJsonObject{{"version", "1.0.0-build.9"}, {"executable", "Mixxx.exe"}, {"current", true}};
        emit channel.textReceived(
            QString::fromUtf8(QJsonDocument(QJsonObject{{"type", "models.changed"}, {"data", fresh}}).toJson()));
        transport.reply(snapshot, 200, QJsonDocument(modelState).toJson());
        const auto labels = mixer.findChildren<QLabel *>(QString(), Qt::FindDirectChildrenOnly);
        QVERIFY(std::any_of(labels.begin(), labels.end(), [](auto *l) { return l->text().contains("1.0.0-build.9"); }));
        QVERIFY(copy->isEnabled());
        emit channel.disconnected();
        connectEngine();
        transport.reply(transport.requests.size() - 1, 200, QJsonDocument(modelState).toJson());
        QVERIFY(copy->isEnabled());
        QVERIFY(
            std::none_of(labels.begin(), labels.end(), [](auto *l) { return l->text().contains("1.0.0-build.9"); }));
        QApplication::clipboard()->setText("inchangé");
        copy->trigger();
        QVERIFY(action == MixerPreview::ModelAction::Export);
        QCOMPARE(request["layoutRevision"].toString(), savedRevision);
        std::exchange(reply, {})({{}, "MODEL_LAYOUT_CHANGED", "Rouvrez le modèle."});
        QCOMPARE(QApplication::clipboard()->text(), QString("inchangé"));
        QVERIFY(!errors.isEmpty());
        copy->trigger();
        QVariantMap exportProfile = profile.toVariantMap();
        exportProfile["model"] = request;
        exportProfile["format"] = "scmixer.mixer.v2";
        std::exchange(reply, {})({exportProfile, {}, {}});
        QCOMPARE(QJsonDocument::fromJson(QApplication::clipboard()->text().toUtf8()).object()["format"].toString(),
                 QString("scmixer.mixer.v2"));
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
        QVERIFY(!copy->isEnabled());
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
        QVERIFY(!copy->isEnabled());
        const auto messages = mixer.findChildren<QLabel *>();
        QVERIFY(std::any_of(messages.begin(), messages.end(),
                            [](auto *label) { return label->text().contains("Rouvrez la maquette"); }));
    }
};
QTEST_MAIN(TestMixerPreview)
#include "tst_mixerpreview.moc"
