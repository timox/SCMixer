#pragma once
#include "../../experiments/qt-faust/portable/MixerSurface.h"

// Independent copy of the validated preset. No driver, live session or network.
class MixerPreview : public QDialog
{
    Strip strips[6];
    QByteArray recipe;

public:
    MixerPreview(const QString &name, const QByteArray &profile)
    {
        setWindowTitle(tr("Aperçu Mixer · %1").arg(name));
        setStyleSheet(Mixer::style());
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
        auto surface = new Mixer::Surface(strips, [] {});
        for (int i = 0; i < 6; ++i) {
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
        auto save = buttons->addButton(tr("Exporter pour GitHub Actions…"), QDialogButtonBox::ActionRole);
        connect(buttons, &QDialogButtonBox::rejected, this, &QDialog::reject);
        connect(save, &QPushButton::clicked, this, [this, status] {
            auto dialog = new QFileDialog(this, tr("Exporter le gabarit Mixer"));
            dialog->setAttribute(Qt::WA_DeleteOnClose);
            dialog->setAcceptMode(QFileDialog::AcceptSave);
            dialog->setDefaultSuffix("json");
            dialog->setNameFilter(tr("Fichier Mixer (*.json)"));
            dialog->selectFile("Mixer.scmixer.json");
            connect(dialog, &QFileDialog::fileSelected, this, [this, status](const QString &path) {
                const auto error = writeFile(path);
                status->setStyleSheet(error.isEmpty() ? "" : "color:#ff967d");
                status->setText(error.isEmpty() ? tr("Fichier enregistré · %1 · Aucun envoi").arg(path)
                                                : tr("Échec de l’export · %1 · %2").arg(path, error));
            });
            dialog->open();
        });
        layout->addWidget(buttons);
        resize(QSize(1330, 850).boundedTo(screen()->availableGeometry().size() * 0.94));
    }
    QString writeFile(const QString &path) const
    {
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(recipe) != recipe.size() || !file.commit())
            return file.errorString();
        return {};
    }
};
