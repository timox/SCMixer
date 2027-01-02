#pragma once
#include <QtEndian>
#include <QTimer>
#include "ApiClient.h"
#include "MaquetteEditor.h"

// Window of a portable model: its maquette, saved in the engine, then its export and its build. The API owns the
// model, its revisions and its exports; the preview plays on a local copy of the sound parameters.
class MixerPreview : public QDialog
{
public:
    // Models lists them, Model reads the one named by "id" in the body: both serve the reuse of another maquette.
    // Github and GithubSave read and write the settings of the builds, common to every model.
    enum class ModelAction {
        Save,
        Export,
        Executable,
        Build,
        Models,
        Model,
        Github,
        GithubSave,
        PublicInterface,
        PublishPanel,
        ReadComponent,
        ApplyPanel
    };
    using ModelRequest = std::function<void(ModelAction, QObject *, const QVariantMap &, ApiClient::Callback)>;
    enum class Leave { Save, Discard, Stay };

private:
    ModelRequest requestModel;
    QString modelRevision, layoutRevision;
    QJsonObject executable, circuit;
    bool pending = false;
    bool exposing = false;
    std::optional<QJsonObject> exposureEvent;
    QString exposureRevision;
    quint64 exposureTicket = 0;
    std::function<void(const QString &)> finishExposure;
    bool conflicted = false;
    bool closing = false;
    // Maquette sent to the engine, until its event comes back: edits made meanwhile are not a conflict.
    std::optional<QJsonObject> sent;
    QByteArray sentIcon;
    QString synchronization;
    quint64 snapshotTicket = 0;
    std::function<void()> modelDisplayed, saveMaquette;
    MaquetteEditor *editor = nullptr;
    QStringList problems;
    QString modelName, modelId;
    QString sourceVersion;
    std::function<void(const QString &)> reportError;

    QVariantMap revisions() const { return {{"revision", modelRevision}, {"layoutRevision", layoutRevision}}; }
    bool unsaved() const { return editor && editor->document.dirty(); }
    // The maquette on screen is the one the engine holds for this revision.
    bool associated() const { return editor && !layoutRevision.isEmpty() && !unsaved(); }

    static QString installedVersion()
    {
        QFile file(QDir(QCoreApplication::applicationDirPath()).filePath("../engine/release.txt"));
        if (file.open(QIODevice::ReadOnly)) {
            const auto version = QString::fromUtf8(file.read(64)).trimmed();
            if (!version.isEmpty())
                return version;
        }
        return QCoreApplication::applicationVersion();
    }

    static QByteArray iconOf(const QJsonObject &maquette)
    {
        return QByteArray::fromBase64(maquette["icon"].toString().toLatin1());
    }

    // Circuit that cannot be compiled: its strips and their steps, without controls.
    QWidget *buildCircuit(const QJsonObject &presentation) const
    {
        auto body = new QWidget;
        auto container = new QVBoxLayout(body);
        auto columns = new QHBoxLayout;
        auto columnLabels = presentation["columnLabels"].toObject();
        auto stages = [](QVBoxLayout *layout, const QJsonArray &steps) {
            for (const auto &item : steps) {
                const auto stage = item.toObject();
                auto label = new QLabel(stage["label"].toString()
                                        + (stage["bypass"].toBool() ? tr(" · Contourné") : QString()));
                label->setTextFormat(Qt::PlainText);
                label->setWordWrap(true);
                layout->addWidget(label);
            }
        };
        auto inputs = circuit["columns"].toArray();
        for (qsizetype i = 0; i < inputs.size(); ++i) {
            const auto strip = inputs.at(i).toObject();
            auto box = new QGroupBox(columnLabels[QString::number(i)].toString(strip["name"].toString()));
            box->setObjectName("circuit-column");
            auto layout = new QVBoxLayout(box);
            layout->addWidget(new QLabel(tr("Première entrée %1").arg(strip["first"].toInt())));
            stages(layout, strip["steps"].toArray());
            layout->addStretch();
            columns->addWidget(box, 1);
        }
        container->addLayout(columns, 1);
        for (const auto &item : circuit["buses"].toArray()) {
            const auto bus = item.toObject();
            auto box = new QGroupBox(tr("Bus · %1").arg(bus["name"].toString()));
            auto layout = new QVBoxLayout(box);
            stages(layout, bus["steps"].toArray());
            container->addWidget(box);
        }
        for (const auto &item : circuit["outputs"].toArray()) {
            const auto output = item.toObject();
            auto box = new QGroupBox(output["name"].toString());
            box->setProperty("output", true);
            auto layout = new QVBoxLayout(box);
            stages(layout, output["steps"].toArray());
            container->addWidget(box);
        }
        return body;
    }

