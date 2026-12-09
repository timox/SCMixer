#include "Eq3.h"

#include <algorithm>
#include <cmath>

namespace scmixer::eq3 {
namespace {

constexpr float kPi = 3.14159265358979323846F;

float clampFrequency(float frequency, double sampleRate) {
  return std::clamp(frequency, 10.0F, static_cast<float>(sampleRate * 0.45));
}

void setLowShelf(Eq3::Biquad& filter, float frequency, float gainDb, float slope, double sampleRate) {
  const float a = std::pow(10.0F, gainDb / 40.0F);
  const float w = 2.0F * kPi * clampFrequency(frequency, sampleRate) / static_cast<float>(sampleRate);
  const float cs = std::cos(w);
  const float sn = std::sin(w);
  const float s = std::clamp(slope, 0.1F, 1.0F);
  const float alpha = sn * 0.5F * std::sqrt((a + 1.0F / a) * (1.0F / s - 1.0F) + 2.0F);
  const float beta = 2.0F * std::sqrt(a) * alpha;
  filter.set(a * ((a + 1.0F) - (a - 1.0F) * cs + beta),
             2.0F * a * ((a - 1.0F) - (a + 1.0F) * cs),
             a * ((a + 1.0F) - (a - 1.0F) * cs - beta),
             (a + 1.0F) + (a - 1.0F) * cs + beta,
             -2.0F * ((a - 1.0F) + (a + 1.0F) * cs),
             (a + 1.0F) + (a - 1.0F) * cs - beta);
}

void setPeak(Eq3::Biquad& filter, float frequency, float gainDb, float q, double sampleRate) {
  const float a = std::pow(10.0F, gainDb / 40.0F);
  const float w = 2.0F * kPi * clampFrequency(frequency, sampleRate) / static_cast<float>(sampleRate);
  const float alpha = std::sin(w) / (2.0F * std::clamp(q, 0.05F, 10.0F));
  const float cs = std::cos(w);
  filter.set(1.0F + alpha * a, -2.0F * cs, 1.0F - alpha * a,
             1.0F + alpha / a, -2.0F * cs, 1.0F - alpha / a);
}

void setHighShelf(Eq3::Biquad& filter, float frequency, float gainDb, float slope, double sampleRate) {
  const float a = std::pow(10.0F, gainDb / 40.0F);
  const float w = 2.0F * kPi * clampFrequency(frequency, sampleRate) / static_cast<float>(sampleRate);
  const float cs = std::cos(w);
  const float sn = std::sin(w);
  const float s = std::clamp(slope, 0.1F, 1.0F);
  const float alpha = sn * 0.5F * std::sqrt((a + 1.0F / a) * (1.0F / s - 1.0F) + 2.0F);
  const float beta = 2.0F * std::sqrt(a) * alpha;
  filter.set(a * ((a + 1.0F) + (a - 1.0F) * cs + beta),
             -2.0F * a * ((a - 1.0F) + (a + 1.0F) * cs),
             a * ((a + 1.0F) + (a - 1.0F) * cs - beta),
             (a + 1.0F) - (a - 1.0F) * cs + beta,
             2.0F * ((a - 1.0F) - (a + 1.0F) * cs),
             (a + 1.0F) - (a - 1.0F) * cs - beta);
}

} // namespace

void Eq3::Biquad::set(float nextB0, float nextB1, float nextB2, float a0, float nextA1, float nextA2) {
  b0 = nextB0 / a0;
  b1 = nextB1 / a0;
  b2 = nextB2 / a0;
  a1 = nextA1 / a0;
  a2 = nextA2 / a0;
}

void Eq3::Biquad::reset() {
  z1 = 0.0F;
  z2 = 0.0F;
}

float Eq3::Biquad::process(float sample) noexcept {
  const float output = b0 * sample + z1;
  z1 = b1 * sample - a1 * output + z2;
  z2 = b2 * sample - a2 * output;
  return output;
}

void Eq3::prepare(double sampleRate) {
  sampleRate_ = std::max(1000.0, sampleRate);
  update();
  reset();
}

void Eq3::reset() {
  for (auto channel : {0, 1}) {
    low_[channel].reset();
    mid_[channel].reset();
    high_[channel].reset();
  }
}

void Eq3::setParameters(const Parameters& parameters) {
  parameters_ = parameters;
  update();
}

void Eq3::process(float* left, float* right, int samples) noexcept {
  if (parameters_.bypass || left == nullptr || right == nullptr) return;
  for (int sample = 0; sample < samples; ++sample) {
    left[sample] = high_[0].process(mid_[0].process(low_[0].process(left[sample])));
    right[sample] = high_[1].process(mid_[1].process(low_[1].process(right[sample])));
  }
}

void Eq3::update() {
  for (auto channel : {0, 1}) {
    setLowShelf(low_[channel], parameters_.lowFrequencyHz, parameters_.lowGainDb, parameters_.lowSlope, sampleRate_);
    setPeak(mid_[channel], parameters_.midFrequencyHz, parameters_.midGainDb, parameters_.midQ, sampleRate_);
    setHighShelf(high_[channel], parameters_.highFrequencyHz, parameters_.highGainDb, parameters_.highSlope, sampleRate_);
  }
}

} // namespace scmixer::eq3
