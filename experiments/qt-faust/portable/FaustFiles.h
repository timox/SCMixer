// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Audio.h"
#include "MixerSurface.h"
#include "FileLoader.h"
#include <QThread>
#include <QTimer>
#include <QMetaObject>

namespace Mixer {
// Reuses FilePlayer's commands and the driver's existing event. Decode work
// has its own thread so opening a large file cannot hold up an audio stop.
class FaustFiles : public QObject {
    struct Entry {
        int op, width, playing, loop;
        FilePlayer *widget;
#if SCMIXER_LINK_FILES
        std::unique_ptr<timox_link::Send> publication;
#endif
        QString key, path, error;
        std::unique_ptr<Soundfile> resource;
        std::unique_ptr<graph::FileChange> pending;
        FileWaveform waveform;
        const graph::Control *gridTempoInfo=nullptr,*gridOriginInfo=nullptr;
        QTimer deadline;
        bool ended=false;
        double duration() const { return resource ? double(resource->fLength[0])/resource->fSR[0] : 0; }
    };
    Surface &surface;
    Data &data;
    QObject &control;
    std::function<bool()> running;
    FilePreparationFactory makePreparation;
    std::function<void(const QJsonObject&)> saved;
    std::vector<std::unique_ptr<Entry>> entries;
    QThread thread;
    QObject loader;
    void save() {
        QJsonObject all;
        for (const auto &one:entries) {
            QJsonObject kept{{"path",one->widget->file()},{"loop",one->widget->loops()}};
            const auto bpm=graph::Values::find(one->op,"gridBpm"),origin=graph::Values::find(one->op,"gridOffset");
            if(bpm>=0 && origin>=0){kept["gridBpm"]=data.values[bpm];kept["gridOffset"]=data.values[origin];}
            all[one->key]=kept;
        }
        saved(all);
    }
    void refused(Entry &one,const QString &why) {
        one.deadline.stop();one.pending.reset();one.widget->setEnabled(true);one.widget->fail(why);
    }
    void submit(Entry &one) {
        auto change=one.pending.get();
        QMetaObject::invokeMethod(&control,[this,&one,change] {
            if (!running() && change->kind!=graph::FileChange::Load && change->kind!=graph::FileChange::GridEdit) {
                QMetaObject::invokeMethod(this,[this,&one] {refused(one,"Position refusée : flux audio arrêté");});
                return;
            }
            data.files.requested[one.op].store(change,std::memory_order_release);
            if (!running()) {
                data.files.begin(data.values);data.files.end();
                QMetaObject::invokeMethod(this,[this] {consume();});
            } else QMetaObject::invokeMethod(this,[&one] {
                if (one.pending) one.deadline.start(5000);
            });
        });
    }
    bool begin(Entry &one) {
        if (one.pending) {one.widget->fail("Une opération sur ce fichier est déjà en cours");return false;}
        one.pending=std::make_unique<graph::FileChange>(one.op);
        if(!dynamic_cast<LinkPlayer*>(one.widget))one.widget->setEnabled(false);
        one.error.clear();one.widget->fail({});
        return true;
    }
#if SCMIXER_LINK_FILES
    void editGrid(Entry &one,double bpm,double origin) {
        if(!std::isfinite(bpm) || bpm<one.gridTempoInfo->min || bpm>one.gridTempoInfo->max ||
           !std::isfinite(origin) || origin<one.gridOriginInfo->min || origin>one.gridOriginInfo->max) {
            one.widget->fail("Grille hors du contrat du lecteur");return;
        }
        if(!one.resource){one.widget->fail("Charger un fichier avant de modifier sa grille");return;}
        if(!begin(one))return;
        one.pending->kind=graph::FileChange::GridEdit;one.pending->gridBpm=bpm;one.pending->seconds=origin;
        one.pending->gridBpmBefore=data.values[graph::Values::find(one.op,"gridBpm")];
        one.pending->gridOriginBefore=data.values[graph::Values::find(one.op,"gridOffset")];
        one.pending->gridTempo=graph::Values::find(one.op,"gridBpm");
        one.pending->gridOrigin=graph::Values::find(one.op,"gridOffset");
        one.pending->gridFrozen=graph::Values::find(one.op,"gridFrozen");
        submit(one);
    }
    void showGrid(Entry &one) {
        auto *linked=static_cast<LinkPlayer*>(one.widget);
        linked->beatGrid->setGrid(data.values[graph::Values::find(one.op,"gridBpm")],
            data.values[graph::Values::find(one.op,"gridOffset")],data.values[graph::Values::find(one.op,"gridFrozen")]>0);
        const auto error=one.widget->error();
        if(!error.isEmpty())linked->beatGrid->result(error);
    }
    void linkCommand(Entry &one,graph::FileChange::Kind kind,double value=0) {
        if(!running()){one.widget->fail("Commande Link refusée : flux audio arrêté");return;}
        if(!begin(one))return;
        one.pending->kind=kind;one.pending->play=value!=0;one.pending->seconds=value;
        if(kind==graph::FileChange::LinkPublication && value!=0) {
            try {one.pending->publication=std::make_unique<timox_link::Send>(data.link,one.key.toStdString(),unsigned(one.width));}
            catch(const std::exception &error){refused(one,QString::fromUtf8(error.what()));return;}
        }
        submit(one);
    }
#endif
    void seek(Entry &one,double seconds,bool play=false) {
        if (!running()) {one.widget->fail("Position refusée : flux audio arrêté");return;}
        if (!std::isfinite(seconds) || seconds<0 || seconds>one.duration()) {
            one.widget->fail("Position hors du fichier");return;
        }
        if (!begin(one)) return;
        one.pending->kind=graph::FileChange::Seek;one.pending->seconds=seconds;
        if (play) one.pending->play=1;
        submit(one);
    }
    void load(Entry &one,const QString &path) {
        if (!begin(one)) return;
        one.path=path;
        auto change=one.pending.get();
        QMetaObject::invokeMethod(&loader,[this,&one,change,path] {
            QString error;
            try {
                std::unique_ptr<dsp> preparation(makePreparation());
                if (!preparation) throw std::runtime_error("DSP de préparation FAUST absent");
#ifdef _WIN32
                const std::filesystem::path file(path.toStdWString());
#else
                const std::filesystem::path file(path.toUtf8().constData());
#endif
                change->resource=loadFileResource(file,one.width,*preparation);
                one.waveform={};
                if(dynamic_cast<LinkPlayer*>(one.widget)) {
                    const auto &sound=*change->resource;
                    constexpr int stride=256;
                    one.waveform.secondsPerBin=double(stride)/sound.fSR[0];
                    one.waveform.duration=double(sound.fLength[0])/sound.fSR[0];
                    const auto pcm=static_cast<double**>(sound.fBuffers);
                    for(int start=0;start<sound.fLength[0];start+=stride) {
                        float low=0,high=0;
                        for(int c=0;c<one.width;++c)for(int n=start;n<std::min(start+stride,sound.fLength[0]);++n) {
                            const auto value=pcm[c][sound.fOffset[0]+n];
                            if(!std::isfinite(value))throw std::runtime_error("Forme d’onde : échantillon non fini");
                            low=std::min(low,float(value));high=std::max(high,float(value));
                        }
                        one.waveform.extrema.emplace_back(low,high);
                    }
                }
            } catch (const std::exception &failure) {error=QString::fromUtf8(failure.what());}
            catch (...) {error="Chargement du fichier : exception inconnue";}
            if(!error.isEmpty()){change->resource.reset();one.waveform={};}
            // Failed open publishes an explicit unloaded state. It never keeps
            // the old song playing under the newly selected file's identity.
            QMetaObject::invokeMethod(this,[this,&one,error] {one.error=error;submit(one);});
        });
    }
public:
    FaustFiles(Surface &view,Data &shared,QObject &worker,std::function<bool()> active,
               FilePreparationFactory preparation,const QJsonObject &model,const QJsonObject &kept,
               std::function<void(const QJsonObject&)> persist)
        : surface(view),data(shared),control(worker),running(std::move(active)),makePreparation(preparation),saved(std::move(persist)) {
        loader.moveToThread(&thread);
        for (auto *child:surface.findChildren<QWidget*>()) {
            auto *widget=dynamic_cast<FilePlayer*>(child);
            if (!widget) continue;
            const auto laneId=widget->property("fileLaneId").toString();
            const auto opId=widget->property("fileOpId").toString();
            int operation=-1,width=0;QString key;
            const auto lanes=model["lanes"].toArray();
            for (const QJsonValue lane:lanes) if (lane["id"]==laneId) {
                const auto ops=lane["ops"].toArray();width=lane["width"].toInt();
                for (int i=0;i<ops.size();++i) if (ops[i]["id"]==opId) {
                    const auto prefix=laneId+":"+QString::number(i)+":";
                    for (int o=0;o<graph::opCount;++o) {
                        const auto &op=graph::ops[o];
                        if (op.count && QString::fromUtf8(graph::valueKeys[op.values]).startsWith(prefix)) operation=o;
                    }
                    key=opId==lane["sourceId"].toString()+"#file" ? laneId : laneId+":"+opId;
                }
            }
            if (operation<0) throw std::runtime_error("Lecteur absent du plan FAUST canonique");
            auto one=std::make_unique<Entry>();auto *entry=one.get();
            one->op=operation;one->width=width;one->widget=widget;one->key=key;
            one->playing=graph::Values::find(operation,"playing");one->loop=graph::Values::find(operation,"loop");
            if (one->playing<0 || one->loop<0) throw std::runtime_error("Commandes du lecteur FAUST absentes");
            one->deadline.setSingleShot(true);
            connect(&one->deadline,&QTimer::timeout,this,[this,entry] {
                auto expected=entry->pending.get();
                const auto why=QStringLiteral("Fichier : aucun bloc audio n’a appliqué l’opération sous 5 s");
                if (data.files.requested[entry->op].compare_exchange_strong(expected,nullptr,std::memory_order_acq_rel))
                    refused(*entry,why);
                else entry->widget->fail(why); // retain resources until the real block ends
            });
            widget->chosen=[this,entry](const QString &file) {load(*entry,file);};
#if SCMIXER_LINK_FILES
            if(auto *linked=dynamic_cast<LinkPlayer*>(widget)) {
                for(const auto &control:graph::controls)if(control.op==operation) {
                    if(control.value==graph::Values::find(operation,"gridBpm"))entry->gridTempoInfo=&control;
                    if(control.value==graph::Values::find(operation,"gridOffset"))entry->gridOriginInfo=&control;
                }
                if(!entry->gridTempoInfo || !entry->gridOriginInfo)throw std::runtime_error("Métadonnées de grille absentes du modèle exporté");
                linked->beatGrid->configure(entry->gridTempoInfo->min,entry->gridTempoInfo->max,entry->gridOriginInfo->min,entry->gridOriginInfo->max);
                linked->synchronizationChanged=[this,entry](bool on){linkCommand(*entry,graph::FileChange::LinkSync,on);};
                linked->editing=[this,entry]{showGrid(*entry);};
                linked->beatGrid->requested=[this,entry](double bpm,double origin){
                    editGrid(*entry,surface.controlEditable("fileLink.gridBpm") ? bpm : data.values[graph::Values::find(entry->op,"gridBpm")],
                        surface.controlEditable("fileLink.gridOffset") ? origin : data.values[graph::Values::find(entry->op,"gridOffset")]);
                };
                linked->modeChanged=[this,entry](bool on){linkCommand(*entry,graph::FileChange::LinkMode,on);};
                linked->publicationChanged=[this,entry](bool on){linkCommand(*entry,graph::FileChange::LinkPublication,on);};
                linked->gridRequested=[this,entry]{linkCommand(*entry,graph::FileChange::LinkGrid);};
                linked->gridResetRequested=[this,entry]{linkCommand(*entry,graph::FileChange::LinkResetGrid);};
                linked->nudged=[this,entry](double bpm){data.values.at(graph::Values::find(entry->op,"@linkNudge"))=float(bpm);};
            }
#endif
            widget->played=[this,entry](bool play) {
#if SCMIXER_LINK_FILES
                if(auto *linked=dynamic_cast<LinkPlayer*>(entry->widget);linked && linked->synchronized())return linkCommand(*entry,graph::FileChange::LinkTransport,play);
#endif
                if(entry->pending){entry->widget->fail("Une opération sur ce fichier est déjà en cours");return;}
                if (play && entry->ended) return seek(*entry,0,true);
                data.values.at(entry->playing)=play ? 1.f : 0.f;
            };
            widget->looped=[this,entry](bool loop) {data.values.at(entry->loop)=loop ? 1.f : 0.f;save();};
            widget->sought=[this,entry](double seconds) {seek(*entry,seconds);};
            widget->setEngine(false);
            const auto prior=kept[key].toObject();
            if (!prior.isEmpty()) widget->setLoop(prior["loop"].toBool());
            if(prior.contains("gridBpm") || prior.contains("gridOffset")) {
                const double bpm=prior["gridBpm"].toDouble(NAN),origin=prior["gridOffset"].toDouble(NAN);
                const auto bpmIndex=graph::Values::find(operation,"gridBpm"),originIndex=graph::Values::find(operation,"gridOffset");
                if(!one->gridTempoInfo || !one->gridOriginInfo || bpmIndex<0 || originIndex<0 ||
                    !std::isfinite(bpm) || bpm<one->gridTempoInfo->min || bpm>one->gridTempoInfo->max ||
                    !std::isfinite(origin) || origin<one->gridOriginInfo->min || origin>one->gridOriginInfo->max)
                    throw std::runtime_error("Grille enregistrée incompatible avec le lecteur");
                if((!surface.controlEditable("fileLink.gridBpm") && float(bpm)!=data.values[bpmIndex]) ||
                   (!surface.controlEditable("fileLink.gridOffset") && float(origin)!=data.values[originIndex]))
                    throw std::runtime_error("Grille enregistrée incompatible avec les paramètres fixés par le modèle");
                data.values.at(bpmIndex)=float(bpm);data.values.at(originIndex)=float(origin);
                for(const auto &binding:surface.controlBindings())
                    if(binding.key==QString::fromUtf8(graph::valueKeys[bpmIndex]) || binding.key==QString::fromUtf8(graph::valueKeys[originIndex]))binding.refresh();
            }
            data.values.at(one->loop)=widget->loops() ? 1.f : 0.f;
            entries.push_back(std::move(one));
            if (!prior["path"].toString().isEmpty()) load(*entry,prior["path"].toString());
        }
#if SCMIXER_LINK_FILES
        const auto controlsEdited=surface.valuesEdited;
        surface.valuesEdited=[this,controlsEdited](const QStringList &keys) {
            if(controlsEdited)controlsEdited(keys);
            for(const auto &one:entries)if(auto *linked=dynamic_cast<LinkPlayer*>(one->widget)) {
                const auto bpm=graph::Values::find(one->op,"gridBpm"),origin=graph::Values::find(one->op,"gridOffset"),frozen=graph::Values::find(one->op,"gridFrozen");
                if(keys.contains(QString::fromUtf8(graph::valueKeys[bpm])) || keys.contains(QString::fromUtf8(graph::valueKeys[origin])) || keys.contains(QString::fromUtf8(graph::valueKeys[frozen])))
                    linked->beatGrid->observeGrid(data.values[bpm],data.values[origin],data.values[frozen]>0);
            }
        };
#endif
        thread.start();
    }
    void shutdown() {thread.quit();thread.wait();}
    ~FaustFiles() override {shutdown();}
    void consume() {
        for (auto &one:entries) {
            auto done=data.files.finished[one->op].exchange(nullptr,std::memory_order_acquire);
            if (!done) continue;
            if (done!=one->pending.get()) throw std::runtime_error("Identité de l’opération de fichier incohérente");
            one->deadline.stop();
            if (done->kind==graph::FileChange::Load) {
                one->resource=std::move(done->resource); // previous resource freed here, outside RT
                one->widget->setFile(one->path);
                one->ended=false;
                one->widget->at(0,one->duration(),false);
                if(auto *linked=dynamic_cast<LinkPlayer*>(one->widget)) {
                    linked->beatGrid->setAudio(one->resource ? std::move(one->waveform) : FileWaveform{});
                    linked->beatGrid->setPlaybackEnabled(running() && bool(one->resource));
#if SCMIXER_LINK_FILES
                    showGrid(*one);
#endif
                }
                if (!one->error.isEmpty()) one->widget->fail(one->error);
                save();
            }
#if SCMIXER_LINK_FILES
            if(done->kind==graph::FileChange::LinkPublication && !done->refusal)
                one->publication=std::move(done->publication);
#endif
            const auto refusal=done->refusal;
#if SCMIXER_LINK_FILES
            if(done->kind==graph::FileChange::GridEdit) {
                auto *linked=static_cast<LinkPlayer*>(one->widget);
                if(!refusal && done->gridChanged) {
                    showGrid(*one);
                    QStringList keys;
                    if(done->gridBpmBefore!=float(done->gridBpm))keys.append(QString::fromUtf8(graph::valueKeys[done->gridTempo]));
                    if(done->gridOriginBefore!=float(done->seconds))keys.append(QString::fromUtf8(graph::valueKeys[done->gridOrigin]));
                    for(const auto &binding:surface.controlBindings())
                        if(keys.contains(binding.key))binding.refresh();
                    if(surface.valuesEdited)surface.valuesEdited(keys);
                    save();
                }
                linked->beatGrid->result(refusal ? QString::fromUtf8(refusal) : (done->gridChanged ? QStringLiteral("Grille appliquée aux paramètres du lecteur.") : QStringLiteral("Grille inchangée : lecture conservée.")));
            }
#endif
            one->pending.reset();one->widget->setEnabled(true);
            if(refusal)one->widget->fail(QString::fromUtf8(refusal));
        }
    }
    void settled(bool active) {
        consume();
        for (auto &one:entries) {
#if SCMIXER_LINK_FILES
            if(!active)one->publication.reset(); // callback joined: retire the actually engaged sink off RT
#endif
            one->widget->setEngine(active);
            if(auto *linked=dynamic_cast<LinkPlayer*>(one->widget))linked->beatGrid->setPlaybackEnabled(active && bool(one->resource));
            one->widget->at(0,one->duration(),false);
        }
        if (!active) QMetaObject::invokeMethod(&control,[this] {
            // The driver has joined/destroyed the callback. Complete pending
            // loads once, without waiting for another audio block or replay.
            for (auto &one:entries) {
                auto &request=data.files.requested[one->op];
                auto change=request.load(std::memory_order_acquire);
                if (change && change->kind!=graph::FileChange::Load) {
                    request.store(nullptr,std::memory_order_release);
                    auto entry=one.get();
                    QMetaObject::invokeMethod(this,[this,entry] {refused(*entry,"Position refusée : flux audio arrêté");});
                }
            }
            data.files.begin(data.values);data.files.end();
            for (auto &one:entries) {
                data.values.at(one->playing)=0;
                data.values.at(graph::Values::find(one->op,"seek"))=0;
            }
            QMetaObject::invokeMethod(this,[this] {consume();});
        });
    }
    void observed() {
        for (auto &one:entries) {
            if (one->pending) continue;
            const auto state=data.file[one->op];
            if(auto *linked=dynamic_cast<LinkPlayer*>(one->widget)) {
                linked->observed(state.leader,state.published,state.bpm,state.phase,state.synchronized,state.waiting);
            }
            if (state.resource!=one->resource.get()) continue; // queued observation of the previous file
            if(auto *linked=dynamic_cast<LinkPlayer*>(one->widget))linked->beatGrid->setPosition(state.position);
            one->ended=state.ended>0;
            one->widget->at(one->ended ? 0 : state.position,one->duration(),state.active>0);
            if(state.error)one->widget->fail(QString::fromUtf8(state.error));
        }
    }
};
} // namespace Mixer
