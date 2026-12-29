// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QDialog>
#include <QDoubleSpinBox>
#include <QHBoxLayout>
#include <QLabel>
#include <QMouseEvent>
#include <QPainter>
#include <QPushButton>
#include <QSlider>
#include <QVBoxLayout>
#include <algorithm>
#include <cmath>
#include <functional>
#include <vector>

// Display data only. The existing decoder and Faust reader own PCM and its grid.
struct FileWaveform {
    std::vector<std::pair<float,float>> extrema;
    double secondsPerBin=0, duration=0;
};

class BeatWaveform final : public QWidget {
    FileWaveform audio;
    double bpm=120, origin=0, position=0, start=0, span=0;
    double seconds(double x) const {return start+x/std::max(1,width()-1)*span;}
    void edit(QMouseEvent *event) {
        if(span>0 && event->buttons().testFlag(Qt::LeftButton) && placed)
            placed(seconds(std::clamp(event->position().x(),0.,double(width()-1))));
    }
public:
    std::function<void(double)> placed;
    explicit BeatWaveform(QWidget *parent=nullptr):QWidget(parent) {
        setMinimumSize(320,160);setAccessibleName(tr("Forme d’onde et grille du morceau"));
        setToolTip(tr("Cliquer ou glisser pour placer le premier beat. Appliquer la grille pour modifier le lecteur."));
    }
    void setAudio(FileWaveform value) {audio=std::move(value);update();}
    void setGrid(double tempo,double first) {bpm=tempo;origin=first;update();}
    void setPosition(double value) {position=value;update();}
    void setView(double first,double length) {start=first;span=length;update();}
protected:
    void mousePressEvent(QMouseEvent *event) override {edit(event);}
    void mouseMoveEvent(QMouseEvent *event) override {edit(event);}
    void paintEvent(QPaintEvent *) override {
        QPainter p(this);p.fillRect(rect(),palette().base());
        if(span<=0 || audio.extrema.empty()) {p.setPen(palette().text().color());p.drawText(rect(),Qt::AlignCenter,tr("Charger un fichier pour caler sa grille"));return;}
        const double middle=height()/2., scale=(height()-36)/2.;
        p.setPen(palette().text().color());
        for(int x=0;x<width();++x) {
            const auto begin=size_t(std::max(0.,std::floor(seconds(x)/audio.secondsPerBin)));
            const auto end=std::min(audio.extrema.size(),size_t(std::ceil(seconds(x+1)/audio.secondsPerBin)));
            float low=0,high=0;
            for(size_t bin=begin;bin<end;++bin){low=std::min(low,audio.extrema[bin].first);high=std::max(high,audio.extrema[bin].second);}
            p.drawLine(x,int(middle-std::clamp(high,0.f,1.f)*scale),x,int(middle-std::clamp(low,-1.f,0.f)*scale));
        }
        const double period=60/bpm;
        const auto step=std::max(1LL,std::llround(std::ceil(span/period/std::max(1,width()/14))));
        const auto first=std::llround(std::ceil((start-origin)/period/step))*step;
        p.setPen(palette().highlight().color());
        for(auto beat=first;;beat+=step) {
            const double at=origin+beat*period;
            if(at>start+span)break;
            const int x=int((at-start)/span*(width()-1));
            p.drawLine(x,0,x,height());
            if(beat%4==0)p.drawText(x+3,14,QString::number(beat+1));
        }
        if(std::isfinite(position) && position>=start && position<=start+span) {
            p.setPen(QPen(palette().link().color(),2));
            const int cursor=int((position-start)/span*(width()-1));
            p.drawLine(cursor,18,cursor,height());
        }
    }
};

