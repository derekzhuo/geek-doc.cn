#include "sim_kernel.hpp"

void Datapath::push(uint32_t sample) {
    MixCore<uint32_t> core;
    signature = core.step(signature, sample);
    fifo.push_back(sample);
}

uint32_t Datapath::drain_cycles(uint32_t cycles) {
    uint32_t acc = signature;
    for (uint32_t i = 0; i < cycles && !fifo.empty(); ++i) {
        MixCore<uint32_t> core;
        acc = core.step(acc, fifo.back());
        fifo.pop_back();
    }
    signature = acc;
    return acc;
}
