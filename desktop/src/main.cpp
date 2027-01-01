#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QFontDatabase>
#include <QGuiApplication>
#include "MixerPreview.h"
#include <QIcon>
#include <QQmlError>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QStandardPaths>
#include <QTextStream>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QProcess>
#include <QTimer>
#include <QUrl>

#include <cstdio>
#include <functional>

#ifdef Q_OS_WIN
#include <windows.h>
#endif

#include "ApiClient.h"
#include "Benches.h"
#include "Presets.h"
#include "PhysicalOutputs.h"
#include "Sources.h"
#include "ApiDocument.h"
#include "EngineAutoStart.h"
#include <QSettings>
#include "EngineCommands.h"
#include "DspLibrary.h"
#include "VstInserts.h"
#include "ProcessingResources.h"
#include "EngineLog.h"
#include "GlobalActions.h"
#include "Recording.h"
#include "Analyzer.h"
#include "WorkspaceSettings.h"
#include "NotesStore.h"
#include "JournalFilter.h"
#include "CurveMath.h"
#include "GraphLayout.h"
#include "ObjectTreeModel.h"
#include "EventChannel.h"
#include "HttpTransport.h"
#include "StateStore.h"
#include "WaveformView.h"
#include "TimoxVasioClient.h"

namespace {
QString startupLogPath()
{
    return QDir(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation))
        .filePath(QStringLiteral("startup.log"));
}

void startupLog(const QString &message)
{
    const QString fileName = startupLogPath();
    QDir().mkpath(QFileInfo(fileName).absolutePath());
    QFile file(fileName);
    if (file.open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text)) {
        QTextStream out(&file);
        out << QDateTime::currentDateTime().toString(Qt::ISODate) << "  " << message << '\n';
    }
}

void showStartupFailure(const QString &message)
{
#ifdef Q_OS_WIN
    const QString text = message + QStringLiteral("\n\nJournal : ") + startupLogPath();
    MessageBoxW(nullptr, reinterpret_cast<LPCWSTR>(text.utf16()), L"SCMixer — erreur de démarrage",
                MB_OK | MB_ICONERROR);
#else
    qCritical().noquote() << message;
#endif
}

