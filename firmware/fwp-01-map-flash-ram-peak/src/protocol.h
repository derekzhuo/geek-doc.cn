#ifndef FWP01_PROTOCOL_H
#define FWP01_PROTOCOL_H

#include "fwp_types.h"

extern uint8_t protocol_address;
extern uint8_t tx_frame[256];

void protocol_init(void);
uint32_t protocol_build(uint32_t payload);

#endif
