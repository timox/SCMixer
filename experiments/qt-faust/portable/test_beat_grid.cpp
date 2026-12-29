// SPDX-License-Identifier: GPL-3.0-or-later
#include "BeatGridEditor.h"
#include "LinkPlayer.h"
#include <QApplication>
#include <QtTest/QTest>
#include <stdexcept>
#define CHECK(x) do {if(!(x))throw std::runtime_error(#x);} while(0)
int main(int argc,char **argv) {
    QApplication app(argc,argv);
    BeatGridEditor editor;
    editor.configure(20,999,-1e12,1e12);
    editor.setAudio({{{-.5f,.5f},{-1.f,1.f},{-.25f,.25f},{0,0}},2.5,10});
    editor.setGrid(120,0,false);editor.show();app.processEvents();
    auto *wave=editor.findChild<QWidget*>("beat-grid-waveform");
    auto *origin=editor.findChild<QDoubleSpinBox*>("beat-grid-origin");
    auto *tempo=editor.findChild<QDoubleSpinBox*>("beat-grid-bpm");
    auto *apply=editor.findChild<QPushButton*>("beat-grid-apply");
    CHECK(wave && origin && tempo && apply);
    int calls=0;double bpm=0,first=0;
    editor.requested=[&](double value,double seconds){++calls;bpm=value;first=seconds;};
    QTest::mouseClick(wave,Qt::LeftButton,Qt::NoModifier,QPoint(wave->width()/4,40));
    CHECK(std::abs(origin->value()-10.*(wave->width()/4)/(wave->width()-1))<.000001);
    CHECK(calls==0);
    editor.setGrid(120,0,false);
    const int beatX=int(.5/10*(wave->width()-1));
    QTest::mousePress(wave,Qt::LeftButton,Qt::ShiftModifier,QPoint(beatX,40));
    QMouseEvent moved(QEvent::MouseMove,QPointF((wave->width()-1)/10.,40),Qt::NoButton,Qt::LeftButton,Qt::ShiftModifier);
    QApplication::sendEvent(wave,&moved);
    QTest::mouseRelease(wave,Qt::LeftButton,Qt::ShiftModifier,QPoint((wave->width()-1)/10,40));
    CHECK(std::abs(tempo->value()-60)<.001 && origin->value()==0 && calls==0);
    tempo->setValue(128.125);QTest::mouseClick(apply,Qt::LeftButton);
    CHECK(calls==1 && bpm==128.125 && first==origin->value());
    editor.setGrid(100,1,true);CHECK(!apply->isEnabled());
    editor.setAudio({});editor.setGrid(120,0,false);CHECK(!apply->isEnabled());
    LinkPlayer player(false);player.setEngine(true);player.setFile("reference.wav");player.at(0,10,false);
    player.observed(false,false,120,0,true,true);
    std::optional<bool> transport;
    player.played=[&](bool playing){transport=playing;};
    player.findChild<QPushButton*>("file-play")->click();
    CHECK(transport && !*transport);
    return 0;
}
