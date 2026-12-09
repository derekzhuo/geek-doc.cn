#include "packet_layout.h"

#include <cstdio>

extern "C" void packet_fill(Packet *p, uint32_t id, uint32_t flags, uint32_t len);
extern "C" uint32_t packet_sizeof_probe(void);

int main() {
    Packet stk[2];
    packet_fill(&stk[0], 101, 0x7, 4096);
    packet_fill(&stk[1], 202, 0x9, 8192);
    std::printf("CONSUMER sizeof(Packet)=%zu probe=%u\n",
                sizeof(Packet), packet_sizeof_probe());
#if PACKET_LAYOUT_VERSION == 1
    std::printf("P0 id=%u len=%u\n", stk[0].id, stk[0].len);
    std::printf("P1 id=%u len=%u\n", stk[1].id, stk[1].len);
#else
    std::printf("P0 id=%u flags=%u len=%u\n", stk[0].id, stk[0].flags, stk[0].len);
    std::printf("P1 id=%u flags=%u len=%u\n", stk[1].id, stk[1].flags, stk[1].len);
#endif
    return 0;
}
