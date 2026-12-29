#pragma once
#include "Driver.h"
#include "DevicePanel.h"
#include "Timox.h"
#include "wasapi/Stream.h"
#include <QWinEventNotifier>
struct PortableWindow : QWidget
{
    Driver driver;
    Wasapi::Stream wasapi{driver};
    Timox timox;
    DevicePanel<Routing> *panel;
    QPushButton *verify = new QPushButton("Vérifier TimoxVasio");
    bool isTimox() const
    {
        return !panel->wasapi() && devices->currentText().compare("TimoxVasio", Qt::CaseInsensitive) == 0;
    }

    QTimer awaiting;
    bool waiting = false;
    void firstBlock()
    {
        if (waiting && driver.received.load()) {
            waiting = false;
            awaiting.stop();
            message(QString("Premier bloc audio reçu · 48 kHz · %1 échantillons").arg(driver.frames));
        }
    }
    virtual void refreshControllers() = 0;
    virtual void resetMeters() = 0;
    virtual void updateMeters() = 0;
    std::function<void()> showConfiguration;
    std::function<void()> audioChanged;
    std::function<void(bool)> audioSettled;
    QComboBox *devices = panel->devices;
    QPushButton *button = new QPushButton("Démarrer l’audio");
    QLabel *state = new QLabel("Choisissez le pilote audio · choisissez les entrées et sorties");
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
            if (showConfiguration)
                showConfiguration();
            message(busy ? "Attendez la fin de l’opération audio avant de fermer la console."
                         : "Arrêtez le flux audio avant de fermer la console.");
        }
    }
    // Engine that plays in the place of the compiled one: it answers with settled().
    std::function<void(bool start)> external;
    // End of an opening or of a stop, whatever the engine.
    void settled(const QString &error, bool active, const QString &opening)
    {
        warning.stop();
        busy = false;
        opened = active;
        if (!opened) {
            timox.reset();
            if (isTimox()) {
                if (!error.isEmpty())
                    journal("client.routing.publish non envoyé · ouverture ASIO échouée");
            }
        }
        if (!error.isEmpty())
            message(error);
        else if (!opened)
            message("Arrêté");
        else {
            message(opening);
            if (isTimox())
                timox.attach();
        }
        button->setText(opened ? "Arrêter l’audio" : "Démarrer l’audio");
        panel->setEnabled(!opened);
        timox.retry->setEnabled(true);
        verify->setEnabled(true);
        button->setEnabled(true);
        if (!opened)
            resetMeters();
        if (audioSettled) audioSettled(opened);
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
            refreshControllers();
            for (int i = 0; i < driver.routing.size(); i++)
                journal(QString("Port %1 · %2").arg(i + 1).arg(panel->pairs[i]->currentText()));
        }
        auto id = devices->currentData().toUuid();
        const bool useWasapi = panel->wasapi();
        const auto input = panel->wasapiInput->currentData().toString();
        const auto output = panel->wasapiOutput->currentData().toString();
        const bool exclusive = panel->wasapiMode->currentIndex() == 2;
        auto handle = (HWND)winId();
        journal((start ? "Démarrer · " : "Arrêter · ") + devices->currentText());
        waiting = false;
        awaiting.stop();
        const int requested = panel->requested();
        const bool changeRate = panel->changeRate();

        if (start)
            journal(requested ? QString("Tampon demandé · %1 éch.").arg(requested) : QString("Tampon du pilote"));
        busy = true;
        warning.start(10000);
        panel->setEnabled(false);
        timox.retry->setEnabled(false);
        verify->setEnabled(false);
        button->setEnabled(false);
        message(start ? "Ouverture audio en cours…" : "Arrêt en cours…");
        if (external)
            return external(start);
        QMetaObject::invokeMethod(&worker, [this, id, start, handle, requested, changeRate, useWasapi, input, output, exclusive] {
            QString error;
            AsioFormat actual;
            if (useWasapi) {
                if (start) {
                    const auto hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
                    if (FAILED(hr))
                        error = QString("Échec COM · HRESULT %1").arg(quint32(hr), 8, 16, QChar('0'));
                    else {
                        error = wasapi.open(input, output, exclusive, requested, factory);
                        if (!wasapi.stream)
                            CoUninitialize();
                    }
                } else {
                    error = wasapi.close();
                    if (!wasapi.stream)
                        CoUninitialize();
                }
            } else if (start) {
                auto hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
                if (FAILED(hr))
                    error = QString("Échec COM · HRESULT %1").arg(quint32(hr), 8, 16, QChar('0'));
                else {
                    error = driver.open(id, factory, handle, requested, changeRate, actual);
                    if (!driver.asio)
                        CoUninitialize();
                }
            } else {
                error = driver.close();
                if (!driver.asio)
                    CoUninitialize();
            }
            const bool active = useWasapi ? wasapi.stream != nullptr : driver.asio != nullptr;
            QMetaObject::invokeMethod(this, [this, error, active, useWasapi, exclusive, changeRate, actual] {
                if (changeRate && active && error.isEmpty()) {
                    panel->resetFormat();
                    panel->present(actual);
                }
                settled(error, active,
                        useWasapi ? (exclusive ? "WASAPI exclusif · attente du premier bloc…"
                                               : "WASAPI partagé · attente du premier bloc…")
                                  : "ASIO ouvert · attente du premier bloc…");
                if (opened) {
                    waiting = true;
                    awaiting.start(3000);
                    firstBlock();
                }
            });
        });
    }
    QVBoxLayout *root;
    QWidget *configuration = new QWidget;
    PortableWindow(Factory make, const QString &variant, const QString &name, const QStringList &names, Timox::Describe describe)
        : timox(driver.data, driver.routing, name, describe)
        , panel(new DevicePanel<Routing>(driver.routing, names))
        , factory(make)
    {
        root = new QVBoxLayout(this);
        auto layout = new QVBoxLayout(configuration);
        layout->setContentsMargins(0, 0, 0, 0);
        layout->addWidget(panel);
        auto bar = new QHBoxLayout;
        bar->addWidget(new QLabel(name + " · " + variant));
        auto log = new QPlainTextEdit;
        log->setReadOnly(true);
        log->setMaximumBlockCount(2000);
        log->setFont(QFontDatabase::systemFont(QFontDatabase::FixedFont));
        log->setAccessibleName("Journal de la session");
        {
            QMutexLocker lock(&journalMutex);
            journalView = [log](const QString &line) {
                QMetaObject::invokeMethod(log, [log, line] {
                    auto scroll = log->verticalScrollBar();
                    const bool follow = scroll->value() == scroll->maximum();
                    log->appendPlainText(line);
                    if (follow)
                        scroll->setValue(scroll->maximum());
                }, Qt::QueuedConnection);
            };
        }
        state->setTextFormat(Qt::PlainText);
        auto logs = new QPushButton("Journal");
        connect(logs, &QPushButton::clicked, this, [this] {
            if (!QDesktopServices::openUrl(QUrl::fromLocalFile(journalPath())))
                message("Journal · " + journalPath());
        });
        logs->setToolTip("Ouvrir le fichier journal complet");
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
        auto ready = [this] {
            button->setEnabled(!busy && (opened || panel->ready()));
        };
        for (auto *choice : {panel->wasapiInput, panel->wasapiOutput, panel->wasapiMode})
            connect(choice, &QComboBox::currentIndexChanged, this, ready);
        connect(panel->frequency, &QComboBox::currentIndexChanged, this, ready);
        connect(panel->bufferSize, &QSpinBox::valueChanged, this, [this, ready] {
            ready();
            if (!busy && !panel->wasapi() && !panel->validBuffer())
                message("Tampon incompatible · " + panel->bufferSize->toolTip());
            else if (!busy && state->text().startsWith("Tampon incompatible"))
                message("Tampon compatible");
        });
        auto inspect = [this, ready] {
            busy = true;
            panel->resetFormat();
            panel->wasapiSettings->setVisible(panel->wasapi());
            timox.reset();
            verify->setVisible(isTimox());
            if (isTimox())
                timox.read();
            if (!panel->wasapi()) {
                if (devices->currentIndex() <= 0) {
                    busy = false;
                    ready();
                    message("Choisissez le pilote audio.");
                    return;
                }
                ready();
                panel->setEnabled(false);
                warning.start(10000);
                message("Lecture des capacités ASIO · " + devices->currentText());
                const auto id = devices->currentData().toUuid();
                const auto handle = (HWND)winId();
                QMetaObject::invokeMethod(&worker, [this, id, handle, ready] {
                    AsioFormat format;
                    QString error;
                    const auto hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
                    if (FAILED(hr))
                        error = QString("Échec COM · HRESULT %1").arg(quint32(hr), 8, 16, QChar('0'));
                    else {
                        error = driver.inspect(id, handle, format);
                        CoUninitialize();
                    }
                    QMetaObject::invokeMethod(this, [this, format, error, ready] {
                        warning.stop();
                        panel->setEnabled(true);
                        message(error.isEmpty() ? panel->present(format) : error);
                        busy = false;
                        ready();
                    });
                });
                return;
            }
            ready();
            panel->setEnabled(false);
            warning.start(10000);
            message("Lecture des périphériques WASAPI…");
            QMetaObject::invokeMethod(&worker, [this, ready] {
                const auto hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
                const auto inventory = FAILED(hr) ? QJsonObject{{"error", "WASAPI · Initialisation COM impossible."}}
                                                  : Wasapi::inventory();
                if (SUCCEEDED(hr))
                    CoUninitialize();
                QMetaObject::invokeMethod(this, [this, ready, inventory] {
                    busy = false;
                    warning.stop();
                    panel->setEnabled(true);
                    panel->listWasapi(inventory);
                    ready();
                    const auto error = inventory["error"].toString();
                    message(!error.isEmpty() ? error
                                : panel->wasapiOutput->count() == 1
                                ? "Aucune sortie WASAPI avec interface identifiable."
                                : "Choisissez une sortie, une entrée de la même interface et le mode WASAPI.");
                });
            });
        };
        connect(devices, &QComboBox::activated, this, inspect);
        devices->setToolTip("Sélectionnez à nouveau le pilote pour relire ses capacités.");
        connect(button, &QPushButton::clicked, this, &PortableWindow::toggle);
        bar->addStretch();
        bar->addWidget(button);
        layout->addLayout(bar);
        state->setWordWrap(true);
        layout->addWidget(state);
        layout->addWidget(timox.status);
        layout->addWidget(log, 1);
        if (!journal(QString("Pilotes ASIO détectés · %1").arg(devices->count() - 2)))
            message("Journal inaccessible · " + journalPath());
        driver.event = CreateEvent(nullptr, FALSE, FALSE, nullptr);
        if (!driver.event)
            qFatal("CreateEvent failed");
        auto notifier = new QWinEventNotifier(driver.event, this);
        connect(notifier, &QWinEventNotifier::activated, this, [this] {
            firstBlock();
            if (audioChanged) audioChanged();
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
                                   "Échantillon non fini remplacé par zéro",
                                   "WASAPI · Tampon interrompu"};
                message(issues.value(code) + " · Vérifiez le pilote, arrêtez puis relancez le flux.");
            }
        });
        warning.setSingleShot(true);
        connect(&warning, &QTimer::timeout, this, [this] {
            message("Pilote audio sans réponse depuis 10 s. Vérifiez le panneau du pilote et les autres "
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
        {
            QMutexLocker lock(&journalMutex);
            journalView = {};
        }
        delete findChild<QWinEventNotifier *>();
        CloseHandle(driver.event);
    }
};