    static QString skin(QObject *theme)
    {
        QString css = QStringLiteral(
            "QWidget{background:@bgCanvas;color:@textPrimary;font:@fontSmallpx '@fontSans'}"
            "QGroupBox{border:1px solid @borderStrong;border-top:3px solid "
            "@accent;margin-top:@space2px;padding-top:@compactHeightpx;background:@bgSurface;font-weight:bold}"
            "QGroupBox[output=true]{border-top-color:@ok}"
            "QFrame[brickPanel=true]{border:1px solid "
            "@controlBorder;border-radius:@radiusSmallpx;background:@bgSurface}"
            "QFrame[brickPanel=true] QWidget{background:transparent}"

            "QGroupBox::title{top:@space2px;left:@space2px}"
            "QLabel,QSlider{background:transparent}"
            "QListWidget[mixerHeaders=true],QTabWidget::pane,QLineEdit,QTextBrowser{border:1px solid "
            "@controlBorder;background:@bgSurface}"
            "QListWidget[mixerHeaders=true]::item{border:1px solid "
            "@controlBorder;padding:@space2px;background:@bgRaised}"
            "QListWidget[mixerHeaders=true]::item:selected{border-color:@accent;color:@accent}"
            "QTabBar::tab{padding:@space1px @space2px;background:@bgRaised}"
            "QTabBar::tab:selected{background:@bgSurface;color:@accent}"
            "QTabBar::tab:focus,QLineEdit:focus{border:1px solid @focusRing}"
            "QLabel[numeric=true],QWidget[numeric=true]{font:@fontMonoNormalpx '@fontMono'}"
            "QPushButton{background:@bgRaised;border:1px solid "
            "@controlBorder;border-radius:@radiusSmallpx;padding:@space1px}"
            "QPushButton:checked{background:@accent;color:@onAccent}"
            "QPushButton:hover,QPushButton:focus{border-color:@focusRing}"
            "QProgressBar{border:0;background:@meterTrack}"
            "QSlider::groove:horizontal{height:@sliderTrackHeightpx;background:@borderStrong}"
            "QSlider::groove:vertical{width:@sliderTrackHeightpx;background:@borderStrong}"
            "QSlider::sub-page:horizontal,QSlider::add-page:vertical{background:@accent}"
            "QSlider::handle:horizontal{width:@sliderHandleSizepx;margin:-@space1px "
            "0;background:@accent;border-radius:@labelGappx}"
            "QSlider::handle:vertical{height:@sliderHandleSizepx;margin:0 "
            "-@space2px;background:@accent;border-radius:@labelGappx}"
            "QSlider:vertical{min-width:@controlHeightpx}"
            "QPushButton:disabled,QToolButton:disabled{color:@textDisabled}"
            "QToolButton{border:1px solid @controlBorder;border-radius:@radiusSmallpx;padding:@space1px}"
            "QToolButton:checked{border:2px solid @accent}"
            "QToolButton:hover,QToolButton:focus{border-color:@focusRing}"
            "QPushButton[primary=true]:enabled{background:@accent;color:@onAccent;font-weight:bold}"
            "QTreeWidget{border:1px solid @borderStrong;background:@bgPanel}"
            "QTreeWidget::item:selected{background:@bgHover;color:@textPrimary}"
            "QHeaderView::section{background:@bgRaised;border:0;padding:@space1px}"
            "#maquette-properties{background:@bgPanel}"
            "#maquette-up{border:0;background:transparent;color:@accent}"
            "#maquette-title{color:@textStrong;font:bold @fontPanelTitlepx '@fontSans'}"
            "#maquette-state,QLabel[strong=true]{font-weight:bold}"
            "QLabel[muted=true]{color:@textSecondary}"
            "#maquette-tab-error,#maquette-value-error{color:@stateDangerText}"
            "QLineEdit{border-radius:@radiusSmallpx;padding:@space1px;background:@bgInset}"
            "QTreeWidget QLineEdit{padding:0}"
            "QTreeWidget::indicator,QCheckBox::indicator{width:@space3px;height:@space3px;border:1px solid "
            "@controlBorder;border-radius:@radiusTagpx;background:@bgInset}"
            "QTreeWidget::indicator:checked,QCheckBox::indicator:checked{background:@accent;border-color:@accent}"
            "QTreeWidget::indicator:indeterminate{background:@bgHover;border-color:@accent}");
        for (const char *role :
             {"bgCanvas",         "textPrimary", "fontSmall",      "fontSans",      "borderStrong",
              "accent",           "space2",      "compactHeight",  "bgSurface",     "ok",
              "fontMonoNormal",   "fontMono",    "bgRaised",       "controlBorder", "radiusSmall",
              "space1",           "onAccent",    "focusRing",      "meterTrack",    "sliderTrackHeight",
              "sliderHandleSize", "labelGap",    "controlHeight",  "textDisabled",  "bgPanel",
              "bgHover",          "textStrong",  "fontPanelTitle", "textSecondary", "stateDangerText",
              "space3",           "radiusTag",   "bgInset"})
            css.replace(QString("@") + role, theme->property(role).toString());
        return css;
    }

    // Enter validates the field being typed: a dialog would also press its first button.
    void keyPressEvent(QKeyEvent *event) override
    {
        if (event->key() != Qt::Key_Return && event->key() != Qt::Key_Enter)
            QDialog::keyPressEvent(event);
    }
    void closeEvent(QCloseEvent *event) override
    {
        if (unsaved()) {
            // While the save asked by a first close is on its way, a second one waits for its answer.
            const auto choice = closing ? Leave::Stay : confirmLeave();
            if (choice == Leave::Save) {
                closing = true;
                saveMaquette();
            }
            if (choice != Leave::Discard) {
                event->ignore();
                return;
            }
        }
        event->accept();
    }

public:
    // Question asked when the window closes over unsaved edits. Replaced in the tests.
    std::function<Leave()> confirmLeave = [this] {
        QMessageBox box(QMessageBox::Question, tr("Maquette non enregistrée"),
                        conflicted ? tr("La maquette a changé ailleurs : vos modifications ne peuvent pas être "
                                        "enregistrées ici.")
                                   : tr("Enregistrer les modifications de la maquette avant de fermer ?"),
                        QMessageBox::NoButton, this);
        auto *keep = conflicted ? nullptr : box.addButton(tr("Enregistrer"), QMessageBox::AcceptRole);
        auto *discard = box.addButton(tr("Abandonner"), QMessageBox::DestructiveRole);
        auto *stay = box.addButton(tr("Continuer"), QMessageBox::RejectRole);
        box.setDefaultButton(keep ? keep : stay);
        box.setEscapeButton(stay);
        box.exec();
        return keep && box.clickedButton() == keep ? Leave::Save
            : box.clickedButton() == discard       ? Leave::Discard
                                                   : Leave::Stay;
    };
    // Escape closes like the window button: the question above protects the edits.
    void reject() override { close(); }

    void observeModel(ApiClient &api, const QString &id)
    {
        connect(&api, &ApiClient::eventReceived, this, [this, id](const QString &type, const QJsonObject &data) {
            if (type == "github.changed") {
                if (showTarget)
                    showTarget(data);
                if (githubDialog && githubChanged)
                    githubChanged(data);
            }
            if (type != "models.changed" || data["id"].toString() != id)
                return;
            ++snapshotTicket;
            applyModelChange(data);
        });
        auto reconnect = [this, &api, id] {
            const auto ticket = ++snapshotTicket;
            if (!api.isConnected()) {
                if (exposing)
                    finishExposure(tr("Connexion interrompue pendant l’exposition hôte."));
                // The engine that comes back counts its revisions from the start, and may have another destination.
                if (showTarget)
                    showTarget({});
                if (githubDialog && githubForget)
                    githubForget();
                synchronization
                    = tr("Connexion au moteur interrompue. La maquette sera resynchronisée à la reconnexion.");
                modelDisplayed();
                return;
            }
            synchronization = tr("Resynchronisation du modèle…");
            modelDisplayed();
            // Settings saved elsewhere during the outage.
            if (githubDialog && githubRead)
                githubRead();
            api.request(ApiRoutes::getModelsById(id), this, [this, ticket](const ApiClient::Result &result) {
                if (ticket != snapshotTicket)
                    return;
                if (!result.code.isEmpty()) {
                    synchronization = tr("Resynchronisation impossible · %1 · %2").arg(result.code, result.message);
                    if (reportError)
                        reportError(synchronization);
                    modelDisplayed();
                    return;
                }
                applyModelChange(QJsonObject::fromVariantMap(result.body.toMap()));
            });
        };
        connect(&api, &ApiClient::connectedChanged, this, reconnect);
        if (!api.isConnected())
            reconnect();
    }

    // Changes to the persisted model arrive on the engine event channel for every open editor.
    void applyModelChange(const QJsonObject &change)
    {
        synchronization.clear();
        const auto saved = change["maquette"].toObject();
        const auto next = saved["layoutRevision"].toString();
        const auto layout = saved["layout"].toObject();
        const auto icon = iconOf(saved);
        if (exposing && change["removed"].toBool()) {
            finishExposure(tr("Le modèle a été supprimé pendant l’exposition hôte."));
        }
        if (exposing && saved["revision"].toString() != modelRevision) {
            exposureEvent = change;
            if (!exposureRevision.isEmpty())
                finishExposure({});
            return;
        }
        if (change["removed"].toBool() || saved["revision"].toString() != modelRevision) {
            conflicted = true;
        } else {
            if (editor && sent && *sent == layout && sentIcon == icon) {
                // Our own save: edits made since it was sent stay unsaved.
                editor->document.saved(layout, icon);
                layoutRevision = next;
                sent.reset();
            } else if (editor && next != layoutRevision) {
                if (editor->document.matches(layout, icon)) {
                    editor->document.saved(layout, icon);
                    layoutRevision = next;
                } else if (unsaved())
                    conflicted = true;
                else {
                    layoutRevision = next;
                    editor->load(layout, icon);
                }
            }
            if (editor && editor->instances && change["circuit"].isObject())
                editor->instances->setHostInterface(change["circuit"]["publicInterface"].toObject());
            executable = change["executable"].toObject();
        }
        modelDisplayed();
        if (std::exchange(closing, closing && sent.has_value()) && associated())
            close();
    }

