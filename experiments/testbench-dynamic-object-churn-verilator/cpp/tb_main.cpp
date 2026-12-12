#include "Vtb_top.h"
#include "Vtb_top___024root.h"
#include "Vtb_top_tb_top.h"
#include "verilated.h"

#include <cstdio>
#include <cstring>
#include <ctime>

static long long now_ns() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return static_cast<long long>(ts.tv_sec) * 1000000000LL + ts.tv_nsec;
}

// 读取 /proc/self/status 的 VmHWM（峰值驻留内存，单位 KB）；
// 容器内没有 /usr/bin/time，进程内自测可保证每个模式独立计费
static long read_rss_hwm_kb() {
    FILE* f = fopen("/proc/self/status", "r");
    if (!f) return -1;
    char line[256];
    long kb = -1;
    while (fgets(line, sizeof(line), f)) {
        if (std::strncmp(line, "VmHWM:", 6) == 0) {
            std::sscanf(line + 6, "%ld", &kb);
            break;
        }
    }
    fclose(f);
    return kb;
}

static const char* plusarg_value(int argc, char** argv, const char* key) {
    size_t klen = std::strlen(key);
    for (int i = 1; i < argc; ++i) {
        if (std::strncmp(argv[i], key, klen) == 0) return argv[i] + klen;
    }
    return "";
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    const char* mode = plusarg_value(argc, argv, "+MODE=");
    if (mode[0] == '\0') mode = "NEW";

    Vtb_top* tb = new Vtb_top;
    tb->rootp->tb_top->clk = 0;
    tb->eval();

    const long long t0 = now_ns();
    long ticks = 0;
    while (!Verilated::gotFinish() && ticks < 200000000L) {
        tb->rootp->tb_top->clk = !tb->rootp->tb_top->clk;
        tb->eval();
        ++ticks;
    }
    const long long elapsed_ns = now_ns() - t0;
    const long rss_kb = read_rss_hwm_kb();

    if (!Verilated::gotFinish()) {
        std::fprintf(stderr, "WATCHDOG: simulation did not finish within %ld ticks\n", ticks);
    }

    std::printf("METRIC mode=%s elapsed_ns=%lld rss_hwm_kb=%ld ticks=%ld\n",
                mode, elapsed_ns, rss_kb, ticks);

    delete tb;
    return Verilated::gotFinish() ? 0 : 2;
}
