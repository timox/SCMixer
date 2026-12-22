#include "Deck.h"

#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace
{
constexpr int channels = 8;
constexpr int outputChannels = 4;
constexpr int frames = 393216;

struct Event
{
    int frame;
    int deck;
    std::string parameter;
    float value;
};

std::uint16_t read16(std::istream &input)
{
    std::array<unsigned char, 2> bytes{};
    input.read(reinterpret_cast<char *>(bytes.data()), bytes.size());
    return static_cast<std::uint16_t>(bytes[0] | (bytes[1] << 8));
}

std::uint32_t read32(std::istream &input)
{
    std::array<unsigned char, 4> bytes{};
    input.read(reinterpret_cast<char *>(bytes.data()), bytes.size());
    return static_cast<std::uint32_t>(bytes[0]) | (static_cast<std::uint32_t>(bytes[1]) << 8)
        | (static_cast<std::uint32_t>(bytes[2]) << 16) | (static_cast<std::uint32_t>(bytes[3]) << 24);
}

bool readInput(const char *path, std::vector<float> &samples, std::string &error)
{
    std::ifstream input(path, std::ios::binary);
    char tag[4];
    input.read(tag, 4);
    const bool isRiff = input && !std::memcmp(tag, "RIFF", 4);
    const auto riffSize = read32(input);
    input.read(tag, 4);
    if (!isRiff || !input || std::memcmp(tag, "WAVE", 4) || riffSize < 36) {
        error = "expected a little-endian WAVE file";
        return false;
    }
    bool haveFormat = false;
    while (input.read(tag, 4)) {
        const auto size = read32(input);
        if (!std::memcmp(tag, "fmt ", 4)) {
            const auto format = read16(input);
            const auto count = read16(input);
            const auto rate = read32(input);
            (void)read32(input);
            (void)read16(input);
            const auto bits = read16(input);
            if (format != 1 || count != channels || rate != 48000 || bits != 32 || size < 16) {
                error = "expected PCM32, eight channels, 48 kHz";
                return false;
            }
            input.seekg(size - 16 + (size & 1), std::ios::cur);
            haveFormat = true;
        } else if (!std::memcmp(tag, "data", 4)) {
            if (!haveFormat || size != frames * channels * static_cast<int>(sizeof(std::int32_t))) {
                error = "unexpected WAVE data length";
                return false;
            }
            samples.resize(frames * channels);
            for (float &sample : samples) {
                const auto word = static_cast<std::int32_t>(read32(input));
                sample = static_cast<float>(static_cast<double>(word) / 2147483648.0);
            }
            if (!input) {
                error = "truncated WAVE data";
                return false;
            }
            return true;
        } else {
            input.seekg(size + (size & 1), std::ios::cur);
        }
    }
    error = "missing WAVE data chunk";
    return false;
}

bool knownParameter(const std::string &name)
{
    return name == "bassDb" || name == "bodyDb" || name == "presenceDb" || name == "airDb"
        || name == "centerHz" || name == "filterQ" || name == "lowMix" || name == "bandMix"
        || name == "highMix" || name == "cycleHz" || name == "sweepOct";
}

bool readPlan(const char *path, std::vector<Event> &events, std::string &error)
{
    std::ifstream input(path);
    std::string line;
    int previous = 0;
    while (std::getline(input, line)) {
        if (line.empty() || line[0] == '#')
            continue;
        Event event{};
        std::istringstream row(line);
        if (!(row >> event.frame >> event.deck >> event.parameter >> event.value) || event.frame < N
            || event.frame >= frames || event.frame % N || event.frame < previous || event.deck < -1
            || event.deck > 3 || !knownParameter(event.parameter) || !std::isfinite(event.value)) {
            error = "invalid transition plan row: " + line;
            return false;
        }
        previous = event.frame;
        events.push_back(event);
    }
    if (!input.eof() || events.empty()) {
        error = "empty or unreadable transition plan";
        return false;
    }
    return true;
}

void apply(Deck &deck, const Event &event)
{
    MapUI &ui = event.parameter == "bassDb" || event.parameter == "bodyDb" || event.parameter == "presenceDb"
            || event.parameter == "airDb"
        ? deck.controls
        : deck.filter;
    ui.setParamValue(event.parameter, event.value);
}
}

int main(int argc, char **argv)
{
    if (argc != 4) {
        std::fprintf(stderr, "usage: transition transition-input.wav transitions.tsv candidate.raw\n");
        return 2;
    }
    std::vector<float> input;
    std::vector<Event> events;
    std::string error;
    if (!readInput(argv[1], input, error) || !readPlan(argv[2], events, error)) {
        std::fprintf(stderr, "%s\n", error.c_str());
        return 1;
    }
    std::array<Deck, 4> decks;
    for (auto &deck : decks)
        deck.enabled = true;
    decks[0].cue = true;
    std::vector<float> output(frames * outputChannels);
    std::size_t nextEvent = 0;
    for (int frame = 0; frame < frames; frame += N) {
        while (nextEvent < events.size() && events[nextEvent].frame == frame) {
            const Event &event = events[nextEvent++];
            if (event.deck < 0) {
                for (auto &deck : decks)
                    apply(deck, event);
            } else {
                apply(decks[event.deck], event);
            }
        }
        float sum[outputChannels][N]{};
        for (int deck = 0; deck < 4; ++deck) {
            float left[N], right[N];
            for (int sample = 0; sample < N; ++sample) {
                left[sample] = input[(frame + sample) * channels + deck * 2];
                right[sample] = input[(frame + sample) * channels + deck * 2 + 1];
            }
            float *pair[] = {left, right};
            decks[deck].render(pair, sum);
        }
        for (int sample = 0; sample < N; ++sample)
            for (int channel = 0; channel < outputChannels; ++channel)
                output[(frame + sample) * outputChannels + channel] = sum[channel][sample];
    }
    if (nextEvent != events.size()) {
        std::fprintf(stderr, "transition plan was not fully consumed\n");
        return 1;
    }
    for (float value : output) {
        if (!std::isfinite(value)) {
            std::fprintf(stderr, "non-finite DSP output\n");
            return 1;
        }
    }
    std::ofstream file(argv[3], std::ios::binary | std::ios::trunc);
    file.write(reinterpret_cast<const char *>(output.data()), output.size() * sizeof(float));
    if (!file) {
        std::fprintf(stderr, "cannot write candidate output\n");
        return 1;
    }
}
