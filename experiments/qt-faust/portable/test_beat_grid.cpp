// SPDX-License-Identifier: GPL-3.0-or-later
#include "BeatGridEditor.h"
#include <QApplication>
#include <QtTest/QTest>
#include <stdexcept>
#define CHECK(x) do {if(!(x))throw std::runtime_error(#x);} while(0)
int main(int argc,char **argv) {
    QApplication app(argc,argv);
    BeatGridEditor editor;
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
    tempo->setValue(128.125);QTest::mouseClick(apply,Qt::LeftButton);
    CHECK(calls==1 && bpm==128.125 && first==origin->value());
    editor.setGrid(100,1,true);CHECK(!apply->isEnabled());
    editor.setAudio({});editor.setGrid(120,0,false);CHECK(!apply->isEnabled());
    return 0;
}
