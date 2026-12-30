// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Player of a source that is an audio file, at the head of its strip. The file is chosen on the computer that plays;
// The native Faust reader owns playback; decoding/allocation happens outside the audio callback.
#include <QDragEnterEvent>
#include <QFileDialog>
#include <QFileInfo>
#include <QHBoxLayout>
#include <QLabel>
#include <QMimeData>
#include <QPushButton>
#include <QSlider>
#include <QVBoxLayout>
#include <functional>
#include <cmath>

class FilePlayer : public QWidget
{
    bool sharedTransport=false,pendingLaunch=false;
    QPushButton *name = new QPushButton, *start = new QPushButton, *back = new QPushButton,
                *again = new QPushButton(QObject::tr("Boucle"));
    QSlider *place = new QSlider(Qt::Horizontal);
    QLabel *time = new QLabel, *trouble = new QLabel;
    QString path;
    double duration = 0;
    bool engine = false, on = false;

    static QString clock(double seconds)
    {
        const int all = std::max(0, int(seconds));
        return QString("%1:%2").arg(all / 60).arg(all % 60, 2, 10, QChar('0'));
    }
    // Formats decoded by the existing libsndfile dependency.
    static bool readable(const QString &file)
    {
        return QStringList{"wav", "wave", "aif", "aiff", "flac"}.contains(QFileInfo(file).suffix().toLower());
    }
    static QString dropped(const QDropEvent *event)
    {
        const auto urls = event->mimeData()->urls();
        const auto file = urls.size() == 1 ? urls.first().toLocalFile() : QString();
        return readable(file) ? file : QString();
    }
    void write()
    {
        const auto file = QFileInfo(path).fileName();
        name->setText(path.isEmpty()
                          ? QObject::tr("Choisir un fichier…")
                          : name->fontMetrics().elidedText(file, Qt::ElideMiddle, std::max(60, name->width() - 16)));
        name->setToolTip(path.isEmpty() ? QObject::tr("WAV, AIFF ou FLAC chargé en RAM. Un fichier peut aussi être déposé ici.")
                                        : path);
        start->setText(pendingLaunch ? QStringLiteral("…") : on ? QStringLiteral("❚❚") : QStringLiteral("▶"));
        start->setAccessibleName(sharedTransport ? (on || pendingLaunch ? QObject::tr("Arrêter le transport Link partagé") : QObject::tr("Démarrer le transport Link partagé")) : (on ? QObject::tr("Pause") : QObject::tr("Lecture")));
        start->setToolTip(!path.isEmpty() && !engine ? QObject::tr("Démarrez l’audio pour lire le fichier")
                                                     : start->accessibleName());
        for (QWidget *one : std::initializer_list<QWidget *>{start, back, place})
            one->setEnabled(engine && !path.isEmpty() && duration > 0);
    }

public:
    // Requests of the user. Without `chosen`, the preview of the editor: the row is shown, and does nothing.
    std::function<void(const QString &)> chosen;
    std::function<void(bool)> played, looped;
    std::function<void(double)> sought;