// Vérification visuelle : une fois l'état reçu de l'API, affiche chaque onglet puis chaque page d'étage
// des traitements (première source, Master), l'enregistre en PNG dans `dir`, puis quitte (code 1 si l'API n'a pas
// répondu en 15 s).
void captureTabs(QQmlApplicationEngine *engine, ApiClient *api, StateStore *store, ProcessingResources *resources,
                 const QString &dir)
{
    QDir().mkpath(dir);
    auto *poll = new QTimer(engine);
    auto waited = std::make_shared<int>(0);
    QObject::connect(poll, &QTimer::timeout, engine, [=, requested = false]() mutable {
        *waited += 250;
        if (*waited > 15000) {
            qWarning("Capture : l'API n'a pas publié son état en 15 s.");
            QCoreApplication::exit(1);
            return;
        }
        if (!api->isConnected() || store->engine().isEmpty() || store->parameters().isEmpty())
            return;
        const QString sourceId = store->sources()->get(0).value("id").toString();
        auto *sourceGraph = qobject_cast<ProcessingTarget *>(resources->source(sourceId));
        auto *masterGraph = qobject_cast<ProcessingTarget *>(resources->output("master"));
        if (!requested) {
            if (sourceGraph)
                sourceGraph->refresh();
            masterGraph->refresh();
            requested = true;
        }
        if ((sourceGraph && sourceGraph->graph().isEmpty()) || masterGraph->graph().isEmpty())
            return;
        poll->stop();
        auto *window = qobject_cast<QQuickWindow *>(engine->rootObjects().value(0));
        if (!window) {
            QCoreApplication::exit(1);
            return;
        }
        auto showPanel = [window](int index) {
            QMetaObject::invokeMethod(window, "capturePage", Q_ARG(QVariant, index));
        };
        QObject *processing = window->findChild<QObject *>(QStringLiteral("processing"));
        QObject *workspace = processing ? processing->property("workspace").value<QObject *>() : nullptr;
        // Étapes : onglet, puis pour l'onglet Traitements chaque page d'étage d'une source et de Master.
        struct Step
        {
            QString name;
            std::function<void()> show;
        };
        QList<Step> steps;
        const QStringList tabNames{QStringLiteral("console"), QStringLiteral("traitements"),
                                   QStringLiteral("presets"), QStringLiteral("routage"),
                                   QStringLiteral("moteur"),  QStringLiteral("journal"),
                                   QStringLiteral("api"),     QStringLiteral("dictionnaire-dsp")};
        for (int i = 0; i < tabNames.size(); ++i)
            steps.append({tabNames[i], [=]() {
                              showPanel(i);
                          }});
        if (workspace) {
            auto appendPages = [&](ProcessingTarget *target) {
                QSet<QString> seen;
                const auto stages = store->parameters().value(target->scope()).toMap();
                for (const auto &entry : target->graph()) {
                    const QString stage = entry.toMap().value("stage").toString();
                    const auto ui = stages.value(stage).toMap().value("ui").toMap();
                    const QString page = ui.value("group", stage).toString();
                    if (seen.contains(page))
                        continue;
                    seen.insert(page);
                    const QString prefix = target->isSource() ? "source" : target->id();
                    steps.append({prefix + "-" + page, [=] {
                                      showPanel(1);
                                      QMetaObject::invokeMethod(
                                          processing, "focusTarget", Q_ARG(QVariant, target->id()),
                                          Q_ARG(QVariant, !target->isSource()), Q_ARG(QVariant, stage));
                                  }});
                    if (target->isSource() && ui.value("page").toString() == QStringLiteral("eq")) {
                        steps.append(
                            {prefix + "-" + page + "-fiche", [workspace] {
                                 auto *loader = workspace->findChild<QObject *>(QStringLiteral("page-loader"));
                                 auto *item = loader ? loader->property("item").value<QObject *>() : nullptr;
                                 auto *button = item
                                     ? item->findChild<QObject *>(QStringLiteral("toggle-dsp-implementation"))
                                     : nullptr;
                                 if (!button
                                     || !QMetaObject::invokeMethod(button, "openDspSheet", Q_ARG(QVariant, false)))
                                     QCoreApplication::exit(1);
                             }});
                    }
                }
            };
            if (sourceGraph)
                appendPages(sourceGraph);
            steps.append({"master", [=] {
                              showPanel(1);
                              QMetaObject::invokeMethod(processing, "showOutput",
                                                        Q_ARG(QVariant, QStringLiteral("master")));
                          }});
            appendPages(masterGraph);
        }
        steps.append({"mesures", [window] {
                          QMetaObject::invokeMethod(window, "captureMeasures");
                      }});
        steps.append({"vue-master", [window] {
                          QMetaObject::invokeMethod(window, "captureMasterOverview");
                      }});
        auto *advance = new QTimer(window);
        advance->setSingleShot(true);
        QObject::connect(advance, &QTimer::timeout, window, [window, advance, dir, steps, index = 0]() mutable {
            if (index == steps.size()) {
                QCoreApplication::quit();
                return;
            }
            const auto &step = steps[index++];
            step.show();
            const QString file
                = QDir(dir).filePath(QStringLiteral("%1-%2.png").arg(index, 2, 10, QLatin1Char('0')).arg(step.name));
            QTimer::singleShot(1200, window, [window, advance, file] {
                if (!window->grabWindow().save(file)) {
                    qWarning("Capture : écriture impossible de %s", qPrintable(file));
                    QCoreApplication::exit(1);
                    return;
                }
                advance->start(300);
            });
        });
        advance->start(1500);
    });
    poll->start(250);
}
} // namespace

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("SCMixer"));
#ifdef Q_OS_LINUX
    app.setOrganizationName(QStringLiteral("SCMixer"));
