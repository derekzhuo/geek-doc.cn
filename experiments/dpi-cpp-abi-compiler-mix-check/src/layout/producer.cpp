#include "packet_layout.h"

#include <stdint.h>

extern "C" void packet_fill(Packet *p, uint32_t id, uint32_t flags, uint32_t len) {
    p->id = id;
#if PACKET_LAYOUT_VERSION == 1
    (void)flags;
    p->len = len;
#else
    p->flags = flags;
    p->len = len;
#endif
}

extern "C" uint32_t packet_sizeof_probe(void) {
    return static_cast<uint32_t>(sizeof(Packet));
}
