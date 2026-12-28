// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Control-thread decoding only. Playback, resampling, cursor and channel DSP
// belong to Faust. libsndfile is already the project's SC file-format library.
#ifdef _WIN32
#include <windows.h>
#define ENABLE_SNDFILE_WINDOWS_PROTOTYPES 1
#endif
#include <sndfile.h>
#include <faust/gui/Soundfile.h>
#include <faust/gui/MapUI.h>
#include <faust/dsp/dsp.h>
#include <filesystem>
#include <limits>
#include <memory>
#include <stdexcept>
#include <vector>

inline std::unique_ptr<Soundfile> loadFileResource(const std::filesystem::path &path, int width, dsp &preparation)
{
    SF_INFO info{};
#ifdef _WIN32
    SNDFILE *file=sf_wchar_open(path.c_str(),SFM_READ,&info);
#else
    SNDFILE *file=sf_open(path.c_str(),SFM_READ,&info);
#endif
    if (!file) throw std::runtime_error(std::string("Ouverture du fichier · ")+sf_strerror(nullptr));
    try {
        const int format=info.format & SF_FORMAT_TYPEMASK;
        if (format!=SF_FORMAT_WAV && format!=SF_FORMAT_WAVEX && format!=SF_FORMAT_RF64 &&
            format!=SF_FORMAT_AIFF && format!=SF_FORMAT_FLAC)
            throw std::runtime_error("Format du fichier non pris en charge : WAV, AIFF ou FLAC requis");
        if (info.frames<=0 || info.frames>std::numeric_limits<int>::max()-BUFFER_SIZE || info.channels<1 || info.samplerate<1)
            throw std::runtime_error("Dimensions du fichier incompatibles avec le Soundfile FAUST officiel");
        if (width<1 || width>16 || preparation.getNumInputs()!=2 || preparation.getNumOutputs()!=1)
            throw std::runtime_error("DSP de préparation du lecteur FAUST incompatible");
        preparation.init(info.samplerate);
        MapUI ui;preparation.buildUserInterface(&ui);
        float *gain=ui.getParamZone("gain");
        if (!gain) throw std::runtime_error("Gain du DSP de préparation FAUST absent");
        // Null source pointers allocate the official Soundfile once, without a
        // second decoded PCM copy. Every unused part references its silent region.
        std::vector<const double*> channels(width,nullptr);
        std::unique_ptr<Soundfile> result(createSoundfileFromParts<double>({{channels,int(info.frames),info.samplerate}}));
        auto target=static_cast<double**>(result->fBuffers);
        constexpr int block=1024;
        std::vector<float> interleaved(size_t(block)*info.channels);
        std::vector<float> planar(size_t(block)*info.channels);
        float sum[block], silence[block]{};
        for (sf_count_t offset=0;offset<info.frames;) {
            const int count=int(std::min<sf_count_t>(block,info.frames-offset));
            if (sf_readf_float(file,interleaved.data(),count)!=count)
                throw std::runtime_error(std::string("Décodage du fichier incomplet · ")+sf_strerror(file));
            for (int c=0;c<info.channels;++c)
                for (int n=0;n<count;++n)
                    planar[size_t(c)*block+n]=interleaved[size_t(n)*info.channels+c];
            for (int c=0;c<width;++c) {
                std::copy_n(silence,count,sum);
                // The host chooses channel pointers only. ALL summation/gain is
                // computed by the one compiled Faust preparation DSP.
                const int first=c<info.channels ? c : c%info.channels;
                for (int input=first;input<info.channels;input+=width) {
                    const bool last=input+width>=info.channels;
                    *gain=last ? std::min(1.f,float(width)/info.channels) : 1.f;
                    float *inputs[]={sum,planar.data()+size_t(input)*block}, *outputs[]={sum};
                    preparation.compute(count,inputs,outputs);
                }
                for (int n=0;n<count;++n) target[c][offset+n]=sum[n];
            }
            offset+=count;
        }
        if (sf_error(file)!=SF_ERR_NO_ERROR)
            throw std::runtime_error(std::string("Décodage du fichier · ")+sf_strerror(file));
        const int closed=sf_close(file);file=nullptr;
        if (closed) throw std::runtime_error(std::string("Fermeture du fichier · ")+sf_error_number(closed));
        return result;
    } catch (const std::exception &error) {
        const int closed=file ? sf_close(file) : 0;
        if (closed) throw std::runtime_error(std::string(error.what())+" ; fermeture · "+sf_error_number(closed));
        throw;
    } catch (...) {
        const int closed=file ? sf_close(file) : 0;
        if (closed) throw std::runtime_error(std::string("Chargement interrompu ; fermeture · ")+sf_error_number(closed));
        throw;
    }
}
