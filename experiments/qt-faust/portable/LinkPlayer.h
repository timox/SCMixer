// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "FilePlayer.h"
#include "BeatGridEditor.h"
#include <QCheckBox>
#include <QSignalBlocker>

// A control surface for the same FilePlayer; no decoder, cursor or clock here.
class LinkPlayer final : public FilePlayer {
    QCheckBox *leader=new QCheckBox(QObject::tr("Source locale de grille (une par application)"));
    QCheckBox *sync=new QCheckBox(QObject::tr("Suivre le tempo et le transport Link"));
    QCheckBox *publish=new QCheckBox(QObject::tr("Publier ce flux audio sur Link"));
    QPushButton *grid=new QPushButton(QObject::tr("Publier la grille corrigée"));
    QPushButton *resetGrid=new QPushButton(QObject::tr("Proposer le tempo et le repère du temps 1"));
    QLabel *state=new QLabel;
public:
    BeatGridEditor *beatGrid=new BeatGridEditor(this);
    std::function<void(bool)> modeChanged, publicationChanged, synchronizationChanged;
    std::function<void()> editing;
    std::function<void()> gridRequested, gridResetRequested;
    std::function<void(double)> nudged;
    explicit LinkPlayer(bool loop):FilePlayer(loop) {
        setProperty("linkFile",true);
        auto *column=static_cast<QVBoxLayout*>(layout());
        auto *editorColumn=static_cast<QVBoxLayout*>(beatGrid->layout());
        beatGrid->chooseRequested=[this]{findChild<QPushButton*>("file-choose")->click();};
        beatGrid->playbackRequested=[this]{findChild<QPushButton*>("file-play")->click();};
        auto *title=new QLabel(QObject::tr("Lecteur Link Audio · Lecture indépendante au démarrage"));
        title->setWordWrap(true);column->addWidget(title);
        leader->setObjectName("file-link-leader");publish->setObjectName("file-link-publish");
        grid->setObjectName("file-link-grid");state->setObjectName("file-link-state");
        auto *edit=new QPushButton(QObject::tr("Ouvrir la forme d’onde et caler les beats…"));
        edit->setObjectName("file-beat-editor");sync->setObjectName("file-link-sync");
        column->addWidget(edit);editorColumn->addWidget(sync);editorColumn->addWidget(leader);editorColumn->addWidget(publish);editorColumn->addWidget(grid);editorColumn->addWidget(resetGrid);
        connect(edit,&QPushButton::clicked,this,[this]{if(editing)editing();beatGrid->show();beatGrid->raise();});
        connect(sync,&QCheckBox::clicked,this,[this](bool on){sync->setChecked(!on);if(synchronizationChanged)synchronizationChanged(on);});
        auto *nudge=new QHBoxLayout;
        for(int sign:{-1,1}) {
            auto *button=new QPushButton(sign<0 ? QObject::tr("Nudge −2 BPM") : QObject::tr("Nudge +2 BPM"));
            button->setObjectName(sign<0 ? "file-link-nudge-minus" : "file-link-nudge-plus");
            connect(button,&QPushButton::pressed,this,[this,sign]{if(nudged)nudged(sign*2.);});
            connect(button,&QPushButton::released,this,[this]{if(nudged)nudged(0);});nudge->addWidget(button);
        }
        editorColumn->addLayout(nudge);state->setWordWrap(true);editorColumn->addWidget(state);
        connect(leader,&QCheckBox::clicked,this,[this](bool on){leader->setChecked(!on);if(modeChanged)modeChanged(on);});
        connect(publish,&QCheckBox::clicked,this,[this](bool on){publish->setChecked(!on);if(publicationChanged)publicationChanged(on);});
        connect(grid,&QPushButton::clicked,this,[this]{if(gridRequested)gridRequested();});
        connect(resetGrid,&QPushButton::clicked,this,[this]{if(gridResetRequested)gridResetRequested();});
        leader->setEnabled(false);grid->setEnabled(false);resetGrid->setEnabled(false);
        state->setText(QObject::tr("Session Link : en attente d’une observation du moteur audio."));
    }
    bool synchronized() const {return sync->isChecked();}
    void fail(const QString &why) override {FilePlayer::fail(why);beatGrid->result(why);}
    void observed(bool isLeader,bool published,double bpm,double phase,bool synchronized=false,bool waiting=false) {
        const QSignalBlocker a(leader),b(publish),c(sync);leader->setChecked(isLeader);publish->setChecked(published);sync->setChecked(synchronized);
        setSharedTransport(synchronized);
        setLaunchPending(waiting);
        beatGrid->setSynchronized(synchronized);
        beatGrid->setLaunchPending(waiting);
        leader->setEnabled(synchronized);grid->setEnabled(synchronized && isLeader);resetGrid->setEnabled(synchronized && isLeader);
        state->setText(QObject::tr("Session : %1 BPM · phase %2/4. ").arg(bpm,0,'f',2).arg(phase*4,0,'f',2)+
            (synchronized ? (waiting ? QObject::tr("Lancement quantifié : attente du beat Link correspondant à la grille du morceau.") : QObject::tr("Suivi du tempo et du transport partagé. Pas d’asservissement continu de phase.")) : QObject::tr("Lecture locale indépendante du tempo et du transport. La timeline date uniquement les blocs audio.")));
    }
};
