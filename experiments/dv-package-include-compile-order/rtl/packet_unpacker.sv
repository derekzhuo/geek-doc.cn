module packet_unpacker (
    input  types_pkg::packet_t    packet,
    output common_pkg::data_word_t data,
    output logic [3:0]            len,
    output logic                  length_ok
);
    assign data      = packet.data;
    assign len       = packet.len;
    assign length_ok = (packet.len <= types_pkg::MAX_LEN);
endmodule