    MixerPreview(const QString &name, const QByteArray &profile, QObject *theme,
                 std::function<bool(QString, QString, QString)> openSheet, const QString &revision,
                 std::function<void(const QString &)> reportError, ModelRequest request)
        : requestModel(std::move(request))
        , modelRevision(revision)
        , modelName(name)
        , sourceVersion(installedVersion())
        , reportError(std::move(reportError))
    {
        setWindowTitle(tr("Préparer la maquette · %1").arg(name));
        setWindowFlag(Qt::WindowMinMaxButtonsHint);
        circuit = QJsonDocument::fromJson(profile).object();
        modelId = circuit["id"].toString();
        const auto saved = circuit["maquette"].toObject();
        layoutRevision = saved["layoutRevision"].toString();
        executable = circuit["executable"].toObject();
        for (const auto &problem : circuit["problems"].toArray())
            problems.append(problem.toString());
        setStyleSheet(skin(theme));
        const auto graph = circuit["portable"].toObject();
        const bool vst3 = circuit["deliveryTarget"] == "vst3";
        auto layout = new QVBoxLayout(this);

        // Top bar: what is edited, how it is shown, history, export, and one main action.
        auto bar = new QHBoxLayout;
        layout->addLayout(bar);
        auto title = new QLabel(name);
        title->setTextFormat(Qt::PlainText);
        title->setProperty("strong", true);
        bar->addWidget(title);
        auto delivery = new QLabel(vst3 ? tr("VST3") : tr("Standalone"));
        delivery->setObjectName("maquette-delivery-target");
        bar->addWidget(delivery);
        auto state = new QLabel;
        state->setObjectName("maquette-state");
        bar->addWidget(state);
        bar->addStretch(1);
        auto pair = [bar](const QString &first, const char *firstName, const QString &second, const char *secondName) {
            auto group = new QButtonGroup(bar);
            for (const auto &[text, name] : {std::pair{first, firstName}, std::pair{second, secondName}}) {
                auto button = new QPushButton(text);
                button->setObjectName(name);
                button->setCheckable(true);
                button->setChecked(text == first);
                group->addButton(button, text == first ? 0 : 1);
                bar->addWidget(button);
            }
            return group;
        };
        auto view = pair(tr("Surface"), "maquette-view-surface", tr("Réglages"), "maquette-view-settings");
        bar->addSpacing(theme->property("space3").toInt());
        auto detach = new QPushButton(tr("Détacher la surface"));
        detach->setObjectName("maquette-detach");
        detach->setCheckable(true);
        detach->setToolTip(tr("Ouvre la surface dans sa propre fenêtre, à côté de la structure et des propriétés"));
        bar->addWidget(detach);
        bar->addSpacing(theme->property("space3").toInt());
        auto mode = pair(tr("Modifier"), "maquette-mode-edit", tr("Essayer"), "maquette-mode-try");
        bar->addStretch(1);
        auto undo = new QPushButton(tr("Annuler"));
        undo->setObjectName("maquette-undo");
        undo->setToolTip(tr("Annuler la dernière modification (%1)")
                             .arg(QKeySequence(QKeySequence::Undo).toString(QKeySequence::NativeText)));
        auto redo = new QPushButton(tr("Rétablir"));
        redo->setObjectName("maquette-redo");
        redo->setToolTip(tr("Rétablir la modification annulée (%1)")
                             .arg(QKeySequence(QKeySequence::Redo).toString(QKeySequence::NativeText)));
        bar->addWidget(undo);
        bar->addWidget(redo);
        auto docs = new QPushButton(tr("Fiches DSP"));
        bar->addWidget(docs);
        auto exports = new QPushButton(tr("Exporter"));
        exports->setObjectName("maquette-export");
        bar->addWidget(exports);
        auto associate = new QPushButton(tr("Enregistrer la maquette"));
        associate->setObjectName("associate-mixer-layout");
        associate->setProperty("primary", true);
        bar->addWidget(associate);
        for (auto *button : findChildren<QPushButton *>())
            button->setAutoDefault(false);

        auto status = new QLabel;
        status->setObjectName("mixer-preview-status");
        status->setTextFormat(Qt::PlainText);
        status->setWordWrap(true);
        status->setTextInteractionFlags(Qt::TextSelectableByMouse);
        const auto errorStyle = "color:" + theme->property("stateDangerText").toString();
        auto errorMessage = [=](const QString &message) {
            status->setStyleSheet(errorStyle);
            status->setText(message);
            if (this->reportError)
                this->reportError(message);
        };

        if (graph["lanes"].toArray().isEmpty()) {
            auto area = new QScrollArea;
            area->setWidgetResizable(true);
            area->setWidget(buildCircuit(saved["layout"].toObject()));
            layout->addWidget(area, 1);
        } else {
            QStringList strips;
            for (const auto &column : circuit["columns"].toArray())
                strips << column.toObject()["name"].toString();
            editor = new MaquetteEditor({theme, graph, circuit["portableEq"].toObject(), modelName, sourceVersion,
                                         circuit["proposal"].toObject(), openSheet, circuit["circuit"].toBool(),
                                         circuit["parameterSlots"].toArray(), circuit["publicInterface"].toObject()},
                                        circuit["bricks"].toArray(), strips);
            editor->message = errorMessage;
            if (const auto missing = circuit["omittedMeasures"].toArray(); !missing.isEmpty()) {
                QStringList names;
                for (const auto &point : missing)
                    names << point.toString();
                auto *warning = new QLabel(tr("Sondes non reprises dans la proposition · %1. Vérifiez le point, la "
                                              "paire ou la limite de mesures.")
                                               .arg(names.join(", ")));
                warning->setTextFormat(Qt::PlainText);
                warning->setWordWrap(true);
                layout->addWidget(warning);
            }
            layout->addWidget(editor, 1);
        }

        auto menu = new QMenu(docs);
        menu->setObjectName("mixer-dsp-menu");
        docs->setMenu(menu);
        // One entry per processing family of the graph, with the sheet reference published by the engine.
        QSet<QString> listed;
        for (const auto &lane : graph["lanes"].toArray())
            for (const auto &item : lane.toObject()["ops"].toArray()) {
                const auto op = item.toObject();
                const auto ref = op["sheet"].toObject();
                if (ref.isEmpty() || listed.contains(op["family"].toString()))
                    continue;
                listed.insert(op["family"].toString());
                menu->addAction(op["familyName"].toString(),
                                [=, label = op["familyName"].toString(), scope = ref["scope"].toString(),
                                 stage = ref["stage"].toString()] {
                                    if (!openSheet(scope, stage, {}))
                                        errorMessage(tr("Fiche %1 indisponible · Vérifiez la connexion au moteur et le "
                                                        "dictionnaire DSP.")
                                                         .arg(label));
                                });
            }

        auto actions = new QMenu(exports);
        exports->setMenu(actions);
        auto save = actions->addAction(tr("Exporter le JSON…"));
        save->setObjectName("export-portable-json");
        actions->addSection(tr("GitHub Actions"));
        // The engine launches the build through the GitHub API with a compact model: the workflow form accepts at
        // most 65,535 characters, less than an indented export.
        auto launch = actions->addAction(vst3 ? tr("Déposer ou mettre à jour le modèle et compiler le VST3…")
                                              : tr("Lancer la compilation Windows"));
        launch->setObjectName("launch-portable-build");
        auto verifyAudio = actions->addAction(tr("Qualifier l’audio pendant la compilation"));
        verifyAudio->setObjectName("verify-portable-audio");
        verifyAudio->setCheckable(true);
        // Repository and branch the engine would dispatch to, read each time the menu opens. A build carries what was
        // shown here: the engine refuses it when its settings have changed since.
        auto target = std::make_shared<QJsonObject>();
        auto destination = new QAction(this);
        destination->setObjectName("github-target");
        destination->setEnabled(false);
        actions->insertAction(launch, destination);
        const auto runsTitle = vst3 ? tr("Ouvrir les compilations VST3") : tr("Ouvrir la compilation Windows");
        auto opened = actions->addAction(runsTitle, this, [=] {
            if (!QDesktopServices::openUrl(QUrl(target->value("runs").toString())))
                errorMessage(tr("Impossible d’ouvrir GitHub Actions dans le navigateur."));
        });
        opened->setObjectName("open-portable-runs");
        // Portables somebody chose to publish, in the same repository. Not to be confused with the trials of Actions.
        auto published = new QAction(
            vst3 ? tr("Télécharger les installeurs VST3 publiés…") : tr("Télécharger les portables publiés…"), this);
        published->setObjectName("open-portable-releases");
        connect(published, &QAction::triggered, this, [=] {
            if (!QDesktopServices::openUrl(QUrl(target->value("releases").toString())))
                errorMessage(tr("Impossible d’ouvrir les versions publiées dans le navigateur."));
        });
        // A visible fabrication step shares the very same actions and transport
        // as the export menu. A request never launches against an unread target.
        auto *fabrication = new QHBoxLayout;
        layout->addLayout(fabrication);
        auto *targetLabel = new QLabel(tr("Destination de fabrication inconnue"));
        targetLabel->setObjectName("fabrication-target");
        targetLabel->setWordWrap(true);
        fabrication->addWidget(targetLabel, 1);
        auto *directBuild = new QPushButton(vst3 ? tr("Fabriquer le VST3…") : tr("Fabriquer le portable…"));
        directBuild->setObjectName("fabrication-launch");
        fabrication->addWidget(directBuild);
        auto *directRuns = new QToolButton;
        directRuns->setObjectName("fabrication-runs");
        directRuns->setDefaultAction(opened);
        fabrication->addWidget(directRuns);
        auto readingTarget = std::make_shared<bool>(false);
        auto enableDirect = [=] {
            directBuild->setEnabled(launch->isEnabled() && !*readingTarget);
        };
        connect(launch, &QAction::changed, this, enableDirect);
        enableDirect();
        actions->setToolTipsVisible(true);
        showTarget = [=](const QJsonObject &settings) {
            *target = settings;
            const auto repository = settings["repository"].toString();
            // Pages of the repository shown, and nothing else: no other site, no account nor parameter in the address.
            auto valid = [&](const char *field, const QString &path) {
                return !repository.isEmpty()
                    && settings[QLatin1String(field)].toString() == "https://github.com/" + repository + path;
            };
            const bool known = valid("runs", "/actions/workflows/portable.yml")
                || (vst3 && valid("runs", "/actions/workflows/vst3.yml"));
            if (known && vst3)
                target->insert("runs", "https://github.com/" + repository + "/actions/workflows/vst3.yml");
            opened->setEnabled(known);
            published->setEnabled(valid("releases", "/releases"));
            published->setToolTip(published->isEnabled() ? tr("Versions publiées dans %1").arg(repository)
                                                         : tr("Dépôt inconnu"));
            destination->setToolTip(settings["official"].toBool()
                                        ? tr("Dépôt officiel et public : le ZIP, avec le modèle et les sources, peut "
                                             "être téléchargé par les "
                                             "utilisateurs GitHub connectés. Pour un modèle confidentiel, choisissez "
                                             "votre copie privée dans "
                                             "Réglages GitHub…")
                                        : QString());
            destination->setText(settings.isEmpty()
                                     ? tr("Destination inconnue")
                                     : tr("Vers %1 · branche %2").arg(repository, settings["ref"].toString())
                                         + (settings["official"].toBool() ? tr(" · dépôt public") : QString()));
            targetLabel->setText(destination->text());
        };
        showTarget({});
        const auto readTarget = [=](std::function<void(bool)> done) {
            if (*readingTarget)
                return;
            *readingTarget = true;
            enableDirect();
            destination->setText(tr("Lecture de la destination…"));
            targetLabel->setText(destination->text());
            requestModel(ModelAction::Github, this, {}, [=](const ApiClient::Result &result) {
                *readingTarget = false;
                enableDirect();
                // Saved elsewhere since this read left: the event already gave the newer destination.
                if (result.code.isEmpty()
                    && result.body.toMap()["revision"].toInt() < target->value("revision").toInt())
                    showTarget(*target);
                else
                    showTarget(result.code.isEmpty() ? QJsonObject::fromVariantMap(result.body.toMap())
                                                     : QJsonObject());
                if (!result.code.isEmpty())
                    errorMessage(tr("%1 · %2").arg(result.code, result.message));
                if (done)
                    done(result.code.isEmpty() && !target->value("repository").toString().isEmpty());
            });
        };
        connect(actions, &QMenu::aboutToShow, this, [=] { readTarget({}); });
        connect(directBuild, &QPushButton::clicked, this, [=] {
            readTarget([=](bool known) {
                if (known)
                    launch->trigger();
            });
        });
        auto import = actions->addAction(tr("Associer un build…"));
        actions->addSection(vst3 ? tr("Plugins publiés") : tr("Portables publiés"));
        actions->addAction(published);
        actions->addSeparator();
        auto github = actions->addAction(tr("Réglages GitHub…"), this, [this, theme] { openGithub(theme); });
        github->setObjectName("github-settings");
        if (vst3)
            for (auto *action : {verifyAudio, import})
                action->setVisible(false);

        auto foot = new QHBoxLayout;
        layout->addLayout(foot);
        foot->addWidget(status, 1);
        auto room = new QLabel;
        room->setObjectName("maquette-room");
        room->setProperty("numeric", true);
        foot->addWidget(room);
        auto build = new QLabel;
        build->setObjectName("maquette-build");
        foot->addWidget(build);
        QLineEdit *pluginName = nullptr;
        if (vst3) {
            build->setText(tr("Nom VST3"));
            pluginName = new QLineEdit(circuit["vst3Name"].toString(modelName));
            pluginName->setObjectName("vst3-public-name");
            pluginName->setAccessibleName(build->text());
            pluginName->setMaxLength(60);
            pluginName->setToolTip(tr("Nom du plugin et de son dossier pour cet export. Lettres sans accents, "
                                      "chiffres, espaces, _ et -. Le nom local est conservé."));
            build->setBuddy(pluginName);
            foot->addWidget(pluginName);
        }
        const auto showBuild = [this, build, vst3] {
            if (vst3)
                return;
            build->setText(executable.isEmpty()
                               ? tr("Exécutable · aucun build associé")
                               : tr("Exécutable · %1 · %2%3")
                                     .arg(executable["executable"].toString(), executable["version"].toString(),
                                          executable["current"].toBool() ? QString() : tr(" · révision précédente")));
        };
        const auto warnColor = "color:" + theme->property("warn").toString();
        const auto okColor = "color:" + theme->property("ok").toString();
        // Buttons and texts that follow the document. The status line keeps the last answer until the state changes.
        auto stateKey = std::make_shared<QString>();
        auto updateStatus = [=] {
            const auto error = compatibilityError();
            const bool ready = !pending && synchronization.isEmpty() && !conflicted;
            associate->setEnabled(ready && editor && !associated());
            save->setEnabled(ready && error.isEmpty() && associated());
            launch->setEnabled(save->isEnabled());
            import->setEnabled(save->isEnabled());
            exports->setToolTip(save->isEnabled() ? QString() : tr("Disponible une fois la maquette enregistrée"));
            state->setText(!editor            ? tr("Circuit non compilable")
                               : conflicted   ? tr("Conflit")
                               : associated() ? tr("Enregistrée")
                               : unsaved()    ? tr("Modifications non enregistrées")
                                              : tr("Jamais enregistrée"));
            state->setStyleSheet(associated() && !conflicted ? okColor : warnColor);
            const bool table = editor && editor->tableShown();
            view->button(table ? 1 : 0)->setChecked(true);
            mode->button(editor && !editor->isEditing() ? 1 : 0)->setChecked(true);
            detach->setEnabled(editor);
            detach->setChecked(editor && editor->isDetached());
            for (auto *group : {view, mode})
                for (auto *button : group->buttons())
                    button->setEnabled(editor);
            undo->setEnabled(editor && editor->document.canUndo());
            redo->setEnabled(editor && editor->document.canRedo());
            if (const auto size = editor ? editor->neededSize() : QSize(); size.isValid() && !size.isEmpty()) {
                const auto place = editor->availableSize();
                const bool fits = size.height() <= place.height() && size.width() <= place.width();
                room->setStyleSheet(fits ? okColor : warnColor);
                room->ensurePolished();
                const auto roomText = vst3 ? tr("%1 · %2 × %3 px · place dans l’éditeur %4 × %5%6")
                                           : tr("%1 · %2 × %3 px · place dans le portable %4 × %5%6");
                room->setText(roomText.arg(editor->pageName())
                                  .arg(size.width())
                                  .arg(size.height())
                                  .arg(place.width())
                                  .arg(place.height())
                                  .arg(fits ? QString() : tr(" · il faudra défiler")));
                room->setToolTip(
                    tr("Place minimale de l’onglet affiché, et place qu’il trouve à l’ouverture du portable, "
                       "configuration audio dépliée."));
            } else
                room->clear();
            const auto key = QString("%1|%2|%3|%4|%5")
                                 .arg(conflicted)
                                 .arg(synchronization, error)
                                 .arg(associated())
                                 .arg(unsaved());
            if (key == *stateKey)
                return;
            *stateKey = key;
            status->setStyleSheet({});
            status->setText(
                conflicted
                    ? tr("Le modèle ou sa maquette a changé. Vos modifications restent affichées ici, sans pouvoir "
                         "être enregistrées. Rouvrez la maquette depuis la liste des modèles.")
                    : !synchronization.isEmpty() ? synchronization
                    : !error.isEmpty()           ? error
                    : associated()               ? tr("Maquette associée à cette révision. Export disponible.")
                    : unsaved()                  ? tr("Enregistrez la maquette pour l’exporter.")
                                : tr("Vérifiez les commandes et les constantes, puis enregistrez la maquette."));
        };
        modelDisplayed = [=] {
            showBuild();
            updateStatus();
        };
        auto perform = [=](ModelAction action, const QVariantMap &body, const QString &progress,
                           std::function<void(QJsonObject)> done) {
            pending = true;
            updateStatus();
            status->setStyleSheet({});
            status->setText(progress);
            requestModel(action, this, body, [=](const ApiClient::Result &result) {
                pending = false;
                updateStatus();
                if (!result.code.isEmpty()) {
                    closing = false;
                    sent.reset();
                    errorMessage(tr("%1 · %2").arg(result.code, result.message));
                    if (result.code == "GITHUB_TOKEN_MISSING")
                        openGithub(theme);
                    return;
                }
                // The list of models is an array: it travels under one key.
                done(action == ModelAction::Models
                         ? QJsonObject{{"models", QJsonArray::fromVariantList(result.body.toList())}}
                         : QJsonObject::fromVariantMap(result.body.toMap()));
            });
        };
        if (editor && editor->instances) {
            finishExposure = [=](const QString &failure) {
                pending = exposing = false;
                const auto event = std::exchange(exposureEvent, {});
                const auto revision = std::exchange(exposureRevision, {});
                editor->instances->setHostPending(false);
                if (!failure.isEmpty() || (event && (*event)["circuit"]["revision"].toString() != revision)) {
                    conflicted = true;
                    if (event)
                        applyModelChange(*event);
                    modelDisplayed();
                    errorMessage(failure.isEmpty()
                                     ? tr("Révision de l’événement d’exposition différente de la commande.")
                                     : failure);
                    return;
                }
                if (event) {
                    modelRevision = revision;
                    layoutRevision.clear();
                    editor->document.saved({}, {});
                    editor->instances->setHostInterface((*event)["circuit"]["publicInterface"].toObject(), true);
                    applyModelChange(*event);
                }
                modelDisplayed();
            };
            editor->instances->expose = [=](QJsonValue parameters) {
                if (pending || conflicted || !synchronization.isEmpty()) {
                    errorMessage(tr("Une autre opération est en cours ou le modèle n’est plus synchronisé."));
                    return;
                }
                if (!layoutRevision.isEmpty()
                    && QMessageBox::question(
                           this, tr("Exposition hôte"),
                           tr("L’exposition modifie la révision du circuit. La maquette restera un brouillon à "
                              "enregistrer explicitement pour cette révision. Continuer ?"))
                        != QMessageBox::Yes)
                    return;
                exposing = true;
                exposureEvent.reset();
                exposureRevision.clear();
                const auto ticket = ++exposureTicket;
                pending = true;
                editor->instances->setHostPending(true);
                modelDisplayed();
                status->setText(tr("Enregistrement de l’exposition hôte…"));
                requestModel(ModelAction::PublicInterface, this,
                             {{"revision", modelRevision}, {"parameters", parameters.toVariant()}},
                             [=](const ApiClient::Result &result) {
                                 if (!exposing || ticket != exposureTicket)
                                     return;
                                 if (!result.code.isEmpty()) {
                                     finishExposure(tr("%1 · %2").arg(result.code, result.message));
                                     return;
                                 }
                                 const auto value = QJsonObject::fromVariantMap(result.body.toMap());
                                 const auto revision = value["revision"].toString();
                                 if (revision.isEmpty() || value["id"].toString() != modelId) {
                                     finishExposure(tr("Révision d’exposition non confirmée."));
                                     return;
                                 }
                                 exposureRevision = revision;
                                 if (exposureEvent || revision == modelRevision) {
                                     finishExposure({});
                                     return;
                                 }
                                 QTimer::singleShot(5000, this, [=] {
                                     if (exposing && ticket == exposureTicket)
                                         finishExposure(tr("Événement d’exposition non reçu dans le délai imparti."));
                                 });
                             });
            };
            editor->instances->publishPanel = [=](QString instance, QString element, QString title) {
                if (!associated() || pending || conflicted) {
                    errorMessage(tr("Enregistrez la maquette avant de publier le panneau."));
                    return;
                }
                auto request = revisions();
                request.insert("componentId", instance);
                request.insert("elementId", element);
                request.insert("name", title);
                perform(ModelAction::PublishPanel, request, tr("Publication du panneau…"),
                        [=](const QJsonObject &value) {
                            status->setText(tr("Présentation publiée · %1").arg(value["id"].toString()));
                        });
            };
            editor->instances->applyPanel = [=](QString instance, int page, int cell) {
                if (!associated() || pending || conflicted || !synchronization.isEmpty()) {
                    errorMessage(tr("Enregistrez la maquette avant d’insérer un panneau publié."));
                    return;
                }
                const auto requested = revisions();
                // Reading the selected definition is a user action, not an
                // automatic reload after a mutation.
                perform(ModelAction::ReadComponent, {{"componentId", instance}}, tr("Présentations publiées…"),
                        [=](const QJsonObject &value) {
                            if (!associated() || conflicted || requested != revisions()) {
                                errorMessage(tr("Le circuit ou la maquette a changé pendant la sélection."));
                                return;
                            }
                            const auto definition = value["definition"].toObject();
                            QStringList names, ids;
                            for (const QJsonValue asset : definition["presentations"].toArray()) {
                                const auto id = asset["id"].toString();
                                names << asset["name"].toString() + " · " + id;
                                ids << id;
                            }
                            if (names.isEmpty()) {
                                errorMessage(tr("Aucun panneau publié pour cette définition et révision."));
                                return;
                            }
                            bool ok = false;
                            const auto name = QInputDialog::getItem(this, tr("Insérer une présentation"), tr("Panneau"),
                                                                    names, 0, false, &ok);
                            const int chosen = names.indexOf(name);
                            if (!ok || chosen < 0)
                                return;
                            if (!associated() || pending || conflicted || requested != revisions()) {
                                errorMessage(tr("Le circuit ou la maquette a changé pendant la sélection."));
                                return;
                            }
                            auto request = revisions();
                            request.insert("componentId", instance);
                            request.insert("presentationId", ids.at(chosen));
                            request.insert("page", page);
                            request.insert("cell", cell);
                            perform(ModelAction::ApplyPanel, request, tr("Insertion de la présentation…"),
                                    [=](const QJsonObject &value) {
                                        if (value["revision"].toString() != modelRevision)
                                            errorMessage(tr("Révision du panneau non confirmée."));
                                    });
                        });
            };
        }
        const auto deliveryRequest = [=] {
            auto request = revisions();
            if (!sourceVersion.isEmpty())
                request.insert("scmixerVersion", sourceVersion);
            if (pluginName)
                request.insert("vst3Name", pluginName->text());
            return request;
        };
        auto validated = [=](std::function<void(QByteArray)> use) {
            if (!associated() || pending || conflicted || !synchronization.isEmpty() || !compatibilityError().isEmpty())
                return;
            const auto check = deliveryRequest();
            perform(ModelAction::Export, check, tr("Validation du modèle et de la maquette…"),
                    [=](const QJsonObject &value) {
                        const auto ref = value["model"].toObject();
                        if (value["format"].toString() != "scmixer.mixer.v3"
                            || (value["deliveryTarget"] == "vst3") != vst3
                            || (vst3 && value["modelName"].toString() != check.value("vst3Name").toString())
                            || ref["revision"].toString() != modelRevision
                            || ref["layoutRevision"].toString() != layoutRevision || !value["graph"].isObject()) {
                            errorMessage(tr("Le moteur n’a pas renvoyé un export validé pour cette révision."));
                            return;
                        }
                        use(QJsonDocument(value).toJson());
                    });
        };
        connect(launch, &QAction::triggered, this, [=] {
            if (*readingTarget || !associated() || pending || conflicted || !synchronization.isEmpty()
                || !compatibilityError().isEmpty())
                return;
            auto request = deliveryRequest();
            if (!vst3)
                request.insert("verifyAudio", verifyAudio->isChecked());
            const auto repository = target->value("repository").toString(), ref = target->value("ref").toString();
            if (repository.isEmpty()) {
                errorMessage(
                    tr("Destination inconnue, rien n’a été envoyé. Demandez la fabrication pour la consulter."));
                return;
            }
            request.insert("target", QVariantMap{{"repository", repository}, {"ref", ref}});
            if (vst3
                && QMessageBox::question(
                       this, tr("Dépôt du modèle VST3"),
                       tr("Créer ou remplacer vst/%1/model.json dans %2, branche %3, après "
                          "validation du plugin ? Le fichier restera dans l’historique Git.")
                           .arg(request.value("vst3Name").toString().toHtmlEscaped(), repository, ref),
                       QMessageBox::Yes | QMessageBox::No, QMessageBox::No)
                    != QMessageBox::Yes)
                return;
            perform(ModelAction::Build, request, tr("Envoi du modèle à %1, branche %2…").arg(repository, ref),
                    [=](const QJsonObject &value) {
                        const auto id = value["request"].toString();
                        if (id.isEmpty()) {
                            errorMessage(tr("Le moteur n’a pas confirmé la compilation."));
                            return;
                        }
                        status->setText(tr("Compilation demandée à %1 (%2, %3 caractères) · Suivez-la avec "
                                           "%4.")
                                            .arg(value["repository"].toString(repository))
                                            .arg(id)
                                            .arg(value["characters"].toInt())
                                            .arg(runsTitle));
                    });
        });
        saveMaquette = [=] {
            // Read again rather than on the button: a close may come before the button has followed the edit.
            if (!editor || associated() || pending || conflicted || !synchronization.isEmpty()) {
                closing = false;
                return;
            }
            auto draft = revisions();
            sent = editor->document.layout();
            sentIcon = editor->document.icon();
            draft.insert("layout", sent->toVariantMap());
            draft.insert("icon", QString::fromLatin1(sentIcon.toBase64()));
            perform(ModelAction::Save, draft, tr("Enregistrement de la maquette…"), [=](const QJsonObject &value) {
                const auto revision = value["layoutRevision"].toString();
                if (value["revision"].toString() != modelRevision || revision.isEmpty()) {
                    closing = false;
                    errorMessage(tr("Le moteur n’a pas confirmé la révision enregistrée."));
                    return;
                }
                if (layoutRevision != revision && !conflicted)
                    status->setText(tr("Maquette enregistrée. En attente de l’événement du moteur."));
            });
        };
        connect(associate, &QPushButton::clicked, this, [this] { saveMaquette(); });
        connect(import, &QAction::triggered, this, [=] {
            const auto path = QFileDialog::getOpenFileName(this, tr("Choisir le build.json du portable"), {},
                                                           tr("Métadonnées du build (*.json)"));
            if (path.isEmpty())
                return;
            QFile file(path);
            if (!file.open(QIODevice::ReadOnly)) {
                errorMessage(tr("Lecture du build impossible · %1").arg(file.errorString()));
                return;
            }
            if (file.size() > 64 * 1024) {
                errorMessage(tr("Les métadonnées du build dépassent 64 Kio."));
                return;
            }
            const auto metadata = QJsonDocument::fromJson(file.readAll());
            if (!metadata.isObject()) {
                errorMessage(tr("Métadonnées de build invalides · Choisissez build.json."));
                return;
            }
            perform(ModelAction::Executable, metadata.object().toVariantMap(), tr("Vérification du build…"),
                    [=](const QJsonObject &value) {
                        if (executable["version"] != value["version"] && !conflicted)
                            status->setText(tr("Build enregistré. En attente de l’événement du moteur."));
                    });
        });
        connect(save, &QAction::triggered, this, [=] {
            auto dialog = new QFileDialog(this, tr("Exporter le modèle"));
            dialog->setAttribute(Qt::WA_DeleteOnClose);
            dialog->setAcceptMode(QFileDialog::AcceptSave);
            dialog->setDefaultSuffix("json");
            dialog->setNameFilter(tr("Fichier Mixer (*.json)"));
            dialog->selectFile(vst3 ? "VST3.scmixer.json" : "Mixer.scmixer.json");
            connect(dialog, &QFileDialog::fileSelected, this, [=](const QString &path) {
                validated([=](const QByteArray &bytes) {
                    const auto error = writeBytes(path, bytes);
                    if (error.isEmpty())
                        status->setText(tr("Fichier validé et enregistré · %1").arg(path));
                    else
                        errorMessage(tr("Échec de l’export · %1 · %2").arg(path, error));
                });
            });
            dialog->open();
        });
        if (editor) {
            editor->changed = updateStatus;
            connect(view, &QButtonGroup::idClicked, this, [this](int id) {
                if (id && !editor->isEditing())
                    editor->setEditing(true);
                editor->showTable(id == 1);
            });
            connect(detach, &QPushButton::clicked, this, [this](bool on) { editor->detach(on); });
            connect(mode, &QButtonGroup::idClicked, this, [this](int id) { editor->setEditing(id == 0); });
            connect(undo, &QPushButton::clicked, this, [this] { editor->undo(); });
            connect(redo, &QPushButton::clicked, this, [this] { editor->redo(); });
            connect(new QShortcut(QKeySequence::Undo, this), &QShortcut::activated, this, [this] { editor->undo(); });
            connect(new QShortcut(QKeySequence::Redo, this), &QShortcut::activated, this, [this] { editor->redo(); });
            // Another maquette is read once, when it is chosen: the list is not kept.
            auto adopt = [=](const QString &id, const QString &from) {
                perform(ModelAction::Model, {{"id", id}}, tr("Lecture de la maquette de « %1 »…").arg(from),
                        [=](const QJsonObject &model) {
                            if (model["maquette"]["layoutRevision"].toString().isEmpty()) {
                                errorMessage(tr("Le modèle « %1 » n’a pas de maquette enregistrée.").arg(from));
                                return;
                            }
                            const auto result = editor->adopt(model);
                            status->setText(
                                tr("Maquette de « %1 » · %2 traitement(s) repris, %3 absent(s) de ce modèle%4")
                                    .arg(from)
                                    .arg(result.taken)
                                    .arg(result.ignored)
                                    .arg(result.overflow
                                             ? tr(" · %1 placé(s) dans Mixeur, faute d’onglet").arg(result.overflow)
                                             : QString()));
                        });
            };
            editor->adoptRequested = [=] {
                if (pending)
                    return;
                perform(ModelAction::Models, {}, tr("Lecture des modèles…"), [=](const QJsonObject &answer) {
                    auto choices = new QMenu(this);
                    choices->setObjectName("maquette-models");
                    choices->setAttribute(Qt::WA_DeleteOnClose);
                    for (const auto &item : answer["models"].toArray()) {
                        const auto id = item.toObject()["id"].toString(), other = item.toObject()["name"].toString();
                        if (id != modelId && (item.toObject()["deliveryTarget"] == "vst3") == vst3)
                            choices->addAction(other, this, [=] { adopt(id, other); });
                    }
                    if (choices->isEmpty()) {
                        delete choices;
                        errorMessage(tr("Aucun autre modèle enregistré."));
                        return;
                    }
                    status->setText(tr("Choisissez le modèle dont reprendre la maquette."));
                    choices->popup(QCursor::pos());
                });
            };
            editor->load(saved["layout"].toObject(), iconOf(saved));
        }
        showBuild();
        // A different monitor may change the result, even if the preset is already associated.
        winId();
        connect(windowHandle(), &QWindow::screenChanged, this, updateStatus);
        updateStatus();
        resize(QSize(1600, 940).boundedTo(screen()->availableGeometry().size() * 0.94));
    }
    QString compatibilityError() const
    {
        if (!editor)
            return problems.isEmpty() ? tr("Compilation audio indisponible pour ce circuit.") : problems.join("\n");
        if (!editor->surface()->coversControls())
            return tr("Couverture incomplète · Un contrôle du gabarit Mixer est manquant ou dupliqué.");
        const auto available = screen()->availableGeometry().size();
        const auto needed = editor->surface()->minimumSizeHint();
        if (needed.width() > available.width() || needed.height() > available.height())
            return tr("La surface Mixer nécessite %1 × %2 pixels logiques. Écran disponible · %3 × %4.")
                .arg(needed.width())
                .arg(needed.height())
                .arg(available.width())
                .arg(available.height());
        return {};
    }

private:
    QPointer<QDialog> githubDialog;
    // Called only while the dialog is open, and replaced by the next one: settings published by the engine, and their
    // reading after an outage.
    std::function<void(const QJsonObject &)> githubChanged;
    std::function<void()> githubRead, githubForget;
    // Destination of the builds, in the export menu.
    std::function<void(const QJsonObject &)> showTarget;
    // Token, repository and branch of the builds. The engine keeps them: the token is sent once and never read back.
    void openGithub(QObject *theme)
    {
        if (githubDialog) {
            githubDialog->raise();
            githubDialog->activateWindow();
            return;
        }
        auto *dialog = new QDialog(this);
        githubDialog = dialog;
        dialog->setObjectName("github-dialog");
        dialog->setAttribute(Qt::WA_DeleteOnClose);
        dialog->setWindowTitle(tr("Réglages GitHub"));
        dialog->setMinimumWidth(520);
        auto *column = new QVBoxLayout(dialog);
        auto line = [&](const QString &content, bool muted) {
            auto *label = new QLabel(content);
            label->setTextFormat(Qt::PlainText);
            label->setWordWrap(true);
            label->setProperty("muted", muted);
            label->setTextInteractionFlags(Qt::TextSelectableByMouse);
            column->addWidget(label);
            return label;
        };
        line(
            tr("SCMixer lance la compilation Windows dans GitHub Actions avec un jeton d’accès. Créez un jeton à grain "
               "fin, limité au dépôt ci-dessous, avec le droit Actions en lecture et écriture. Sans accès en écriture "
               "au "
               "dépôt officiel, ou pour un modèle confidentiel, indiquez votre copie de SCMixer."),
            false);
        auto *create = new QPushButton(tr("Créer un jeton sur GitHub…"));
        connect(create, &QPushButton::clicked, dialog, [this] {
            if (!QDesktopServices::openUrl(QUrl("https://github.com/settings/personal-access-tokens/new"))
                && reportError)
                reportError(tr("Impossible d’ouvrir GitHub dans le navigateur."));
        });
        column->addWidget(create, 0, Qt::AlignLeft);
        auto field = [&](const QString &name, const char *object) {
            line(name, true);
            auto *edit = new QLineEdit;
            edit->setObjectName(object);
            edit->setAccessibleName(name);
            column->addWidget(edit);
            return edit;
        };
        auto *token = field(tr("Jeton"), "github-token");
        token->setEchoMode(QLineEdit::Password);
        auto *repository = field(tr("Dépôt des workflows portable.yml et vst3.yml"), "github-repository");
        repository->setPlaceholderText(tr("Vide : dépôt officiel timox/SCMixer"));
        auto *branch = field(tr("Branche"), "github-ref");
        branch->setPlaceholderText(tr("Vide : main"));
        auto *state = line(tr("Lecture des réglages…"), true);
        state->setObjectName("github-state");
        auto *buttons = new QHBoxLayout;
        auto *remove = new QPushButton(tr("Retirer le jeton"));
        remove->setObjectName("github-remove");
        auto *keep = new QPushButton(tr("Enregistrer"));
        keep->setObjectName("github-save");
        keep->setProperty("primary", true);
        auto *leave = new QPushButton(tr("Fermer"));
        buttons->addWidget(remove);
        buttons->addStretch();
        buttons->addWidget(leave);
        buttons->addWidget(keep);
        column->addLayout(buttons);
        keep->setDefault(true);
        connect(leave, &QPushButton::clicked, dialog, &QDialog::close);
        const auto okColor = "color:" + theme->property("ok").toString();
        const auto errorColor = "color:" + theme->property("stateDangerText").toString();
        auto locked = [=](bool on) {
            for (QWidget *widget : std::initializer_list<QWidget *>{token, repository, branch, keep, remove})
                widget->setEnabled(!on);
        };
        // Settings the fields started from: what differs from them has been typed here.
        auto known = std::make_shared<QVariantMap>();
        // What the environment defines wins over the file: its field would have no effect.
        auto unlock = [=] {
            locked(false);
            const auto environment = known->value("environment").toStringList();
            token->setEnabled(!environment.contains("SCMIXER_GITHUB_TOKEN"));
            repository->setEnabled(!environment.contains("SCMIXER_GITHUB_REPO"));
            branch->setEnabled(!environment.contains("SCMIXER_GITHUB_REF"));
            remove->setEnabled(known->value("tokenSet").toBool() && token->isEnabled());
        };
        // Settings the engine uses now, from an answer or from its event. A field being typed is kept, and said so.
        auto apply = [=](const QVariantMap &now, const QString &done, bool saved) {
            if (now["revision"].toInt() < known->value("revision").toInt())
                return;
            QStringList kept;
            for (const auto &[edit, key, name] :
                 {std::tuple{repository, "repository", tr("dépôt")}, std::tuple{branch, "ref", tr("branche")}}) {
                const auto next = now[key].toString();
                if (!saved && known->contains(key) && edit->text().trimmed() != known->value(key).toString()
                    && edit->text().trimmed() != next)
                    kept << tr("%1 %2").arg(name, next);
                else
                    edit->setText(next);
            }
            *known = now;
            if (saved)
                token->clear();
            const bool set = now["tokenSet"].toBool();
            const auto environment = now["environment"].toStringList();
            token->setPlaceholderText(set ? tr("Enregistré · laissez vide pour le garder") : "github_pat_…");
            QStringList lines{(done.isEmpty() ? QString() : done + " ")
                              + (set ? tr("Un jeton est défini.") : tr("Aucun jeton : la compilation est refusée."))};
            if (!kept.isEmpty())
                lines << tr("Modifié ailleurs · %1. Votre saisie est gardée et le remplacera.").arg(kept.join(", "));
            lines << tr("Fichier %1 · le jeton y est écrit en clair.").arg(now["file"].toString());
            if (!environment.isEmpty())
                lines << tr("Définis par l’environnement, prioritaires · %1").arg(environment.join(", "));
            state->setStyleSheet(set ? okColor : QString());
            state->setText(lines.join('\n'));
        };
        auto show = [=](const ApiClient::Result &result, const QString &done) {
            if (!result.code.isEmpty()) {
                unlock();
                state->setStyleSheet(errorColor);
                state->setText(tr("%1 · %2").arg(result.code, result.message));
                if (reportError)
                    reportError(state->text());
                return;
            }
            apply(result.body.toMap(), done, !done.isEmpty());
            unlock();
        };
        githubChanged = [=](const QJsonObject &data) {
            if (!dialog->isVisible())
                return;
            const bool waiting = !keep->isEnabled();
            apply(data.toVariantMap(), {}, false);
            if (!waiting)
                unlock();
        };
        auto send = [=](const QVariantMap &body, const QString &done) {
            locked(true);
            state->setStyleSheet({});
            state->setText(tr("Enregistrement…"));
            requestModel(ModelAction::GithubSave, dialog, body,
                         [=](const ApiClient::Result &result) { show(result, done); });
        };
        connect(keep, &QPushButton::clicked, dialog, [=] {
            // Only what was changed here: an untouched field must not undo a choice made elsewhere.
            QVariantMap body;
            for (const auto &[edit, key] : {std::pair{repository, "repository"}, std::pair{branch, "ref"}})
                if (const auto typed = edit->text().trimmed();
                    edit->isEnabled() && typed != known->value(key).toString())
                    body.insert(key, typed);
            if (const auto typed = token->text().trimmed(); !typed.isEmpty())
                body.insert("token", typed);
            send(body, tr("Réglages enregistrés, utilisés dès la prochaine compilation."));
        });
        connect(remove, &QPushButton::clicked, dialog, [=] { send({{"token", ""}}, tr("Jeton retiré.")); });
        locked(true);
        dialog->show();
        githubForget = [known] {
            known->remove("revision");
        };
        githubRead = [=] {
            requestModel(ModelAction::Github, dialog, {}, [=](const ApiClient::Result &result) { show(result, {}); });
        };
        githubRead();
    }
    static QString writeBytes(const QString &path, const QByteArray &bytes)
    {
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
            return file.errorString();
        return {};
    }
};
