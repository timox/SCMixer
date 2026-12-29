#pragma once

struct AsioFormat
{
    static constexpr int engineRate = 48000;
    double rate = 0;
    long lo = 0, hi = 0, size = 0, step = 0;
    long rateCheck = 0;
    static bool supported(long n, long lo, long hi, long step)
    {
        if (n <= 0 || n < lo || n > hi)
            return false;
        if (lo == hi)
            return true;
        if (step == -1)
            return (n & (n - 1)) == 0;
        return step == 0 || (step > 0 && (n - lo) % step == 0);
    }
};
