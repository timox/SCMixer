#include <jack/jack.h>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <unistd.h>
#include <cstring>
static jack_nframes_t period;
jack_port_t *in[4], *out[8];
float signal8[8][1024], capture[4][196608];
std::atomic<bool> done{false};
unsigned pos;
std::atomic<bool> recording{false}, interrupted{false};
int xrun(void *)
{
    if (recording.load())
        interrupted = true;
    return 0;
}
struct Timeline
{
    jack_client_t *client;
    jack_nframes_t expected = 0;
    unsigned check(jack_nframes_t n)
    {
        const auto now = jack_last_frame_time(client);
        if (recording.load() && (n != period || now != expected))
            interrupted = true;
        expected = now + n;
        // The stimulus still spans 1024 samples, even at smaller JACK periods.
        return (now / period * period) % 1024;
    }
};
int generate(jack_nframes_t n, void *ptr)
{
    const unsigned phase = static_cast<Timeline *>(ptr)->check(n);
    for (int i = 0; i < 8; i++) {
        auto p = (float *)jack_port_get_buffer(out[i], n);
        for (unsigned j = 0; j < n; j++)
            p[j] = signal8[i][(phase + j) % 1024];
    }
    return 0;
}
int process(jack_nframes_t n, void *ptr)
{
    const unsigned phase = static_cast<Timeline *>(ptr)->check(n);
    if (!pos && phase)
        return 0;
    if (pos >= 196608 && pos + n <= 393216)
        for (int i = 0; i < 4; i++)
            memcpy(&capture[i][pos - 196608], jack_port_get_buffer(in[i], n), n * sizeof(float));
    pos += n;
    if (pos == 196608)
        recording = true;
    if (n != period)
        interrupted = true;
    if (pos >= 393216) {
        recording = false;
        done = true;
    }
    return 0;
}
int main(int argc, char **argv)
{
    if (argc != 3 || (strcmp(argv[1], "MixBench") && strcmp(argv[1], "SCMixer"))) {
        fprintf(stderr, "usage: drive MixBench|SCMixer output.raw (isolated JACK graph only)\n");
        return 2;
    }
    auto fail = [](const char *why) {
        fprintf(stderr, "%s\n", why);
        return 1;
    };
    auto c = jack_client_open("mixxxQA", JackNoStartServer, nullptr);
    auto g = jack_client_open("mixxxQAplay", JackNoStartServer, nullptr);
    if (!g || !c || ((period = jack_get_buffer_size(c)) != 256 && period != 1024) || jack_get_sample_rate(c) != 48000)
        return fail("need JACK 48000 / 256 or 1024");
    fprintf(stderr, "JACK 48000 Hz / %u frames\n", period);
    for (int i = 0; i < 8; i++) {
        char b[20];
        sprintf(b, "deck%d", i);
        out[i] = jack_port_register(g, b, JACK_DEFAULT_AUDIO_TYPE, JackPortIsOutput, 0);
        if (!out[i])
            return fail("generator port failed");
        for (int j = 0; j < 1024; j++)
            signal8[i][j] = .03 * sin((i * 5 + 2) * 2 * M_PI * j / 1024 + 0.05 * i)
                + .00231 * sin((i * 11 + 57) * 2 * M_PI * j / 1024 + 0.42)
                + .007 * cos((i * 43 + 113) * 2 * M_PI * j / 1024);
    }
    for (int i = 0; i < 4; i++) {
        char b[20];
        sprintf(b, "read%d", i);
        in[i] = jack_port_register(c, b, JACK_DEFAULT_AUDIO_TYPE, JackPortIsInput, 0);
        if (!in[i])
            return fail("recorder port failed");
    }
    Timeline play{g}, record{c};
    if (jack_set_xrun_callback(g, xrun, nullptr) || jack_set_xrun_callback(c, xrun, nullptr))
        return fail("JACK xrun monitor unavailable");
    if (jack_set_process_callback(g, generate, &play) || jack_activate(g))
        return fail("generator failed");
    if (jack_set_process_callback(c, process, &record) || jack_activate(c))
        return fail("recorder failed");
    for (int i = 0; i < 8; i++) {
        char b[40];
        sprintf(b, "%s:in_%d", argv[1], i + 1);
        if (jack_connect(g, jack_port_name(out[i]), b))
            return fail("input connection failed");
    }
    for (int i = 0; i < 4; i++) {
        char b[40];
        sprintf(b, "%s:out_%d", argv[1], i + 1);
        if (jack_connect(c, b, jack_port_name(in[i])))
            return fail("output connection failed");
    }
    for (int i = 0; i < 160 && !done; i++)
        usleep(100000);
    jack_client_close(g);
    jack_client_close(c);
    if (!done)
        return fail("capture incomplete");
    if (interrupted)
        return fail("JACK xrun or discontinuous frame clock during recording");
    for (unsigned j = 0; j < 196608; j++) {
        bool silent = true;
        for (auto &ch : capture) {
            if (!std::isfinite(ch[j]))
                return fail("non-finite sample");
            if (ch[j] != 0)
                silent = false;
        }
        if (silent)
            return fail("unexpected silence in test signal");
    }
    auto f = fopen(argv[2], "wbx");
    if (!f)
        return fail("cannot create recording");
    bool ok = fwrite(capture, sizeof(capture), 1, f) == 1;
    if (fclose(f) || !ok)
        return fail("recording failed");
}
