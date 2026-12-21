`ifndef LEGACY_TYPES_GUARDED_SVH
`define LEGACY_TYPES_GUARDED_SVH
typedef logic [7:0] legacy_byte_t;
typedef struct packed {
    legacy_byte_t data;
    logic [3:0]   len;
} legacy_packet_t;
`endif
