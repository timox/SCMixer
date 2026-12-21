#include "MixerPreview.h"
#include <QtTest>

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
        MixerPreview preview("Nom privé", QJsonDocument(data).toJson());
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
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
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
