// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QDialog>
#include <QDoubleSpinBox>
#include <QHBoxLayout>
#include <QLabel>
#include <QJsonArray>
#include <QJsonObject>
#include <QMouseEvent>
#include <QPainter>
#include <QPushButton>
#include <QSlider>
#include <QSignalBlocker>
#include <QTextBrowser>
#include <QVBoxLayout>
#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>
#include <stdexcept>
#include <vector>

// Display data only. The existing decoder and Faust reader own PCM and its grid.
struct FileWaveform {
    std::vector<std::pair<float,float>> extrema;
    double secondsPerBin=0, duration=0;
};

class BeatWaveform final : public QWidget {
    FileWaveform audio;
    double bpm=0, origin=0, position=0, start=0, span=0;
    std::optional<long long> draggedBeat;
    double seconds(double x) const {return start+x/std::max(1,width()-1)*span;}
    void edit(QMouseEvent *event) {
        if(span<=0 || !event->buttons().testFlag(Qt::LeftButton))return;
        const auto at=seconds(std::clamp(event->position().x(),0.,double(width()-1)));
        if(draggedBeat) {if(stretched)stretched(60.*double(*draggedBeat)/(at-origin));}
        else if(placed)placed(at);
    }
public:
    std::function<void(double)> placed;
    std::function<void(double)> stretched;
    explicit BeatWaveform(QWidget *parent=nullptr):QWidget(parent) {
        setMinimumSize(320,160);setAccessibleName(tr("Forme d’onde et grille du morceau"));
        setToolTip(tr("Glisser pour déplacer le premier beat. Maj + glisser un autre beat pour ajuster le BPM. Appliquer la grille pour modifier le lecteur."));
    }
    void setAudio(FileWaveform value) {audio=std::move(value);update();}
    void setGrid(double tempo,double first) {bpm=tempo;origin=first;update();}
    void setPosition(double value) {position=value;update();}
    void setView(double first,double length) {start=first;span=length;update();}
protected:
    void mousePressEvent(QMouseEvent *event) override {
        if(event->modifiers().testFlag(Qt::ShiftModifier) && span>0 && bpm>0) {
            draggedBeat=std::llround((seconds(event->position().x())-origin)*bpm/60);
            if(*draggedBeat==0){if(stretched)stretched(NAN);return;}
        }
        edit(event);
    }
    void mouseMoveEvent(QMouseEvent *event) override {edit(event);}
    void mouseReleaseEvent(QMouseEvent *) override {draggedBeat.reset();}
    void paintEvent(QPaintEvent *) override {
        QPainter p(this);p.fillRect(rect(),palette().base());
        if(span<=0 || audio.extrema.empty() || bpm<=0) {p.setPen(palette().text().color());p.drawText(rect(),Qt::AlignCenter,tr("Charger un fichier pour caler sa grille"));return;}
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
    QPushButton *reference=new QPushButton(tr("Fiche DSP"));
    QLabel *state=new QLabel;
    double duration=0;
    bool draft=false;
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
        reference->setObjectName("beat-grid-reference");reference->setEnabled(false);
        transport->addWidget(choose);transport->addWidget(play);transport->addWidget(reference);column->addLayout(transport);play->setEnabled(false);
        connect(choose,&QPushButton::clicked,this,[this]{if(chooseRequested)chooseRequested();});
        connect(play,&QPushButton::clicked,this,[this]{if(playbackRequested)playbackRequested();});
        auto *help=new QLabel(tr("Glisser le premier beat sur une attaque. Maj + glisser un autre beat pour ajuster l’espacement, ou saisir le BPM. Le curseur suit le lecteur. Modifier cette grille ne modifie pas la session Link."));
        help->setWordWrap(true);column->addWidget(help);column->addWidget(wave,1);
        wave->setObjectName("beat-grid-waveform");apply->setObjectName("beat-grid-apply");
        auto *fields=new QHBoxLayout;
        tempo->setObjectName("beat-grid-bpm");tempo->setDecimals(3);tempo->setSuffix(" BPM");
        first->setObjectName("beat-grid-origin");first->setDecimals(6);first->setSuffix(" s");
        tempo->setAccessibleName(tr("BPM de la grille"));first->setAccessibleName(tr("Position du premier beat"));
        fields->addWidget(new QLabel(tr("BPM")));fields->addWidget(tempo);
        fields->addWidget(new QLabel(tr("Premier beat")));fields->addWidget(first);fields->addWidget(apply);column->addLayout(fields);
        auto *navigation=new QHBoxLayout;
        zoom->setRange(1,128);zoom->setValue(1);zoom->setAccessibleName(tr("Zoom de la forme d’onde"));
        pan->setRange(0,1000);pan->setAccessibleName(tr("Déplacer la vue dans le fichier"));
        navigation->addWidget(new QLabel(tr("Zoom")));navigation->addWidget(zoom);
        navigation->addWidget(new QLabel(tr("Déplacement")));navigation->addWidget(pan);column->addLayout(navigation);
        state->setWordWrap(true);column->addWidget(state);apply->setEnabled(false);
        wave->placed=[this](double at){if(first->isEnabled())first->setValue(at);};
        wave->stretched=[this](double bpm){
            if(!tempo->isEnabled())return;
            if(!std::isfinite(bpm) || bpm<tempo->minimum() || bpm>tempo->maximum()) {
                state->setText(tr("Choisir un beat distinct du premier et conserver un BPM dans la plage du lecteur."));return;
            }
            tempo->setValue(bpm);
        };
        connect(tempo,&QDoubleSpinBox::valueChanged,this,[this]{draft=true;preview();});
        connect(first,&QDoubleSpinBox::valueChanged,this,[this]{draft=true;preview();});
        connect(zoom,&QSlider::valueChanged,this,[this]{view();});
        connect(pan,&QSlider::valueChanged,this,[this]{view();});
        connect(apply,&QPushButton::clicked,this,[this]{if(requested)requested(tempo->value(),first->value());});
    }
    void configure(double minBpm,double maxBpm,double minOrigin,double maxOrigin) {
        tempo->setRange(minBpm,maxBpm);first->setRange(minOrigin,maxOrigin);
    }
    void setReference(const QJsonObject &sheet) {
        if(!sheet["parameters"].isArray() || !sheet["code"].isString() || !sheet["summary"].isString())
            throw std::runtime_error("Fiche DSP du lecteur absente du contrat exporté");
        reference->setEnabled(true);
        connect(reference,&QPushButton::clicked,this,[this,sheet] {
            auto *dialog=new QDialog(this);dialog->setAttribute(Qt::WA_DeleteOnClose);
            dialog->setObjectName("beat-grid-dsp-reference");dialog->setWindowTitle(tr("Fiche DSP — %1").arg(sheet["label"].toString()));dialog->resize(760,560);
            auto *column=new QVBoxLayout(dialog);auto *text=new QTextBrowser;
            QString html="<h2>"+sheet["label"].toString().toHtmlEscaped()+"</h2><p>"+sheet["summary"].toString().toHtmlEscaped()+"</p>";
            html+="<table border='1' cellpadding='5'><tr><th>"+tr("Paramètre")+"</th><th>"+tr("Minimum")+"</th><th>"+tr("Maximum")+"</th><th>"+tr("Valeur initiale")+"</th></tr>";
            for(const QJsonValue value:sheet["parameters"].toArray()) {
                const auto p=value.toObject();
                html+="<tr><td>"+p["name"].toString().toHtmlEscaped()+" — "+p["help"].toString().toHtmlEscaped()+"</td>";
                for(const char *key:{"min","max","default"})html+="<td>"+QString::number(p[key].toDouble(),'g',15)+"</td>";
                html+="</tr>";
            }
            html+="</table><p>"+tr("BPM : %1. Premier beat : %2.").arg(tempo->isEnabled() ? tr("modifiable") : tr("fixé par le modèle"),first->isEnabled() ? tr("modifiable") : tr("fixé par le modèle"))+"</p><pre>"+sheet["code"].toString().toHtmlEscaped()+"</pre>";
            text->setHtml(html);column->addWidget(text);dialog->show();
        });
    }
    void setEditable(bool bpm,bool origin) {
        tempo->setEnabled(bpm);first->setEnabled(origin);
        tempo->setToolTip(bpm ? QString{} : tr("BPM fixé par le modèle exporté"));
        first->setToolTip(origin ? QString{} : tr("Premier beat fixé par le modèle exporté"));
    }
    void setAudio(FileWaveform value) {duration=value.duration;wave->setAudio(std::move(value));view();}
    void setGrid(double bpm,double origin,bool locked) {
        const QSignalBlocker a(tempo),b(first);draft=false;
        tempo->setValue(bpm);first->setValue(origin);preview();
        apply->setEnabled(duration>0 && !locked && (tempo->isEnabled() || first->isEnabled()));
        state->setText(locked ? tr("Grille verrouillée. Cet aperçu montre les paramètres proposés ; ils peuvent différer des valeurs figées dans Faust. Déverrouiller avant d’appliquer.") : tr("Les modifications restent une prévisualisation jusqu’à leur application au lecteur."));
    }
    void observeGrid(double bpm,double origin,bool locked) {
        if(!draft){setGrid(bpm,origin,locked);return;}
        apply->setEnabled(false);
        state->setText(tr("Brouillon invalidé : la grille du lecteur a changé (%1 BPM, premier beat %2 s, verrouillage %3). Fermer et rouvrir l’éditeur pour repartir de ces valeurs.").arg(bpm,0,'g',15).arg(origin,0,'g',15).arg(locked));
    }
    void setPosition(double value) {wave->setPosition(value);}
    void setSynchronized(bool enabled) {apply->setText(enabled ? tr("Appliquer la grille et suspendre la lecture") : tr("Appliquer la grille au lecteur"));}
    void setPlaybackEnabled(bool enabled) {play->setEnabled(enabled);}
    void setLaunchPending(bool pending) {play->setText(pending ? tr("Annuler le lancement partagé") : tr("Lecture / pause"));}
    void result(const QString &message) {state->setText(message);}
};
