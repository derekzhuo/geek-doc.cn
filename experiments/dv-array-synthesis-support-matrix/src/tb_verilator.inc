#include "verilated.h"

#include <cstdint>
#include <cstdio>
#include <memory>

static uint8_t pattern(int index) {
    static const uint8_t values[4] = {0xa5, 0x99, 0xdd, 0x11};
    return values[index];
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto top = std::make_unique<TOP_TYPE>();
    int passed = 0;
    int failed = 0;

    top->clk = 0;
    top->we = 0;
    top->addr = 0;
    top->wdata = 0;
    top->eval();

    for (int i = 0; i < 4; ++i) {
        top->addr = i;
        top->wdata = pattern(i);
        top->we = 1;
        top->clk = 0;
        top->eval();
        top->clk = 1;
        top->eval();
        top->clk = 0;
        top->eval();
    }

    top->we = 0;
    for (int i = 0; i < 4; ++i) {
        top->addr = i;
        top->eval();
        const uint8_t expected = pattern(i);
        const uint8_t actual = top->rdata;
        const bool ok = actual == expected;
        std::printf("CHECK array=%s step=%d expected=%02x actual=%02x %s\n",
                    ARRAY_NAME, i, expected, actual, ok ? "PASS" : "FAIL");
        if (ok) ++passed; else ++failed;
    }

    std::printf("SUMMARY array=%s checks=4 passed=%d failed=%d\n",
                ARRAY_NAME, passed, failed);
    top->final();
    if (failed == 0)
        std::printf("RESULT array=%s PASS\n", ARRAY_NAME);
    return failed == 0 ? 0 : 1;
}
