typedef logic [7:0] legacy_byte_t;
typedef struct packed {
    legacy_byte_t data;
    logic [3:0]   len;
} legacy_packet_t;
