#include "Vtb_top.h"
#include "verilated.h"

#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

extern "C" int stimulus_init(const char* mode, uint32_t seed, uint32_t count, const char* path);

namespace {

std::string plusarg(int argc, char** argv, const char* name, const std::string& fallback) {
    const std::string prefix = std::string("+") + name + "=";
    for (int i = 1; i < argc; ++i) {
        const std::string arg(argv[i]);
        if (arg.rfind(prefix, 0) == 0)
            return arg.substr(prefix.size());
    }
    return fallback;
}

uint32_t parse_u32(const std::string& value, const char* name) {
    char* end = nullptr;
    const unsigned long long parsed = std::strtoull(value.c_str(), &end, 10);
    if (!end || *end != '\0' || parsed > 0xffffffffull) {
        std::fprintf(stderr, "STIM_ERROR invalid_%s value=%s\n", name, value.c_str());
        std::exit(2);
    }
    return static_cast<uint32_t>(parsed);
}

}  // namespace

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);

    const std::string mode = plusarg(argc, argv, "MODE", "stream");
    const std::string path = plusarg(argc, argv, "FILE", "stimulus.bin");
    const uint32_t seed = parse_u32(plusarg(argc, argv, "SEED", "20261217"), "seed");
    const uint32_t count = parse_u32(plusarg(argc, argv, "TXNS", "10000"), "txns");

    const int init_rc = stimulus_init(mode.c_str(), seed, count, path.c_str());
    if (init_rc != 0)
        return init_rc;

    Vtb_top top;
    top.clk = 0;
    top.rst_n = 0;
    top.n_txns = count;
    top.eval();
    for (int i = 0; i < 3; ++i) {
        top.clk = 0;
        top.eval();
        top.clk = 1;
        top.eval();
    }
    top.rst_n = 1;

    const uint64_t watchdog = static_cast<uint64_t>(count) + 1000;
    uint64_t cycles = 0;
    while (!Verilated::gotFinish() && cycles < watchdog) {
        top.clk = 0;
        top.eval();
        if (Verilated::gotFinish())
            break;
        top.clk = 1;
        top.eval();
        ++cycles;
    }

    int rc = 0;
    if (!Verilated::gotFinish()) {
        std::fprintf(stderr, "STIM_ERROR watchdog cycles=%" PRIu64 " txns=%" PRIu32 "\n",
                     cycles, count);
        rc = 3;
    } else {
        rc = static_cast<int>(top.tb_status);
    }
    top.final();
    return rc;
}
