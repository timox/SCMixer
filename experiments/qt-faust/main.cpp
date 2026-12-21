#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <algorithm>
#include <cmath>
#include <QDebug>
#include <faust/dsp/dsp.h>
#include <faust/gui/MapUI.h>
#include <faust/gui/meta.h>
#include "deckEq.hpp"
#undef FAUSTCLASS
#include "deckVcf.hpp"
constexpr int N = 64, frames = 196608;
struct Deck
{
    deckEq eq;
    deckVcf vcf;
    MapUI controls, filter;
    float tmp[2][N], filtered[2][N];
    bool enabled = false, cue = false;
    Deck()
    {
        eq.init(48000);
        vcf.init(48000);
        eq.buildUserInterface(&controls);
        vcf.buildUserInterface(&filter);
    }
    void render(float **in, float out[][N])
    {
        float *a[] = {tmp[0], tmp[1]}, *b[] = {filtered[0], filtered[1]};
        eq.compute(N, in, a);
        if (enabled)
            vcf.compute(N, a, b);
        for (int ch = 0; ch < 2; ch++)
            for (int j = 0; j < N; j++) {
                float y = (enabled ? b : a)[ch][j] * 0.7071067811865475f;
                out[ch][j] += y;
                if (cue)
                    out[2 + ch][j] += y;
            }
    }
};
static Deck decks[4];
static float input8[8][1024], capture[4][frames];
int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    decks[0].cue = true;
    if (app.arguments().contains("--filter"))
        for (auto &d : decks)
            d.enabled = true;
    if (app.arguments().contains("--boost"))
        decks[0].controls.setParamValue("bassDb", 6);
    for (int i = 0; i < 8; i++)
        for (int j = 0; j < 1024; j++)
            input8[i][j] = .03 * sin((i * 5 + 2) * 2 * M_PI * j / 1024 + 0.05 * i)
                + .00231 * sin((i * 11 + 57) * 2 * M_PI * j / 1024 + 0.42)
                + .007 * cos((i * 43 + 113) * 2 * M_PI * j / 1024);
    QElapsedTimer t;
    t.start();
    for (int k = 0; k < frames * 2; k += N) {
        float out[4][N] = {};
        for (int i = 0; i < 4; i++) {
            float *in[] = {input8[2 * i] + k % 1024, input8[2 * i + 1] + k % 1024};
            decks[i].render(in, out);
        }
        if (k >= frames)
            for (int ch = 0; ch < 4; ch++)
                std::copy_n(out[ch], N, capture[ch] + k - frames);
    }
    qInfo() << t.nsecsElapsed() * 1e-6 << "ms";
    if (argc < 2 || app.arguments()[1].startsWith("-")) {
        qCritical() << "Specify an output .raw file";
        return 2;
    }
    QFile file(app.arguments()[1]);
    for (auto &channel : capture) {
        float peak = 0;
        for (float x : channel) {
            if (!std::isfinite(x)) {
                qCritical() << "Non-finite output";
                return 3;
            }
            peak = std::max(peak, std::abs(x));
        }
        if (!peak) {
            qCritical() << "Silent output";
            return 4;
        }
    }
    if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly)
        || file.write(reinterpret_cast<const char *>(capture), sizeof(capture)) != sizeof(capture) || !file.flush()) {
        qCritical() << file.errorString();
        return 1;
    }
    return 0;
}