    explicit FilePlayer(bool loop, QWidget *parent = nullptr)
        : QWidget(parent)
    {
        setObjectName("file-player");
        setAcceptDrops(true);
        auto column = new QVBoxLayout(this);
        column->setContentsMargins(0, 0, 0, 0);
        column->setSpacing(4);
        name->setObjectName("file-choose");
        name->setSizePolicy(QSizePolicy::Ignored, QSizePolicy::Fixed);
        column->addWidget(name);
        auto row = new QHBoxLayout;
        row->setSpacing(4);
        start->setObjectName("file-play");
        back->setObjectName("file-restart");
        back->setText(QStringLiteral("❙◀"));
        back->setAccessibleName(QObject::tr("Au début"));
        back->setToolTip(back->accessibleName());
        again->setObjectName("file-loop");
        again->setCheckable(true);
        again->setChecked(loop);
        again->setToolTip(QObject::tr("Reprendre au début à la fin du fichier"));
        for (auto *button : {start, back, again})
            button->setSizePolicy(QSizePolicy::Ignored, QSizePolicy::Fixed);
        row->addWidget(start, 1);
        row->addWidget(back, 1);
        row->addWidget(again, 1);
        column->addLayout(row);
        place->setObjectName("file-place");
        place->setRange(0, 1000);
        place->setAccessibleName(QObject::tr("Position dans le fichier"));
        auto where = new QHBoxLayout;
        where->setSpacing(6);
        where->addWidget(place, 1);
        time->setObjectName("file-time");
        where->addWidget(time);
        column->addLayout(where);
        trouble->setObjectName("file-error");
        trouble->setTextFormat(Qt::PlainText);
        trouble->setWordWrap(true);
        trouble->hide();
        column->addWidget(trouble);
        connect(name, &QPushButton::clicked, this, [this] {
            if (!chosen)
                return;
            const auto file
                = QFileDialog::getOpenFileName(window(), QObject::tr("Fichier à lire"), QFileInfo(path).path(),
                                               QObject::tr("Fichiers audio (*.wav *.wave *.aif *.aiff *.flac)"));
            if (!file.isEmpty())
                chosen(file);
        });
        connect(start, &QPushButton::clicked, this, [this] {
            if (played)
                played(!(on || pendingLaunch));
        });
        connect(back, &QPushButton::clicked, this, [this] {
            if (sought)
                sought(0);
        });
        connect(again, &QPushButton::toggled, this, [this](bool wanted) {
            if (looped)
                looped(wanted);
        });
        // One seek at the end of a drag. Keys, wheel and groove move at
        // once.
        place->setSingleStep(10);
        place->setPageStep(50);
        auto seek = [this] {
            if (sought && !place->isSliderDown())
                sought(place->value() / 1000. * duration);
        };
        connect(place, &QSlider::sliderReleased, this, seek);
        connect(place, &QSlider::valueChanged, this, seek);
        at(0, 0, false);
    }
    void setSharedTransport(bool enabled=true) {sharedTransport=enabled;write();}
    void setLaunchPending(bool pending) {pendingLaunch=pending;write();}
    bool loops() const { return again->isChecked(); }
    bool isPlaying() const {return on;}
    QString file() const { return path; }
    QString error() const {return trouble->text();}
    void setLoop(bool wanted)
    {
        const QSignalBlocker quiet(again);
        again->setChecked(wanted);
    }
    void setFile(const QString &file)
    {
        path = file;
        fail({});
        at(0, 0, false);
    }
    void setEngine(bool running)
    {
        engine = running;
        if (!running)
            at(0, 0, false);
        write();
    }
    // State told by the engine, in seconds.
    void at(double position, double whole, bool playing)
    {
        duration = whole;
        on = playing;
        const QSignalBlocker quiet(place);
        if (!std::isfinite(position)){place->setEnabled(false);time->setText(QObject::tr("Position indisponible"));return;}
        if (!place->isSliderDown())
            place->setValue(whole > 0 ? int(position / whole * 1000) : 0);
        time->setText(whole > 0 ? clock(position) + " / " + clock(whole) : QStringLiteral("–:––"));
        write();
    }
    virtual void fail(const QString &why)
    {
        trouble->setText(why);
        trouble->setVisible(!why.isEmpty());
    }

protected:
    void resizeEvent(QResizeEvent *event) override
    {
        QWidget::resizeEvent(event);
        write();
    }
    void dragEnterEvent(QDragEnterEvent *event) override
    {
        if (chosen && !dropped(event).isEmpty())
            event->acceptProposedAction();
    }
    void dropEvent(QDropEvent *event) override
    {
        const auto file = dropped(event);
        if (chosen && !file.isEmpty())
            chosen(file);
    }
};