class BeatGridEditor final : public QDialog {
    BeatWaveform *wave=new BeatWaveform;
    QDoubleSpinBox *tempo=new QDoubleSpinBox,*first=new QDoubleSpinBox;
    QSlider *zoom=new QSlider(Qt::Horizontal),*pan=new QSlider(Qt::Horizontal);
    QPushButton *apply=new QPushButton(tr("Appliquer la grille au lecteur"));
    QPushButton *play=new QPushButton(tr("Lecture / pause"));
    QLabel *state=new QLabel;
    double duration=0;
    void preview() {wave->setGrid(tempo->value(),first->value());}
    void view() {
        const double span=duration/zoom->value();
        wave->setView(pan->value()/1000.*(duration-span),span);
    }
public:
    std::function<void(double,double)> requested;
    std::function<void()> chooseRequested,playbackRequested;
    explicit BeatGridEditor(QWidget *parent=nullptr):QDialog(parent) {
        setWindowTitle(tr("Grille de beats du morceau"));resize(900,370);
        auto *column=new QVBoxLayout(this);
        auto *transport=new QHBoxLayout;
        auto *choose=new QPushButton(tr("Choisir un fichier…"));
        transport->addWidget(choose);transport->addWidget(play);column->addLayout(transport);play->setEnabled(false);
        connect(choose,&QPushButton::clicked,this,[this]{if(chooseRequested)chooseRequested();});
        connect(play,&QPushButton::clicked,this,[this]{if(playbackRequested)playbackRequested();});
        auto *help=new QLabel(tr("Placer le premier beat sur une attaque, puis régler le BPM pour aligner les autres lignes. Le curseur suit la position observée du lecteur. Modifier cette grille ne modifie pas la session Link."));
        help->setWordWrap(true);column->addWidget(help);column->addWidget(wave,1);
        wave->setObjectName("beat-grid-waveform");apply->setObjectName("beat-grid-apply");
        auto *fields=new QHBoxLayout;
        tempo->setObjectName("beat-grid-bpm");tempo->setRange(20,999);tempo->setDecimals(3);tempo->setSuffix(" BPM");tempo->setValue(120);
        first->setObjectName("beat-grid-origin");first->setRange(-1e12,1e12);first->setDecimals(6);first->setSuffix(" s");
        tempo->setAccessibleName(tr("BPM de la grille"));first->setAccessibleName(tr("Position du premier beat"));
        fields->addWidget(new QLabel(tr("BPM")));fields->addWidget(tempo);
        fields->addWidget(new QLabel(tr("Premier beat")));fields->addWidget(first);fields->addWidget(apply);column->addLayout(fields);
        auto *navigation=new QHBoxLayout;
        zoom->setRange(1,128);zoom->setValue(1);zoom->setAccessibleName(tr("Zoom de la forme d’onde"));
        pan->setRange(0,1000);pan->setAccessibleName(tr("Déplacer la vue dans le fichier"));
        navigation->addWidget(new QLabel(tr("Zoom")));navigation->addWidget(zoom);
        navigation->addWidget(new QLabel(tr("Déplacement")));navigation->addWidget(pan);column->addLayout(navigation);
        state->setWordWrap(true);column->addWidget(state);apply->setEnabled(false);
        wave->placed=[this](double at){first->setValue(at);};
        connect(tempo,&QDoubleSpinBox::valueChanged,this,[this]{preview();});
        connect(first,&QDoubleSpinBox::valueChanged,this,[this]{preview();});
        connect(zoom,&QSlider::valueChanged,this,[this]{view();});
        connect(pan,&QSlider::valueChanged,this,[this]{view();});
        connect(apply,&QPushButton::clicked,this,[this]{if(requested)requested(tempo->value(),first->value());});
    }
    void setAudio(FileWaveform value) {duration=value.duration;wave->setAudio(std::move(value));view();}
    void setGrid(double bpm,double origin,bool locked) {
        tempo->setValue(bpm);first->setValue(origin);preview();
        apply->setEnabled(duration>0 && !locked);
        state->setText(locked ? tr("Grille verrouillée dans les paramètres de la source. Déverrouiller avant de modifier.") : tr("Les modifications restent une prévisualisation jusqu’à leur application au lecteur."));
    }
    void setPosition(double value) {wave->setPosition(value);}
    void setPlaybackEnabled(bool enabled) {play->setEnabled(enabled);}
    void result(const QString &message) {state->setText(message);}
};