#endif
    startupLog(QStringLiteral("Qt : démarrage de SCMixer"));
    QIcon icon;
    for (int size : {16, 32, 64, 256})
        icon.addFile(QStringLiteral(":/icons/scmixer-%1.png").arg(size), QSize(size, size));
    app.setWindowIcon(icon);
    // Style sobre et identique sur tous les postes (maquette docs/maquettes/qt-desktop).
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QCommandLineParser parser;
    parser.addHelpOption();
    const QCommandLineOption capture(
        QStringLiteral("capture"),
        QStringLiteral("Enregistre une capture de chaque onglet dans <dossier>, puis quitte."),
        QStringLiteral("dossier"));
    parser.addOption(capture);
    // Essai de l'installation : charge l'interface sans démarrer le moteur, puis quitte (0 si la fenêtre est
    // créée). Lancé par installer/build-installer.ps1 sur le paquet assemblé.
    const QCommandLineOption checkQml(QStringLiteral("check-qml"),
                                      QStringLiteral("Charge l'interface sans démarrer le moteur, puis quitte."));
    parser.addOption(checkQml);
    parser.process(app);
    const bool checking = parser.isSet(checkQml);

    // Seule configuration : l'adresse de l'API du moteur (la session et les presets restent dans le moteur).
    const QByteArray envUrl = qgetenv("SCMIXER_ENGINE_URL");
    const QUrl baseUrl(envUrl.isEmpty() ? QStringLiteral("http://127.0.0.1:3100") : QString::fromUtf8(envUrl));

    // Dans l'installation, le moteur Node et SuperCollider sont voisins de desktop/ ; en développement,
    // le service est lancé séparément, donc cette vérification évite de changer le flux local.
    const QDir installRoot(QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("..")));
    const QString engineDir = installRoot.filePath(QStringLiteral("engine"));
    const QString scDir = installRoot.filePath(QStringLiteral("supercollider"));
    // Service lancé par l'interface : il est arrêté à la sortie, aucun processus Node ne reste actif.
    qint64 managedPid = 0;
    bool reusedService = false;
    if (!checking && envUrl.isEmpty()
        && QFileInfo::exists(QDir(engineDir).filePath(QStringLiteral("tools/engine-launcher.mjs")))
        && QFileInfo::exists(QDir(scDir).filePath(QStringLiteral("sclang.exe")))) {
        QProcess process;
        process.setProgram(QStringLiteral("node"));
        process.setArguments({QStringLiteral("tools/engine-launcher.mjs"), QStringLiteral("desktop-start"),
                              QStringLiteral("--sc-dir"), scDir});
        process.setWorkingDirectory(engineDir);
#ifdef Q_OS_WIN
        process.setCreateProcessArgumentsModifier(
            [](QProcess::CreateProcessArguments *args) { args->flags |= CREATE_NO_WINDOW; });
#endif
        process.setProcessChannelMode(QProcess::SeparateChannels);
        process.start();
        if (!process.waitForFinished(45000) || process.exitStatus() != QProcess::NormalExit
            || process.exitCode() != 0) {
            const QString detail
                = QString::fromUtf8(process.readAllStandardOutput() + process.readAllStandardError()).trimmed();
            const QString message = detail.isEmpty() ? process.errorString() : detail;
            startupLog(message);
#ifdef Q_OS_WIN
            MessageBoxW(nullptr, reinterpret_cast<LPCWSTR>(message.utf16()), L"SCMixer", MB_ICONERROR | MB_OK);
#endif
            return 1;
        }
        // Un service réutilisé reste sous la responsabilité de son lanceur.
        const auto service = process.readAllStandardOutput().trimmed();
        managedPid = service.toLongLong();
        reusedService = service == "0";
    } else if (!checking && envUrl.isEmpty()) {
        startupLog(QStringLiteral("Connexion au service SCMixer local"));
    }

    NetworkTransport transport(&app);
    WebSocketChannel channel(&app);
    ApiClient api(baseUrl, &transport, &channel, &app);
    StateStore store(&app);
    EngineLog log(&api, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "EngineLog", &log);
    ProcessingResources processing(&api, store.sources(), &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "Processing", &processing);
    ApiDocument apiDescription(&api, ApiRoutes::getOpenapiJson(), &app, ApiDocument::Retention::LastConfirmed);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "ApiDescription", &apiDescription);
    VstInserts inserts(&api, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "Inserts", &inserts);
    EngineCommands engineCommands(&api, &app);
    // scsynth démarre avec l'interface : au premier état reçu, un moteur arrêté est démarré une fois.
    EngineAutoStart autoStart(
        [&api, &app](std::function<void(const QString &)> done) {
            api.request(ApiRoutes::postEngineStart(), &app, [done](const ApiClient::Result &result) {
                done(result.code.isEmpty() ? QString() : result.message);
            });
        },
        &app);
    QObject::connect(&autoStart, &EngineAutoStart::failed, &app, [](const QString &message) {
        startupLog(QStringLiteral("Moteur : démarrage automatique refusé : ") + message);
    });
    QObject::connect(&store, &StateStore::engineChanged, &autoStart, [&store, &autoStart]() {
#ifdef Q_OS_WIN
        const auto selection = store.engine().value("audioSelection").toMap();
        if (!selection.isEmpty() && selection.value("backend").toString() != QStringLiteral("wasapi")
            && selection.value("driver").toString().isEmpty()
            && !QSettings(QStringLiteral("HKEY_LOCAL_MACHINE\\SOFTWARE\\ASIO\\TimoxVasio"), QSettings::NativeFormat)
                    .contains("CLSID")) {
            autoStart.observe(QStringLiteral("unconfigured"));
            return;
        }
#endif
        autoStart.observe(store.engine().value(QStringLiteral("status")).toString());
    });
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "EngineCommands", &engineCommands);
    DspLibrary dspLibrary(&api, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "DspLibrary", &dspLibrary);
    Sources sources(&api, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "Sources", &sources);
    Presets presets(&api, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "Presets", &presets);
    PhysicalOutputs physicalOutputs(&api, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "PhysicalOutputs", &physicalOutputs);
    Benches benches(&api, &store, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "Benches", &benches);
    Analyzer analyzer(&api, &store, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "Analyzer", &analyzer);
    Recording recording(&api, &store, &app);
    qmlRegisterSingletonInstance("SCMixer.Resources", 1, 0, "Recording", &recording);
    GlobalActions actions(&store, &app);
    QObject::connect(&actions, &GlobalActions::stopRequested, &recording, &Recording::stop);
    QObject::connect(&actions, &GlobalActions::pauseRequested, &recording, &Recording::pause);
    QObject::connect(&actions, &GlobalActions::panicRequested, &engineCommands, &EngineCommands::setPanic);
    qmlRegisterSingletonInstance("SCMixer.Actions", 1, 0, "GlobalActions", &actions);
    CurveMath curveMath(&app);
    TimoxVasioClient vasio(&transport, &app);
    WaveformStream waveformStream(baseUrl, &app);
    store.attach(&api);

    registerWaveformTypes();
    registerGraphLayoutType();
    qmlRegisterSingletonInstance("SCMixer.Api", 1, 0, "Api", &api);
    qmlRegisterSingletonType<NotesStore>("SCMixer.Settings", 1, 0, "NotesStore",
                                         [](QQmlEngine *, QJSEngine *) -> QObject * { return new NotesStore; });
    qmlRegisterType<JournalFilter>("SCMixer.Models", 1, 0, "JournalFilter");
    qmlRegisterType<ObjectTreeModel>("SCMixer.Models", 1, 0, "ObjectTreeModel");
    qmlRegisterType<WorkspaceSettings>("SCMixer.Settings", 1, 0, "WorkspaceSettings");
    qmlRegisterSingletonInstance("SCMixer.Api", 1, 0, "Engine", &store);
    qmlRegisterSingletonInstance("SCMixer.Api", 1, 0, "CurveMath", &curveMath);
    qmlRegisterSingletonInstance("SCMixer.Api", 1, 0, "Vasio", &vasio);
    qmlRegisterSingletonInstance("SCMixer.Api", 1, 0, "Waveforms", &waveformStream);
    qmlRegisterUncreatableType<SourceListModel>("SCMixer.Api", 1, 0, "SourceListModel",
                                                QStringLiteral("Fourni par Engine.sources"));

    QQmlApplicationEngine engine;
    QObject::connect(&engine, &QQmlApplicationEngine::warnings, &app, [checking](const QList<QQmlError> &warnings) {
        for (const QQmlError &warning : warnings) {
            startupLog(QStringLiteral("Qt/QML : ") + warning.toString());
            if (checking)
                fprintf(stderr, "%s\n", qPrintable(warning.toString()));
        }
    });
    QObject::connect(
        &engine, &QQmlApplicationEngine::objectCreationFailed, &app,
        []() {
            const QString message = QStringLiteral("Qt/QML : la fenêtre SCMixer n'a pas pu être créée.");
            startupLog(message);
            showStartupFailure(message);
            QCoreApplication::exit(1);
        },
        Qt::QueuedConnection);
    // Polices IBM Plex embarquées (resources/fonts, licence OFL.txt) : chargées avant de fixer la police.
    // Un échec est signalé sur stderr et dans le journal : Qt se rabattrait sinon sans le dire.
    const auto fontFailure = [](const QString &message) {
        std::fprintf(stderr, "SCMixer : %s\n", message.toLocal8Bit().constData());
        startupLog(QStringLiteral("Polices : ") + message);
    };
    for (const char *file : {"IBMPlexSans-Regular.ttf", "IBMPlexSans-Medium.ttf", "IBMPlexSans-SemiBold.ttf",
                             "IBMPlexMono-Regular.ttf", "IBMPlexMono-Medium.ttf"}) {
        const QString path = QStringLiteral(":/fonts/") + QLatin1String(file);
        if (QFontDatabase::addApplicationFont(path) < 0)
            fontFailure(QStringLiteral("échec du chargement de %1").arg(path));
    }
    // Police de l'application : fixée une seule fois, depuis le rôle fontSans du thème (design/tokens.json).
    auto *theme = engine.singletonInstance<QObject *>("SCMixer.Theme", "Theme");
    if (theme) {
        for (const char *role : {"fontSans", "fontMono"}) {
            const QString family = theme->property(role).toString();
            if (!QFontDatabase::hasFamily(family))
                fontFailure(QStringLiteral("famille « %1 » (rôle %2) introuvable, police de repli de Qt utilisée")
                                .arg(family, QLatin1String(role)));
        }
        QFont font = QGuiApplication::font();
        font.setFamily(theme->property("fontSans").toString());
        QGuiApplication::setFont(font);
    } else {
        startupLog(QStringLiteral("Qt/QML : thème introuvable, police système conservée"));
    }
    engine.setInitialProperties(
        {{QStringLiteral("ownsService"), managedPid > 0}, {QStringLiteral("reusedService"), reusedService}});
    engine.loadFromModule("SCMixer.Desktop", "Main");
    if (engine.rootObjects().isEmpty()) {
        const QString message = QStringLiteral("Qt/QML : le module SCMixer.Desktop/Main ne s'est pas chargé.");
        startupLog(message);
        if (checking) {
            fprintf(stderr, "%s\n", qPrintable(message));
            return 1;
        }
        showStartupFailure(message);
        return 1;
    }
    auto *mainWindow = qobject_cast<QWindow *>(engine.rootObjects().first());
    QObject::connect(
        &presets, &Presets::previewRequested, &engine,
        [&, mainWindow, theme](const QString &name, const QByteArray &profile, const QString &revision,
                               const QString &id) {
            if (!theme || !mainWindow) {
                QMessageBox::warning(nullptr, QStringLiteral("Aperçu Mixer"),
                                     QStringLiteral("Aperçu indisponible · Vérifiez l’installation du thème SCMixer."));
                return;
            }
            auto openSheet = [&store, &dspLibrary, mainWindow](const QString &scope, const QString &stage,
                                                               const QString &field) {
                auto parameters = store.parameters();
                if (scope == "lane") {
                    const auto effects = parameters.value("source").toMap().value("lp").toMap().value("scDsp").toMap();
                    if (std::none_of(effects.cbegin(), effects.cend(),
                                     [&](const QVariant &entry) { return entry.toMap().value("id") == stage; }))
                        return false;
                } else if (scope == "synthdef") {
                    // Internal SynthDefs (dictionary section Moteur), keyed by their full name.
                    if (parameters.value("internalSynthDefs").toMap().value(stage).toMap().isEmpty())
                        return false;
                } else {
                    auto descriptor = parameters.value(scope).toMap();
                    for (const auto &part : stage.split('/'))
                        descriptor = descriptor.value(part).toMap();
                    if (descriptor.isEmpty())
                        return false;
                }
                emit dspLibrary.sheetRequested(
                    {{"stageRef", QVariantMap{{"scope", scope}, {"stage", stage}}}, {"highlightedField", field}});
                mainWindow->raise();
                mainWindow->requestActivate();
                return true;
            };
            auto preview = new MixerPreview(
                name, profile, theme, openSheet, revision,
                [&log](const QString &message) {
                    startupLog(message);
                    log.reportError(message);
                },
                [&api, id](MixerPreview::ModelAction action, QObject *owner, const QVariantMap &body,
                           ApiClient::Callback done) {
                    const auto route = action == MixerPreview::ModelAction::Save ? ApiRoutes::putModelsByIdLayout(id)
                        : action == MixerPreview::ModelAction::Export            ? ApiRoutes::postModelsByIdExport(id)
                        : action == MixerPreview::ModelAction::Build             ? ApiRoutes::postModelsByIdBuild(id)
                        : action == MixerPreview::ModelAction::Models            ? ApiRoutes::getModels()
                        : action == MixerPreview::ModelAction::Model
                        ? ApiRoutes::getModelsById(body.value("id").toString())
                        : action == MixerPreview::ModelAction::Github     ? ApiRoutes::getGithub()
                        : action == MixerPreview::ModelAction::GithubSave ? ApiRoutes::putGithub()
                        : action == MixerPreview::ModelAction::PublicInterface
                        ? ApiRoutes::editCircuitPublicInterface(id)
                        : action == MixerPreview::ModelAction::PublishPanel
                        ? ApiRoutes::publishComponentPresentation(id, body.value("componentId").toString())
                        : action == MixerPreview::ModelAction::ReadComponent
                        ? ApiRoutes::readCircuitComponent(id, body.value("componentId").toString())
                        : action == MixerPreview::ModelAction::ApplyPanel
                        ? ApiRoutes::applyComponentPresentation(id, body.value("componentId").toString())
                        : ApiRoutes::putModelsByIdExecutable(id);
                    const bool reads = action == MixerPreview::ModelAction::Models
                        || action == MixerPreview::ModelAction::Model || action == MixerPreview::ModelAction::Github
                        || action == MixerPreview::ModelAction::ReadComponent;
                    auto payload = body;
                    if (action == MixerPreview::ModelAction::PublishPanel
                        || action == MixerPreview::ModelAction::ApplyPanel)
                        payload.remove("componentId");
                    api.request(route, owner, std::move(done), reads ? QVariantMap{} : payload);
                });
            preview->observeModel(api, id);
            preview->setAttribute(Qt::WA_DeleteOnClose);
            preview->setAttribute(Qt::WA_QuitOnClose, false);
            QObject::connect(mainWindow, &QObject::destroyed, preview, &QObject::deleteLater);
            preview->show();
        });
    startupLog(QStringLiteral("Qt/QML : fenêtre chargée"));
    if (checking) {
        fprintf(stdout, "Qt/QML : fenêtre chargée\n");
        return 0;
    }
    QObject::connect(&api, &ApiClient::connectionStatusChanged, &app, [&api]() {
        if (api.isConnected())
            startupLog(QStringLiteral("API Node : connexion établie"));
        else if (!api.connectionError().isEmpty())
            startupLog(QStringLiteral("API Node : ") + api.connectionError());
    });
    api.start();
    if (parser.isSet(capture))
        captureTabs(&engine, &api, &store, &processing, parser.value(capture));
    const int code = app.exec();
    if (managedPid > 0) {
        // Arrêt du service par son lanceur : SuperCollider d'abord (POST /api/engine/stop), puis Node.
        QProcess stop;
        stop.setProgram(QStringLiteral("node"));
        stop.setArguments(
            {QStringLiteral("tools/engine-launcher.mjs"), QStringLiteral("desktop-stop"), QString::number(managedPid)});
        stop.setWorkingDirectory(engineDir);
#ifdef Q_OS_WIN
        stop.setCreateProcessArgumentsModifier(
            [](QProcess::CreateProcessArguments *args) { args->flags |= CREATE_NO_WINDOW; });
#endif
        stop.setProcessChannelMode(QProcess::MergedChannels);
        stop.start();
        if (!stop.waitForFinished(20000) || stop.exitStatus() != QProcess::NormalExit || stop.exitCode() != 0)
            startupLog(QStringLiteral("Arrêt du service du moteur : ") + QString::fromUtf8(stop.readAll()).trimmed()
                       + stop.errorString());
    }
    return code;
}
