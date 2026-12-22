#include "protocol.h"
#include "support.h"

uint8_t protocol_address = 0x42u;
uint8_t tx_frame[256];

static const uint8_t frame_header[16] = {
    0xa5u, 0x5au, 0x00u, 0x10u,
    0x01u, 0x02u, 0x03u, 0x04u,
    0x05u, 0x06u, 0x07u, 0x08u,
    0x09u, 0x0au, 0x0bu, 0x0cu
};

void protocol_init(void)
{
    uint32_t i;

    for (i = 0; i < sizeof(frame_header); ++i) {
        tx_frame[i] = frame_header[i];
    }
    tx_frame[16] = protocol_address;
}

uint32_t protocol_build(uint32_t payload)
{
    uint32_t i;

    for (i = 0; i < 32u; ++i) {
        tx_frame[i + 17u] = (uint8_t)(payload >> (i & 3u));
    }
    tx_frame[49] = (uint8_t)checksum_fletcher16(tx_frame, 49u);
    return tx_frame[49] + tx_frame[16];
}
