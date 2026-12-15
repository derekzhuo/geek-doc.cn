#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <sys/resource.h>

#include "Vrss_top.h"
#include "Vrss_top___024root.h"

#ifndef MODEL_LANES
#error "MODEL_LANES must match the Verilator -GN_LANES value"
#endif

static long read_vm_rss_kb() {
    std::ifstream status("/proc/self/status");
    std::string line;
    while (std::getline(status, line)) {
        if (line.rfind("VmRSS:", 0) == 0) {
            long kb = -1;
            if (std::sscanf(line.c_str(), "VmRSS: %ld kB", &kb) == 1) {
                return kb;
            }
        }
    }
    return -1;
}

static uint64_t mix_signature(uint64_t sig, uint64_t value) {
    sig ^= value + 0x9e3779b97f4a7c15ULL + (sig << 6) + (sig >> 2);
    return sig;
}

int main(int argc, char **argv) {
    uint64_t cycles = 100000;
    uint32_t input_add = 0;
    int lanes = 1;

    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--cycles") == 0 && i + 1 < argc) {
            cycles = std::strtoull(argv[++i], nullptr, 10);
        } else if (std::strcmp(argv[i], "--input-add") == 0 && i + 1 < argc) {
            input_add = static_cast<uint32_t>(std::strtoul(argv[++i], nullptr, 0));
        } else if (std::strcmp(argv[i], "--lanes") == 0 && i + 1 < argc) {
            lanes = std::atoi(argv[++i]);
        } else {
            std::fprintf(stderr,
                         "usage: %s [--cycles N] [--input-add X] [--lanes N]\n",
                         argv[0]);
            return 2;
        }
    }

    if (lanes != MODEL_LANES) {
        std::fprintf(stderr,
                     "--lanes=%d does not match compiled MODEL_LANES=%d\n",
                     lanes, MODEL_LANES);
        return 2;
    }

    const long rss_before_kb = read_vm_rss_kb();
    Vrss_top top;
    const long rss_after_ctor_kb = read_vm_rss_kb();

    top.clk = 0;
    top.rst_n = 0;
    top.sample = 0;

    auto tick = [&]() {
        top.clk = 0;
        top.eval();
        top.clk = 1;
        top.eval();
    };

    tick();
    tick();
    top.rst_n = 1;

    uint64_t signature = 0;
    for (uint64_t cycle = 0; cycle < cycles; ++cycle) {
        const uint32_t sample =
            static_cast<uint32_t>(cycle) * 1664525u + 1013904223u + input_add;
        top.sample = sample;
        tick();
        signature = mix_signature(signature, top.hash);
    }

    const long rss_final_kb = read_vm_rss_kb();
    struct rusage usage {};
    if (getrusage(RUSAGE_SELF, &usage) != 0) {
        usage.ru_maxrss = -1;
    }

    std::printf("MODEL lanes=%d top_bytes=%zu root_bytes=%zu\n",
                lanes, sizeof(Vrss_top), sizeof(Vrss_top___024root));
    std::printf("RSS_POINT before_ctor_kb=%ld after_ctor_kb=%ld final_kb=%ld\n",
                rss_before_kb, rss_after_ctor_kb, rss_final_kb);
    std::printf("RUN lanes=%d cycles=%llu input_add=%u signature=%016llx self_peak_kb=%ld\n",
                lanes, static_cast<unsigned long long>(cycles), input_add,
                static_cast<unsigned long long>(signature), usage.ru_maxrss);
    return 0;
}
