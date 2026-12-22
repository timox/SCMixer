#pragma once
#include <QSettings>
#include "../../experiments/qt-faust/portable/MixerSurface.h"

// Independent copy of the validated preset. No driver, live session or network.
class MixerPreview : public QDialog
{
    Strip strips[6];
    QByteArray recipe;
    QString associationKey;
    Mixer::Surface *surface;
    bool associated = false;
    static QString skin(QObject *theme)
    {
        QString css = QStringLiteral(
            "QWidget{background:@bgCanvas;color:@textPrimary;font:@fontSmallpx '@fontSans'}"
            "QGroupBox{border:1px solid @borderStrong;border-top:3px solid "
            "@accent;margin-top:@space2px;padding-top:@compactHeightpx;background:@bgSurface;font-weight:bold}"
            "QGroupBox[output=true]{border-top-color:@ok}"
            "QGroupBox::title{top:@space2px;left:@space2px}"
            "QLabel,QSlider{background:transparent}"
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
            "QSlider:vertical{min-width:@controlHeightpx}");
        for (const char *role :
             {"bgCanvas",   "textPrimary",       "fontSmall",        "fontSans", "borderStrong",   "accent",
              "space2",     "compactHeight",     "bgSurface",        "ok",       "fontMonoNormal", "fontMono",
              "bgRaised",   "controlBorder",     "radiusSmall",      "space1",   "onAccent",       "focusRing",
              "meterTrack", "sliderTrackHeight", "sliderHandleSize", "labelGap", "controlHeight"})
            css.replace(QString("@") + role, theme->property(role).toString());
        return css;
    }

public:
    MixerPreview(const QString &name, const QByteArray &profile, QObject *theme,
                 std::function<bool(QString, QString)> openSheet, const QString &revision, const QJsonArray &constants)
    {
        setWindowTitle(tr("Préparer la maquette · %1").arg(name));
        associationKey = "portable/scmixer.mixer4.v1/" + revision;
        associated = QSettings().value(associationKey).toBool();
        setStyleSheet(skin(theme));
        auto layout = new QVBoxLayout(this);
        auto description = new QLabel(tr("Mixer · 4 entrées stéréo → Master et Cue · 48 kHz · 6 sondes au repos · "
                                         "Aperçu sans audio, en lecture seule"));
        description->setWordWrap(true);
        layout->addWidget(description);
        auto data = QJsonDocument::fromJson(profile).object();
        data.insert("format", "scmixer.mixer4.v1");
        recipe = QJsonDocument(data).toJson();
        const auto rows = data["strips"].toArray();
        for (int i = 0; i < 6; ++i) {
            const auto row = rows.at(i).toArray();
            for (int k = 0; k < Count; ++k)
                strips[i].p[k] = row.at(k).toDouble();
        }
        surface = new Mixer::Surface(strips, [] {}, theme);
        for (int i = 0; i < 6; ++i) {
            surface->scope[i]->setProperty("numeric", true);
            int n = data["first"].toArray().at(i).toInt();
            surface->pair(i, QString("%1–%2").arg(n).arg(n + 1));
        }
        surface->setEnabled(false);
        auto scroll = new QScrollArea;
        scroll->setWidgetResizable(true);
        scroll->setWidget(surface);
        layout->addWidget(scroll, 1);
        auto status = new QLabel;
        auto constantsView = new QPlainTextEdit;
        constantsView->setReadOnly(true);
        constantsView->hide();
        QStringList lines;
        for (const auto &group : constants) {
            const auto section = group.toObject();
            lines << section["strip"].toString() + " · " + section["stage"].toString();
            const auto settings = section["settings"].toObject();
            for (auto it = settings.constBegin(); it != settings.constEnd(); ++it) {
                auto json = QJsonDocument(QJsonArray{it.value()}).toJson(QJsonDocument::Compact);
                lines << "  " + it.key() + " = " + QString::fromUtf8(json.mid(1, json.size() - 2));
            }
            lines << QString();
        }
        constantsView->setPlainText(lines.join('\n'));
        layout->addWidget(constantsView, 1);
        status->setTextFormat(Qt::PlainText);
        status->setWordWrap(true);
        status->setTextInteractionFlags(Qt::TextSelectableByMouse);
        layout->addWidget(status);
        auto buttons = new QDialogButtonBox(QDialogButtonBox::Close);
        buttons->button(QDialogButtonBox::Close)->setText(tr("Fermer"));
        auto constantsButton = buttons->addButton(tr("Constantes du modèle"), QDialogButtonBox::ActionRole);
        constantsButton->setCheckable(true);
        connect(constantsButton, &QPushButton::toggled, this, [=](bool showConstants) {
            scroll->setVisible(!showConstants);
            constantsView->setVisible(showConstants);
        });
        auto docs = buttons->addButton(tr("Fiches DSP"), QDialogButtonBox::ActionRole);
        auto menu = new QMenu(docs);
        docs->setMenu(menu);
        auto sheet = [menu, openSheet, status](QString label, QString scope, QString stage) {
            menu->addAction(label, [=] {
                if (!openSheet(scope, stage))
                    status->setText(
                        tr("Fiche %1 indisponible · Vérifiez la connexion au moteur et le dictionnaire DSP.")
                            .arg(label));
            });
        };
        sheet(tr("Gain d’entrée"), "source", "input");
        sheet(tr("DJ EQ 4"), "lane", "scmixer.djeq");
        sheet(tr("DJ VCF"), "lane", "scmixer.djvcf");
        sheet(tr("Volume, muet et Cue"), "source", "mix");
        sheet(tr("Égaliseur Master et Cue"), "output", "eq");
        sheet(tr("Volume de sortie"), "output", "mix");
        const auto errorStyle = "color:" + theme->property("stateDangerText").toString();
        auto save = buttons->addButton(tr("Exporter pour GitHub Actions…"), QDialogButtonBox::ActionRole);
        auto associate = buttons->addButton(tr("Associer la maquette"), QDialogButtonBox::ActionRole);
        associate->setObjectName("associate-mixer-layout");
        auto updateStatus = [=] {
            const auto error = compatibilityError();
            associate->setEnabled(error.isEmpty() && !associated);
            save->setEnabled(error.isEmpty() && associated);
            status->setText(!error.isEmpty() ? error
                                : associated
                                ? tr("Mixer v1 associé à cette révision. Export local disponible.")
                                : tr("Mixer v1 · 54 commandes · Vérifiez les constantes puis associez la maquette."));
        };
        connect(associate, &QPushButton::clicked, this, [=] {
            if (!compatibilityError().isEmpty())
                return;
            QSettings settings;
            settings.setValue(associationKey, true);
            settings.sync();
            if (settings.status() != QSettings::NoError) {
                status->setText(tr("L’association n’a pas pu être enregistrée dans les paramètres SCMixer."));
                return;
            }
            associated = true;
            updateStatus();
        });
        connect(buttons, &QDialogButtonBox::rejected, this, &QDialog::reject);
        connect(save, &QPushButton::clicked, this, [this, status, errorStyle] {
            auto dialog = new QFileDialog(this, tr("Exporter le gabarit Mixer"));
            dialog->setAttribute(Qt::WA_DeleteOnClose);
            dialog->setAcceptMode(QFileDialog::AcceptSave);
            dialog->setDefaultSuffix("json");
            dialog->setNameFilter(tr("Fichier Mixer (*.json)"));
            dialog->selectFile("Mixer.scmixer.json");
            connect(dialog, &QFileDialog::fileSelected, this, [this, status, errorStyle](const QString &path) {
                const auto error = writeFile(path);
                status->setStyleSheet(error.isEmpty() ? QString() : errorStyle);
                status->setText(error.isEmpty() ? tr("Fichier enregistré · %1 · Aucun envoi").arg(path)
                                                : tr("Échec de l’export · %1 · %2").arg(path, error));
            });
            dialog->open();
        });
        layout->addWidget(buttons);
        // A different monitor may change the result, even if the preset is already associated.
        winId();
        connect(windowHandle(), &QWindow::screenChanged, this, updateStatus);
        updateStatus();
        resize(QSize(6 * (theme->property("sourceStripMaxWidth").toInt() + theme->property("space6").toInt()),
                     theme->property("dialogWidthLarge").toInt())
                   .boundedTo(screen()->availableGeometry().size() * 0.94));
    }
    QString compatibilityError() const
    {
        if (!surface->coversControls())
            return tr("Couverture incomplète · Un contrôle du gabarit Mixer est manquant ou dupliqué.");
        const auto available = screen()->availableGeometry().size();
        const auto needed = surface->minimumSizeHint();
        if (needed.width() > available.width() || needed.height() > available.height())
            return tr("La surface Mixer nécessite %1 × %2 pixels logiques. Écran disponible · %3 × %4.")
                .arg(needed.width())
                .arg(needed.height())
                .arg(available.width())
                .arg(available.height());
        return {};
    }
    QString writeFile(const QString &path) const
    {
        const auto error = compatibilityError();
        if (!error.isEmpty())
            return error;
        if (!associated)
            return tr("Associez la maquette avant d’exporter.");
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(recipe) != recipe.size() || !file.commit())
            return file.errorString();
        return {};
    }
};
