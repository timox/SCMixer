#pragma once
#include "Driver.h"
#include <cstdio>

// Exercise the real opening sequence against the ASIO interface, without a physical driver.
// A deliberate createBuffers error also proves that an accepted capacity is not retried.
struct AsioCapacityProbe final : Asio
{
    long availableIn, availableOut, requestedCount = 0, lastIn = 0, lastOut = 0;
    int initializations = 0, capacityReads = 0, rateReads = 0, sizeReads = 0, allocations = 0, releases = 0;
    AsioCapacityProbe(long in, long out)
        : availableIn(in)
        , availableOut(out)
    { }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, void **) override { return E_NOINTERFACE; }
    ULONG STDMETHODCALLTYPE AddRef() override { return 1; }
    ULONG STDMETHODCALLTYPE Release() override
    {
        ++releases;
        return 0;
    }
    long init(void *) override
    {
        ++initializations;
        return 1;
    }
    void name(char *) override { }
    long version() override { return 2; }
    void error(char *text) override { std::strcpy(text, "test ASIO"); }
    long start() override { return -1000; }
    long stop() override { return 0; }
    long channels(long *in, long *out) override
    {
        ++capacityReads;
        *in = availableIn;
        *out = availableOut;
        return 0;
    }
    long latencies(long *, long *) override { return -1000; }
    long buffers(long *lo, long *hi, long *size, long *step) override
    {
        ++sizeReads;
        *lo = *hi = *size = 256;
        *step = 0;
        return 0;
    }
    long canRate(double) override { return -1000; }
    long rate(double *value) override
    {
        ++rateReads;
        *value = 48000;
        return 0;
    }
    long setRate(double) override { return -1000; }
    long clockSources(void *, long *) override { return -1000; }
    long clockSource(long) override { return -1000; }
    long position(void *, void *) override { return -1000; }
    long channelInfo(void *) override { return -1000; }
    long createBuffers(void *entries, long count, long, void *) override
    {
        ++allocations;
        requestedCount = count;
        auto *ports = static_cast<Buffer *>(entries);
        for (long i = 0; i < count; ++i) {
            auto &last = ports[i].input ? lastIn : lastOut;
            last = (std::max)(last, ports[i].index + 1);
        }
        return -1000;
    }
    long disposeBuffers() override { return -1000; }
    long panel() override { return -1000; }
};
inline bool testAsioCapacity()
{
    Driver driver;
    // Keep the compiled widths; choose physical indices above 8 when the model fits.
    int first[2] = {driver.routing.logical(true) <= 248 ? 9 : 1, driver.routing.logical(false) <= 248 ? 9 : 1};
    for (int i = 0; i < driver.routing.size(); ++i) {
        auto &next = first[driver.routing.input(i) ? 0 : 1];
        driver.routing.first[i] = next;
        next += driver.routing.width(i);
    }
    const int in = driver.routing.last(true), out = driver.routing.last();
    auto attempt = [&](int availableIn, int availableOut, bool enough) {
        AsioCapacityProbe asio(availableIn, availableOut);
        driver.asio = &asio;
        AsioFormat actual;
        const auto error = driver.openStream(nullptr, 256, actual);
        std::fprintf(stderr,
                     "ASIO capacity %d/%d, required %d/%d: init=%d channels=%d rate=%d size=%d "
                     "createBuffers=%d release=%d\n",
                     availableIn, availableOut, in, out, asio.initializations, asio.capacityReads, asio.rateReads,
                     asio.sizeReads, asio.allocations, asio.releases);
        if (driver.asio || asio.releases != 1 || asio.initializations != 1 || asio.capacityReads != 1)
            return false;
        if (!enough)
            return error.contains("Capacité ASIO insuffisante") && !asio.rateReads && !asio.sizeReads
                && !asio.allocations;
        return error.contains("createBuffers") && asio.rateReads == 1 && asio.sizeReads == 1 && asio.allocations == 1
            && asio.requestedCount == driver.routing.count(true) + driver.routing.count() && asio.lastIn == in
            && asio.lastOut == out;
    };
    return (!in || attempt(in - 1, out, false)) && attempt(in, out - 1, false) && attempt(in, out, true);
}
