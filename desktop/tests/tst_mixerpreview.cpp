#include "MixerPreview.h"
#include "FakeApiTransport.h"
#include <QtTest>
#include <QQmlEngine>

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
        const auto fullPreview = [&] {
            return QJsonDocument(QJsonObject{{"columns", previewColumns},
                                             {"profile", data},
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
        auto labels = preview.findChildren<QLabel *>();
        QVERIFY(std::any_of(labels.begin(), labels.end(),
                            [](auto label) { return label->text().contains("indisponible"); }));
        preview.show();
        auto boxes = preview.findChildren<QGroupBox *>();
        QCOMPARE(boxes.size(), 6);
        QCOMPARE(boxes[0]->title(), QString("Platine 1 · 9–10"));
        QCOMPARE(boxes[4]->title(), QString("Master · 3–4"));
        QCOMPARE(boxes[5]->title(), QString("Cue · 1–2"));
        QCOMPARE(preview.findChildren<QProgressBar *>().size(), 12);
        for (int i = 0; i < 6; i++) {
            QVERIFY(boxes[i]->isEnabled());
            QCOMPARE(boxes[i]->findChildren<QSlider *>().size(), i < 4 ? 8 : 4);
        }
        const auto customize = preview.findChild<QPushButton *>("customize-mixer-layout");
        QVERIFY(customize);
        QTimer::singleShot(0, [&] {
            auto editor = qobject_cast<QDialog *>(QApplication::activeModalWidget());
            QVERIFY(editor);
            auto closeEditor = qScopeGuard([editor] { editor->reject(); });
            auto live = editor->findChild<QScrollArea *>("live-mixer-layout");
            QVERIFY(live && live->widget());
            auto labels = live->widget()->findChildren<QLabel *>();
            auto presence = std::find_if(labels.begin(), labels.end(), [](const auto *label) {
                return label->text().contains("href='rename'") && label->text().contains("Présence");
            });
            QVERIFY(presence != labels.end());
            auto caption = editor->findChild<QLineEdit *>("caption-presence");
            caption->setText("Prés.");
            Q_EMIT(*presence)->linkActivated("rename");
            QCOMPARE(caption->selectedText(), QString("Prés."));
            editor->findChild<QCheckBox *>("vertical-eq")->setChecked(true);
            auto order = editor->findChild<QListWidget *>("mixer-column-order");
            QVERIFY(order && order->count() == 4);
            order->setCurrentRow(1);
            editor->findChild<QPushButton *>("column-move-left")->click();
            QCOMPARE(order->item(0)->data(Qt::UserRole).toInt(), 1);
            QTRY_VERIFY([&] {
                const auto faders = live->widget()->findChildren<QSlider *>();
                return std::any_of(faders.begin(), faders.end(), [](const auto *fader) {
                    return fader->accessibleName() == "Prés." && fader->orientation() == Qt::Vertical;
                });
            }());
            closeEditor.dismiss();
            editor->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
        });
        customize->click();
        QVERIFY(preview.findChild<QTextBrowser *>("mixer-notice")->toPlainText().contains("avant le gain"));
        const auto info = preview.findChild<QTextBrowser *>("mixer-info")->toPlainText();
        QVERIFY(info.contains("Nom privé") && info.contains("timox.github.io") && info.contains("0.2.34"));
        const auto faders = preview.findChildren<QSlider *>();
        QVERIFY(std::any_of(faders.begin(), faders.end(), [](const auto *fader) {
            return fader->accessibleName() == "Prés." && fader->orientation() == Qt::Vertical;
        }));
        auto surface = preview.findChild<QScrollArea *>()->widget();
        auto *mixer = static_cast<Mixer::Surface *>(surface);
        QVERIFY(mixer->coversControls());
        auto associate = preview.findChild<QPushButton *>("associate-mixer-layout");
        QVERIFY(associate && associate->isEnabled());
        associate->click();
        MixerPreview reopened(
            "Nom privé", fullPreview(), theme, [](auto, auto, auto) { return false; }, revision, {}, {}, backend);
        QVERIFY(!reopened.findChild<QPushButton *>("associate-mixer-layout")->isEnabled());
        const QJsonObject expected{{"verticalEq", true},
                                   {"labels", QJsonObject{{"presence", "Prés."}}},
                                   {"columnOrder", QJsonArray{1, 0, 2, 3}}};
        QCOMPARE(QJsonObject::fromVariantMap(maquette["layout"].toMap()), expected);
        QTimer::singleShot(0, [&] {
            auto editor = qobject_cast<QDialog *>(QApplication::activeModalWidget());
            QVERIFY(editor);
            auto closeEditor = qScopeGuard([editor] { editor->reject(); });
            editor->findChild<QCheckBox *>("mixer-studio")->setChecked(true);
            auto live = editor->findChild<QScrollArea *>("live-mixer-layout");
            QTRY_VERIFY(live->findChild<QPushButton *>("studio-handle"));
            const auto tiles = live->findChildren<QWidget *>("studio-tile");
            const auto gain = std::find_if(tiles.begin(), tiles.end(), [](const auto *tile) {
                return tile->property("studioId").toString() == "s0.gain";
            });
            QVERIFY(gain != tiles.end());
            auto dial = (*gain)->findChild<QAction *>("studio-kind-dial");
            QVERIFY(dial);
            dial->trigger();
            QTRY_VERIFY(live->findChild<QDial *>());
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
        QCOMPARE(copied["layout"].toObject()["studio"].toObject()["s0.gain"].toArray().at(2).toString(),
                 QString("dial"));
    }

    void portableMultibandControls()
    {
        Strip strips[3];
        QJsonArray effect{2, 0, 1, 250, 4000};
        for (int i = 0; i < 8; ++i) {
            effect.append(1);
            effect.append(0);
        }
        const QJsonArray band{1, -24, 1, .25, 10, 100, 1, 0, 0};
        for (int i = 0; i < 3; ++i)
            for (const auto &v : band)
                effect.append(v);
        QJsonArray chain;
        chain.append(effect);
        QJsonArray program;
        program.append(chain);
        QStringList links;
        Mixer::Surface mixer(
            strips, [] {}, nullptr, {}, {}, {}, 1, program,
            [&](QString group, QString field) { links << group + "/" + field; });
        QVERIFY(mixer.coversControls());
        const auto buttons = mixer.findChildren<QPushButton *>();
        const auto compressor = std::find_if(buttons.begin(), buttons.end(), [](const auto *button) {
            return button->property("portableTag").toString() == "bandCompressor";
        });
        QVERIFY(compressor != buttons.end());
        (*compressor)->click();
        const auto tabs = mixer.findChild<QTabWidget *>();
        QCOMPARE(tabs->tabText(tabs->currentIndex()), QString("Compresseurs"));
        QCOMPARE(strips[0].dynamics.size(), size_t(1));
        const auto fields = tabs->currentWidget()->findChildren<QDoubleSpinBox *>();
        QCOMPARE(fields.size(), 15);
        const auto labels = tabs->currentWidget()->findChildren<QLabel *>();
        const auto help = std::find_if(labels.begin(), labels.end(), [](const auto *label) {
            return label->text().contains("href=\"thresholdDb\"");
        });
        QVERIFY(help != labels.end());
        Q_EMIT(*help)->linkActivated("thresholdDb");
        QCOMPARE(links, QStringList{"low/thresholdDb"});
        fields.first()->setValue(-10);
        QCOMPARE(strips[0].dynamics[0]->band[0][1].load(), -10.f);
        mixer.findChildren<QPushButton *>("reset-strip").first()->click();
        QCOMPARE(strips[0].dynamics[0]->band[0][1].load(), -24.f);
        QCOMPARE(fields.first()->value(), -24.);
    }

    void consoleDistinguishesCompressionBands()
    {
        Strip strips[3];
        QJsonArray effect{2, 0, 1, 250, 4000};
        for (int i = 0; i < 8; ++i) {
            effect.append(1);
            effect.append(0);
        }
        for (int i = 0; i < 3; ++i)
            for (const auto &parameter : QJsonArray{0, -24, 1, .25, 10, 100, 1, 0, 0})
                effect.append(parameter);
        QJsonArray chain, program;
        chain.append(effect);
        program.append(chain);
        Mixer::Surface mixer(
            strips, [] {}, nullptr, QJsonObject{{"console", true}, {"arrangement", "compression"}}, {}, {}, 1, program);
        auto fold = mixer.findChild<QToolButton *>("s0.compression-fold");
        QVERIFY(fold && fold->isChecked());
        QStringList thresholds;
        for (auto *tile : mixer.findChildren<QFrame *>("studio-tile")) {
            if (!tile->property("studioId").toString().endsWith(".thresholdDb"))
                continue;
            for (auto *label : tile->findChildren<QLabel *>())
                if (label->text().endsWith("Seuil"))
                    thresholds << label->text();
        }
        QCOMPARE(thresholds, QStringList({"Grave · Seuil", "Médium · Seuil", "Aigu · Seuil"}));
    }

    void studioMovesControlsAndKeepsBindings()
    {
        Strip strips[3];
        QJsonArray effect{2, 0, 1, 250, 4000};
        for (int i = 0; i < 8; ++i) {
            effect.append(1);
            effect.append(0);
        }
        const QJsonArray band{1, -24, 1, .25, 10, 100, 1, 0, 0};
        for (int i = 0; i < 3; ++i)
            for (const auto &v : band)
                effect.append(v);
        QJsonArray chain;
        chain.append(effect);
        QJsonArray program;
        program.append(chain);

        QJsonObject draft;
        QStringList links;
        Mixer::Surface edit(
            strips, [] {}, nullptr, QJsonObject{{"studio", QJsonObject{}}}, {}, {}, 1, program,
            [&](QString group, QString field) { links << group + "/" + field; },
            [&](QJsonObject update) { draft = std::move(update); });
        auto tile = [](Mixer::Surface &surface, const QString &id) -> QWidget * {
            const auto tiles = surface.findChildren<QWidget *>("studio-tile");
            const auto found = std::find_if(tiles.begin(), tiles.end(),
                                            [&](QWidget *card) { return card->property("studioId").toString() == id; });
            return found == tiles.end() ? nullptr : *found;
        };
        auto bypass = tile(edit, "s0.c0.low.bypass");
        QVERIFY(bypass);
        const auto labels = bypass->findChildren<QLabel *>();
        const auto help = std::find_if(labels.begin(), labels.end(),
                                       [](const auto *label) { return label->text().contains("href=\"bypass\""); });
        QVERIFY(help != labels.end());
        Q_EMIT(*help)->linkActivated("bypass");
        QCOMPARE(links, QStringList{"low/bypass"});

        Strip reordered[4];
        const QJsonObject layout{{"studio", QJsonObject{{"s0.gain", QJsonArray{7, 0, ""}}}},
                                 {"columnOrder", QJsonArray{1, 0}}};
        Mixer::Surface other(reordered, [] {}, nullptr, layout, {}, {}, 2);
        QCOMPARE(tile(other, "s1.gain")->property("studioPosition").toPoint(), QPoint(0, 0));
        QCOMPARE(tile(other, "s0.gain")->property("studioPosition").toPoint(), QPoint(7, 0));

        auto threshold = tile(edit, "s0.c0.low.thresholdDb");
        QVERIFY(threshold);
        auto dialAction = threshold->findChild<QAction *>("studio-kind-dial");
        QVERIFY(dialAction);
        dialAction->trigger();
        QCOMPARE(draft.value("s0.c0.low.thresholdDb").toArray().at(2).toString(), QString("dial"));
        const auto compressorDraft = draft;

        auto gain = tile(edit, "s0.gain");
        QVERIFY(gain);
        auto handle = gain->findChild<QPushButton *>("studio-handle");
        QVERIFY(handle);
        auto cue = tile(edit, "s0.cue");
        QVERIFY(cue);
        edit.show();
        QCoreApplication::processEvents();
        const auto start = handle->rect().center();
        const auto target = cue->mapToGlobal(cue->rect().center());
        QTest::mousePress(handle, Qt::LeftButton, Qt::NoModifier, start);
        const auto local = handle->mapFromGlobal(target);
        QMouseEvent drop(QEvent::MouseButtonRelease, local, target, Qt::LeftButton, Qt::NoButton, Qt::NoModifier);
        QCoreApplication::sendEvent(handle, &drop);
        QCOMPARE(draft.value("s0.gain").toArray().at(0).toInt(), 1);
        QCOMPARE(draft.value("s0.cue").toArray().at(0).toInt(), 0);
        for (auto it = compressorDraft.begin(); it != compressorDraft.end(); ++it)
            draft.insert(it.key(), it.value());
        Strip playback[3];
        Mixer::Surface portable(playback, [] {}, nullptr, QJsonObject{{"studio", draft}}, {}, {}, 1, program);
        QVERIFY(portable.coversControls());
        QCOMPARE(tile(portable, "s0.gain")->property("studioPosition").toPoint(), QPoint(1, 0));
        threshold = tile(portable, "s0.c0.low.thresholdDb");
        QVERIFY(threshold);
        auto knob = threshold->findChild<QDial *>();
        QVERIFY(knob);
        knob->setValue(500);
        QCOMPARE(playback[0].dynamics[0]->band[0][1].load(), -40.f);
        portable.findChild<QPushButton *>("reset-strip")->click();
        QCOMPARE(playback[0].dynamics[0]->band[0][1].load(), -24.f);
        QCOMPARE(knob->value(), 700);
    }

    void serverLayoutIsRequiredForEveryExport()
    {
        QQmlEngine engine;
        const auto uri = QUrl::fromLocalFile(QString(DESKTOP_SOURCES) + "/qml/theme/Theme.qml");
        const auto themeId = qmlRegisterSingletonType(uri, "Test.MixerModel.Theme", 1, 0, "Theme");
        auto theme = engine.singletonInstance<QObject *>(themeId);
        QVERIFY(theme);
        const auto revision = QString(64, 'a'), savedRevision = QString(64, 'b');
        const auto layout = QJsonObject{{"console", true}};
        const QJsonObject profile{{"first", QJsonArray{9, 1, 3}},
                                  {"strips",
                                   QJsonArray{QJsonArray{0, 0, 0, 0, 0, 1000, .707, 0, 0, 0, 0},
                                              QJsonArray{0, 0, 0, 0, 0, 1000, .707, 0, 0, 0, 0},
                                              QJsonArray{0, 0, 0, 0, 0, 1000, .707, 0, 0, 0, 0}}}};
        const auto payload
            = QJsonDocument(
                  QJsonObject{{"columns", QJsonArray{QJsonObject{{"name", "Platine 1"}, {"first", 9}}}},
                              {"profile", profile},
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
        QCOMPARE(mixer.findChildren<QGroupBox *>().count(), 6);
        save->click();
        QVERIFY(action == MixerPreview::ModelAction::Save);
        QCOMPARE(request["layout"].toMap(), layout.toVariantMap());
        QVERIFY(!copy->isEnabled());
        std::exchange(reply, {})({{}, "VALIDATION", "Case déjà occupée."});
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
            auto arrange = editor->findChild<QCheckBox *>("mixer-studio");
            auto live = editor->findChild<QScrollArea *>("live-mixer-layout");
            QVERIFY(arrange && live);
            arrange->setChecked(true);
            QTRY_VERIFY(live->findChild<QPushButton *>("studio-handle"));
            auto kind = live->findChild<QAction *>("studio-kind-vertical");
            QVERIFY(kind);
            kind->trigger();
            arrange->setChecked(false);
            QTRY_VERIFY(!live->findChild<QPushButton *>("studio-handle"));
            auto arrangement = editor->findChild<QComboBox *>("console-arrangement");
            QVERIFY(arrangement);
            arrangement->setCurrentIndex(1);
            QTRY_VERIFY(live->findChild<QToolButton *>("s0.filter-fold")->isChecked());
            close.dismiss();
            editor->findChild<QDialogButtonBox *>()->button(QDialogButtonBox::Ok)->click();
        });
        mixer.findChild<QPushButton *>("customize-mixer-layout")->click();
        QVERIFY(!copy->isEnabled());
        save->click();
        const auto revised = request["layout"].toMap();
        QCOMPARE(revised["arrangement"].toString(), QString("eq"));
        QVERIFY(!revised["studio"].toMap().isEmpty());
        std::exchange(reply, {})({{}, "CONNECTION_LOST", "Le moteur est déconnecté."});
        const QJsonObject remote{{"layout", QJsonObject{{"console", true}, {"arrangement", "compression"}}},
                                 {"layoutRevision", QString(64, 'c')},
                                 {"revision", revision}};
        mixer.applyModelChange(QJsonObject{{"revision", revision}, {"maquette", remote}});
        QVERIFY(!save->isEnabled());
        QVERIFY(!copy->isEnabled());
        const auto messages = mixer.findChildren<QLabel *>();
        QVERIFY(std::any_of(messages.begin(), messages.end(),
                            [](auto *label) { return label->text().contains("Rouvrez la maquette"); }));
    }

    void resetUsesSavedStripValues()
    {
        Strip strips[6];
        strips[0].p[Level] = -2.125f;
        strips[0].p[Frequency] = 1234.125f;
        strips[0].p[Cue] = 1;
        strips[1].p[Level] = -7;
        int edits = 0;
        Mixer::Surface mixer(strips, [&] { ++edits; });
        const auto first = mixer.findChildren<QGroupBox *>().first();
        for (auto *slider : first->findChildren<QSlider *>())
            slider->setValue(slider->minimum());
        for (auto *button : first->findChildren<QPushButton *>())
            if (button->property("mixerParam").toInt() == Cue)
                button->setChecked(false);
        const int before = edits;
        first->findChild<QPushButton *>("reset-strip")->click();
        QCOMPARE(edits, before + 1);
        QCOMPARE(strips[0].p[Level].load(), -2.125f);
        QCOMPARE(strips[0].p[Frequency].load(), 1234.125f);
        QCOMPARE(strips[0].p[Cue].load(), 1.f);
        QCOMPARE(strips[1].p[Level].load(), -7.f);
    }
};
QTEST_MAIN(TestMixerPreview)
#include "tst_mixerpreview.moc"
