#include <QDirIterator>
#include <QFile>
#include <QRegularExpression>
#include <QtTest>

class TestNoTheme : public QObject
{
    Q_OBJECT
private slots:
    void presentationUsesTheme()
    {
        const QString root = QStringLiteral(DESKTOP_SOURCES "/qml/");
        const QRegularExpression literal("(?:[\x22']#[0-9a-fA-F]{3,8}[\x22']|\\b(?:pixelSize|radius)\\s*:\\s*\\d|\\."
                                         "font\\s*=\\s*[\x22'][^\x22'\\n]*\\d+px)");
        QStringList offenders;
        QDirIterator files(root, {"*.qml", "*.js"}, QDir::Files, QDirIterator::Subdirectories);
        while (files.hasNext()) {
            const QString path = files.next();
            if (path.startsWith(root + "theme/"))
                continue;
            QFile file(path);
            QVERIFY(file.open(QIODevice::ReadOnly));
            int line = 0;
            while (!file.atEnd()) {
                ++line;
                const auto match = literal.match(QString::fromUtf8(file.readLine()));
                if (match.hasMatch())
                    offenders << QStringLiteral("%1:%2 %3").arg(path).arg(line).arg(match.captured());
            }
        }
        QVERIFY2(offenders.isEmpty(), qPrintable(offenders.join('\n')));
    }
};
QTEST_GUILESS_MAIN(TestNoTheme)
#include "tst_notheme.moc"
