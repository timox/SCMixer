#include "Eq3.h"

#include <cassert>
#include <cmath>
#include <vector>

using scmixer::eq3::Eq3;
using scmixer::eq3::Parameters;

int main() {
  Eq3 eq;
  eq.prepare(48000.0);

  std::vector<float> left(256, 0.0F);
  std::vector<float> right(256, 0.0F);
  left[0] = 1.0F;
  right[0] = 1.0F;
  eq.process(left.data(), right.data(), static_cast<int>(left.size()));
  for (int i = 0; i < 256; ++i) {
    assert(std::isfinite(left[i]) && std::isfinite(right[i]));
    assert(std::abs(left[i] - right[i]) < 0.000001F);
  }
  assert(std::abs(left[0] - 1.0F) < 0.0001F);

  Parameters boost;
  boost.lowGainDb = 12.0F;
  boost.lowFrequencyHz = 80.0F;
  eq.reset();
  eq.setParameters(boost);
  left.assign(4096, 0.25F);
  right.assign(4096, 0.25F);
  eq.process(left.data(), right.data(), static_cast<int>(left.size()));
  assert(left.back() > 0.45F);

  boost.lowFrequencyHz = 100000.0F;
  boost.midQ = 10.0F;
  boost.highFrequencyHz = 100000.0F;
  eq.setParameters(boost);
  eq.process(left.data(), right.data(), static_cast<int>(left.size()));
  for (float sample : left) assert(std::isfinite(sample));
}
