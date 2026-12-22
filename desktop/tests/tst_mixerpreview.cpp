#include "MixerPreview.h"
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
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        QCoreApplication::setOrganizationName("SCMixer-tests");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, tmp.path());
        const auto revision = QString(64, QLatin1Char('a'));
        QStringList sheets;
        MixerPreview preview(
            "Nom privé", QJsonDocument(data).toJson(), theme,
            [&](QString scope, QString stage) {
                sheets << scope + "/" + stage;
                return stage != "mix";
            },
            revision,
            QJsonArray{
                QJsonObject{{"strip", "Master"}, {"stage", "eq"}, {"settings", QJsonObject{{"highFreq", 8000}}}}});
        auto constants = preview.findChild<QPlainTextEdit *>();
        QVERIFY(constants && constants->toPlainText().contains("highFreq = 8000"));
        QVERIFY(!preview.styleSheet().contains("@"));
        QVERIFY(preview.styleSheet().contains(theme->property("fontMono").toString()));
        auto menu = preview.findChild<QMenu *>();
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
            QVERIFY(!boxes[i]->isEnabled());
            QCOMPARE(boxes[i]->findChildren<QSlider *>().size(), i < 4 ? 8 : 4);
        }
        auto surface = preview.findChild<QScrollArea *>()->widget();
        auto *mixer = static_cast<Mixer::Surface *>(surface);
        QVERIFY(mixer->coversControls());
        auto filePath = tmp.filePath("Mixer.scmixer.json");
        QVERIFY(!preview.writeFile(filePath).isEmpty());
        QVERIFY(!QFile::exists(filePath));
        auto associate = preview.findChild<QPushButton *>("associate-mixer-layout");
        QVERIFY(associate);
        if (!preview.compatibilityError().isEmpty()) {
            QVERIFY(!associate->isEnabled());
            return;
        }
        associate->click();
        QVERIFY(QSettings().value("portable/scmixer.mixer4.v1/" + revision).toBool());
        QVERIFY(!preview.writeFile(tmp.path()).isEmpty());
        QFile file(tmp.filePath("Mixer.scmixer.json"));
        QCOMPARE(preview.writeFile(file.fileName()), QString());
        QVERIFY(file.open(QIODevice::ReadOnly));
        data.insert("format", "scmixer.mixer4.v1");
        QCOMPARE(QJsonDocument::fromJson(file.readAll()).object(), data);
    }
};
QTEST_MAIN(TestMixerPreview)
#include "tst_mixerpreview.moc"
