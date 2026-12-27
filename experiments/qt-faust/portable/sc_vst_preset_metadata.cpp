// Offline adapter: reuse SC-VST's preset decoder and macro declaration parser.
// The output is physical bounds/defaults in the original host slot order.
#include "direct/MacroRanges.h"
#include "dsp/Preset.h"
#include <fstream>
#include <iomanip>
#include <iostream>
#include <iterator>
#include <limits>

int main(int argc, char** argv) {
    if (argc != 2) return 2;
    std::ifstream file(argv[1], std::ios::binary);
    if (!file) return 2;
    const std::string bytes((std::istreambuf_iterator<char>(file)), {});
    timox::scfx::Preset preset;
    if (!preset.decode(bytes)) return 2;
    try {
        bool overflow = false;
        const auto names = timox::scfx::argumentLabels(preset.code, &overflow);
        if (overflow) return 2;
        const auto ranges = timox::scfx::macroRanges(preset.code, names);
        std::cout << std::setprecision(std::numeric_limits<float>::max_digits10);
        for (size_t i = 0; i < names.size(); ++i) {
            const auto& range = ranges[i];
            // The preset's normalized macro is converted once for the offline UI spec.
            const auto value = static_cast<float>(std::lerp(double(range[0]), double(range[1]),
                                                             double(preset.macros[i])));
            std::cout << names[i] << '\t' << range[0] << '\t' << range[1] << '\t' << value << '\n';
        }
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 2;
    }
}
