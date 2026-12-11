#pragma once

namespace scmixer::eq3 {

struct Parameters {
  float lowGainDb = 0.0F;
  float lowFrequencyHz = 80.0F;
  float lowSlope = 0.5F;
  float midGainDb = 0.0F;
  float midFrequencyHz = 1000.0F;
  float midQ = 0.7F;
  float highGainDb = 0.0F;
  float highFrequencyHz = 8000.0F;
  float highSlope = 0.5F;
  bool bypass = false;
};

class Eq3 {
public:
  struct Biquad {
    void set(float b0, float b1, float b2, float a0, float a1, float a2);
    void reset();
    float process(float sample) noexcept;

    float b0 = 1.0F;
    float b1 = 0.0F;
    float b2 = 0.0F;
    float a1 = 0.0F;
    float a2 = 0.0F;
    float z1 = 0.0F;
    float z2 = 0.0F;
  };

  void prepare(double sampleRate);
  void reset();
  void setParameters(const Parameters& parameters);
  void process(float* left, float* right, int samples) noexcept;

private:
  void update();

  double sampleRate_ = 48000.0;
  Parameters parameters_;
  Biquad low_[2];
  Biquad mid_[2];
  Biquad high_[2];
};

} // namespace scmixer::eq3
