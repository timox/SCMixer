#pragma once
#include <functional>
#include <QElapsedTimer>
#include <QFile>
#include <QFutureWatcher>
#include <QJsonObject>
#include <QTimer>
#include <QUrl>

class ProbeLog : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY analysisChanged)
    Q_PROPERTY(QString reportText READ reportText NOTIFY analysisChanged)
    Q_PROPERTY(bool active READ active NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
public:
    ProbeLog()
    {
        connect(&watcher, &QFutureWatcher<QString>::finished, this, [this] {
            result = watcher.result();
            analyzing = false;
            emit analysisChanged();
        });
        timer.callOnTimeout(this, [this] { finish(tr("Durée atteinte")); });
    }
    ~ProbeLog() override
    {
        if (active()) {
            blockSignals(true);
            finish(tr("Fermeture"));
        }
    }
    bool busy() const { return analyzing; }
    QString reportText() const { return result; }
    Q_INVOKABLE void analyze(const QUrl &url, double first, double last);
    Q_INVOKABLE void analyzeWave(const QVariantMap &options);
    static QString wave(const QVariantMap &options);
    static QString summarize(const QString &path, double first, double last);
    bool active() const { return file.isOpen(); }
    QString status() const { return message; }
    Q_INVOKABLE bool start(const QUrl &url, int seconds, const QVariantMap &points, const QVariantList &bands);
    Q_INVOKABLE void finish(const QString &reason);
    void receive(const QString &type, const QJsonObject &data);

signals:
    void changed();
    void analysisChanged();

private:
    void run(std::function<QString()> task);
    bool write(QJsonObject line);
    void report(const QString &text);
    QFutureWatcher<QString> watcher;
    bool analyzing = false;
    QString result;
    QFile file;
    QTimer timer;
    QElapsedTimer clock;
    QString message;
    QStringList keys;
    qint64 count = 0;
    qint64 duration = 0;
};
