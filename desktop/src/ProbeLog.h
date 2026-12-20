#pragma once
#include <QElapsedTimer>
#include <QFile>
#include <QJsonObject>
#include <QTimer>
#include <QUrl>

class ProbeLog : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ active NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
public:
    ProbeLog()
    {
        timer.callOnTimeout(this, [this] { finish(tr("Durée atteinte")); });
    }
    ~ProbeLog() override
    {
        if (active()) {
            blockSignals(true);
            finish(tr("Fermeture"));
        }
    }
    bool active() const { return file.isOpen(); }
    QString status() const { return message; }
    Q_INVOKABLE bool start(const QUrl &url, int seconds, const QVariantMap &points, const QVariantList &bands);
    Q_INVOKABLE void finish(const QString &reason);
    void receive(const QString &type, const QJsonObject &data);

signals:
    void changed();

private:
    bool write(QJsonObject line);
    void report(const QString &text);
    QFile file;
    QTimer timer;
    QElapsedTimer clock;
    QString message;
    QStringList keys;
    qint64 count = 0;
    qint64 duration = 0;
};
