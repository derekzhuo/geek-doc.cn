package packet_pkg;
    // Wire protocol: 32 bits total, with an explicit 12-bit reserved tail.
    // Do not derive protocol offsets from this declaration in the testbench.
    typedef struct packed {
        logic [7:0]  tag;
        logic [3:0]  channel;
`ifdef SWAP_VALID_SEQUENCE
        logic [6:0]  seq;
        logic        valid;
`else
        logic        valid;
        logic [6:0]  seq;
`endif
        logic [11:0] reserved;
    } control_packet_t;
endpackage
