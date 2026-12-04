#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>

#include "sim_kernel.hpp"

int main(int argc, char** argv) {
    bool crash = false;
    uint32_t cycles = 2000000;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--crash") == 0) {
            crash = true;
        } else if (std::strcmp(argv[i], "--cycles") == 0 && i + 1 < argc) {
            cycles = static_cast<uint32_t>(std::stoul(argv[++i]));
        }
    }

    TrafficModel model;
    if (crash) {
        const uint32_t* null_config = nullptr;
        uint32_t r = model.faulting_run(null_config, cycles);
        std::printf("unexpected reachability, result=%u\n", r);
        return 2;
    }

    uint32_t signature = model.run(cycles);
    std::printf("cycles=%u signature=%08x\n", cycles, signature);
    return 0;
}
