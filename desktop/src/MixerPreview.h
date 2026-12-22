#pragma once
#include "../../experiments/qt-faust/portable/MixerSurface.h"

// Independent copy of the validated preset. No driver, live session or network.
class MixerPreview : public QDialog
{
    Strip strips[6];
    QByteArray recipe;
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
                 std::function<bool(QString, QString)> openSheet)
    {
        setWindowTitle(tr("Aperçu Mixer · %1").arg(name));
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
        auto surface = new Mixer::Surface(strips, [] {}, theme);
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
        auto status = new QLabel(tr("Export local pour GitHub Actions · Aucun envoi automatique."));
        status->setTextFormat(Qt::PlainText);
        status->setWordWrap(true);
        status->setTextInteractionFlags(Qt::TextSelectableByMouse);
        layout->addWidget(status);
        auto buttons = new QDialogButtonBox(QDialogButtonBox::Close);
        buttons->button(QDialogButtonBox::Close)->setText(tr("Fermer"));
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
        resize(QSize(6 * (theme->property("sourceStripMaxWidth").toInt() + theme->property("space6").toInt()),
                     theme->property("dialogWidthLarge").toInt())
                   .boundedTo(screen()->availableGeometry().size() * 0.94));
    }
    QString writeFile(const QString &path) const
    {
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(recipe) != recipe.size() || !file.commit())
            return file.errorString();
        return {};
    }
};
