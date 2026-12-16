#include "dpi_control.h"

#include <cstdio>

static int dpi_crash_enabled = 0;

void dpi_set_crash(int enabled) {
    dpi_crash_enabled = enabled;
}

extern "C" __attribute__((noinline))
void inspect_packet(int cycle, int token) {
    volatile int local_marker = token + 7;
    int *volatile packet = nullptr;

    std::printf("DPI_ENTER cycle=%d token=%d marker=%d crash=%d\n",
                cycle, token, static_cast<int>(local_marker),
                dpi_crash_enabled);
    std::fflush(stdout);

    if (dpi_crash_enabled) {
        *packet = static_cast<int>(local_marker);
    } else {
        std::printf("DPI_NORMAL cycle=%d marker=%d\n",
                    cycle, static_cast<int>(local_marker));
    }
}
