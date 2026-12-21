#pragma once
#include "Driver.h"
#include "DevicePanel.h"
#include "Timox.h"
#include <QWinEventNotifier>
struct PortableWindow : QWidget
{
    Driver driver;
    Timox timox;
    DevicePanel<Routing> *panel;
    QPushButton *verify = new QPushButton("Vérifier TimoxVasio");
    bool isTimox() const { return devices->currentText().compare("TimoxVasio", Qt::CaseInsensitive) == 0; }

    QTimer awaiting;
    bool waiting = false;
    void firstBlock()
    {
        if (waiting && driver.received.load()) {
            waiting = false;
            awaiting.stop();
            message(QString("Premier bloc ASIO reçu · 48 kHz · %1 échantillons").arg(driver.frames));
        }
    }
    virtual void resetMeters() = 0;
    virtual void updateMeters() = 0;
    QComboBox *devices = panel->devices;
    QPushButton *button = new QPushButton("Démarrer l’audio");
    QLabel *state = new QLabel("Choisissez le pilote ASIO · choisissez les entrées et sorties");
    QThread thread;
    QObject worker;
    Factory factory;
    QTimer warning;
    bool busy = false, opened = false;
    void message(const QString &text)
    {
        if (state->text() == text)
            return;
        state->setText(text);
        journal(text);
    }
    void closeEvent(QCloseEvent *e) override
    {
        if (opened || busy) {
            e->ignore();
            message("Arrêtez le flux ASIO avant de fermer la console.");
        }
    }
    void toggle()
    {
        bool start = !opened;
        if (start) {
            auto reason = panel->apply(driver.routing);
            if (!reason.isEmpty()) {
                message(reason);
                return;
            }
            for (int i = 0; i < Routing::inputs + Routing::outputs; i++)
                journal(QString("Paire %1 · %2").arg(i + 1).arg(panel->pairs[i]->currentText()));
        }
        auto id = devices->currentData().toUuid();
        auto handle = (HWND)winId();
        journal((start ? "Démarrer · " : "Arrêter · ") + devices->currentText());
        waiting = false;
        awaiting.stop();
        const int requested = panel->bufferSize->value();

        if (start)
            journal("Tampon demandé · " + panel->bufferSize->text());
        busy = true;
        warning.start(10000);
        panel->setEnabled(false);
        timox.retry->setEnabled(false);
        verify->setEnabled(false);
        button->setEnabled(false);
        message(start ? "Ouverture ASIO en cours…" : "Arrêt en cours…");
        QMetaObject::invokeMethod(&worker, [this, id, start, handle, requested] {
            QString error;
            if (start) {
                auto hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
                if (FAILED(hr))
                    error = QString("Échec COM · HRESULT %1").arg(quint32(hr), 8, 16, QChar('0'));
                else {
                    error = driver.open(id, factory, handle, requested);
                    if (!driver.asio)
                        CoUninitialize();
                }
            } else {
                error = driver.close();
                if (!driver.asio)
                    CoUninitialize();
            }
            QMetaObject::invokeMethod(this, [this, error] {
                warning.stop();
                busy = false;
                opened = driver.asio != nullptr;
                if (!opened) {
                    timox.reset();
                    if (isTimox()) {
                        if (!error.isEmpty())
                            journal("client.routing.publish non envoyé · ouverture ASIO échouée");
                        timox.read();
                    }
                }
                if (!error.isEmpty())
                    message(error);
                else if (!opened)
                    message("Arrêté");
                else {
                    message("ASIO ouvert · attente du premier bloc…");
                    waiting = true;
                    awaiting.start(3000);
                    firstBlock();
                    if (isTimox()) {
                        timox.attach();
                    }
                }
                button->setText(opened ? "Arrêter l’audio" : "Démarrer l’audio");
                panel->setEnabled(!opened);
                timox.retry->setEnabled(true);
                verify->setEnabled(true);
                button->setEnabled(true);
                if (!opened)
                    resetMeters();
            });
        });
    }
    QVBoxLayout *root;
    PortableWindow(Factory make, bool fast, const QString &name, const int *defaults, const QStringList &names,
                   Timox::Describe describe)
        : timox(driver.data, driver.routing, name, describe)
        , panel(new DevicePanel<Routing>(defaults, names))
        , factory(make)
    {
        auto layout = root = new QVBoxLayout(this);
        auto bar = new QHBoxLayout;
        bar->addWidget(new QLabel(name + (fast ? " · FMA · 48 kHz" : " · x64 · 48 kHz")));
        state->setTextFormat(Qt::PlainText);
        auto logs = new QPushButton("Journal");
        connect(logs, &QPushButton::clicked, this, [this] {
            if (!QDesktopServices::openUrl(QUrl::fromLocalFile(journalPath())))
                message("Journal · " + journalPath());
        });
        auto settings = new QPushButton("Configuration audio");
        settings->setCheckable(true);
        settings->setChecked(true);
        connect(settings, &QPushButton::toggled, panel, &QWidget::setVisible);
        bar->addWidget(settings);
        bar->addWidget(logs);
        verify->hide();
        bar->addWidget(verify);
        bar->addWidget(timox.retry);
        connect(verify, &QPushButton::clicked, this, [this] { timox.read(timox.active); });
        awaiting.setSingleShot(true);
        connect(&awaiting, &QTimer::timeout, this, [this] {
            if (waiting && !driver.received.load())
                message("Pilote ouvert, aucun bloc ASIO reçu après 3 s. Vérifiez le moteur et son horloge.");
        });
        button->setEnabled(false);
        connect(devices, &QComboBox::currentIndexChanged, this, [this](int n) {
            button->setEnabled(n > 0);
            timox.reset();
            verify->setVisible(isTimox());
            if (isTimox())
                timox.read();
        });
        connect(button, &QPushButton::clicked, this, &PortableWindow::toggle);
        if (devices->count() == 1)
            message("Aucun pilote ASIO x64 détecté. Installez le pilote puis relancez.");
        bar->addStretch();
        bar->addWidget(button);
        layout->addLayout(bar);
        layout->addWidget(panel);
        state->setWordWrap(true);
        layout->addWidget(state);
        layout->addWidget(timox.status);
        if (!journal(QString("Pilotes ASIO détectés · %1").arg(devices->count() - 1)))
            message("Journal inaccessible · " + journalPath());
        driver.data.event = CreateEvent(nullptr, FALSE, FALSE, nullptr);
        if (!driver.data.event)
            qFatal("CreateEvent failed");
        auto notifier = new QWinEventNotifier(driver.data.event, this);
        connect(notifier, &QWinEventNotifier::activated, this, [this] {
            firstBlock();
            if (driver.data.pending.load(std::memory_order_acquire)) {
                updateMeters();
                driver.data.pending.store(false, std::memory_order_release);
            }
            if (int code = driver.issue.exchange(0)) {
                QStringList issues{"",
                                   "",
                                   "",
                                   "Réinitialisation demandée",
                                   "Tampon modifié",
                                   "Resynchronisation demandée",
                                   "Latence modifiée",
                                   "Fréquence modifiée",
                                   "Échantillon non fini remplacé par zéro"};
                message(issues.value(code) + " · Vérifiez le pilote, arrêtez puis relancez le flux.");
            }
        });
        warning.setSingleShot(true);
        connect(&warning, &QTimer::timeout, this, [this] {
            message("Pilote ASIO sans réponse depuis 10 s. Vérifiez le panneau du pilote et les autres "
                    "applications audio. Opération toujours en attente.");
        });
        worker.moveToThread(&thread);
        thread.start();
    }
    ~PortableWindow()
    {
        timox.reset();
        thread.quit();
        thread.wait();
        delete findChild<QWinEventNotifier *>();
        CloseHandle(driver.data.event);
    }
};
