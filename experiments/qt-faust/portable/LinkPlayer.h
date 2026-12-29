// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "FilePlayer.h"
#include <QCheckBox>
#include <QSignalBlocker>

// A control surface for the same FilePlayer; no decoder, cursor or clock here.
class LinkPlayer final : public FilePlayer {
    QCheckBox *leader=new QCheckBox(QObject::tr("Leader de la session (un seul lecteur)"));
    QCheckBox *publish=new QCheckBox(QObject::tr("Publier ce flux audio sur Link"));
    QPushButton *grid=new QPushButton(QObject::tr("Publier la grille corrigée"));
    QPushButton *resetGrid=new QPushButton(QObject::tr("Imposer le BPM et le temps 1 maintenant"));
    QLabel *state=new QLabel;
public:
    std::function<void(bool)> modeChanged, publicationChanged;
    std::function<void()> gridRequested, gridResetRequested;
    std::function<void(double)> nudged;
    explicit LinkPlayer(bool loop):FilePlayer(loop) {
        setProperty("linkFile",true);
        setSharedTransport();
        auto *column=static_cast<QVBoxLayout*>(layout());
        auto *title=new QLabel(QObject::tr("Lecteur Link Audio · Follower au démarrage"));
        title->setWordWrap(true);column->addWidget(title);
        leader->setObjectName("file-link-leader");publish->setObjectName("file-link-publish");
        grid->setObjectName("file-link-grid");state->setObjectName("file-link-state");
        column->addWidget(leader);column->addWidget(publish);column->addWidget(grid);column->addWidget(resetGrid);
        auto *nudge=new QHBoxLayout;
        for(int sign:{-1,1}) {
            auto *button=new QPushButton(sign<0 ? QObject::tr("Nudge −2 BPM") : QObject::tr("Nudge +2 BPM"));
            button->setObjectName(sign<0 ? "file-link-nudge-minus" : "file-link-nudge-plus");
            connect(button,&QPushButton::pressed,this,[this,sign]{if(nudged)nudged(sign*2.);});
            connect(button,&QPushButton::released,this,[this]{if(nudged)nudged(0);});nudge->addWidget(button);
        }
        column->addLayout(nudge);state->setWordWrap(true);column->addWidget(state);
        connect(leader,&QCheckBox::clicked,this,[this](bool on){leader->setChecked(!on);if(modeChanged)modeChanged(on);});
        connect(publish,&QCheckBox::clicked,this,[this](bool on){publish->setChecked(!on);if(publicationChanged)publicationChanged(on);});
        connect(grid,&QPushButton::clicked,this,[this]{if(gridRequested)gridRequested();});
        connect(resetGrid,&QPushButton::clicked,this,[this]{if(gridResetRequested)gridResetRequested();});
        observed(false,false,0,0);
    }
    void observed(bool isLeader,bool published,double bpm,double phase) {
        const QSignalBlocker a(leader),b(publish);leader->setChecked(isLeader);publish->setChecked(published);
        grid->setEnabled(isLeader);resetGrid->setEnabled(isLeader);
        state->setText(QObject::tr("Session partagée : %1 BPM · phase %2/4. Lecture/arrêt agit sur toute la session. Pas d’analyse automatique ni d’asservissement continu de phase.").arg(bpm,0,'f',2).arg(phase*4,0,'f',2));
    }
};
