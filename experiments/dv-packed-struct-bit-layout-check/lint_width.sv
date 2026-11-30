module lint_width (
    input  logic [7:0]  tag,
    input  logic [3:0]  channel,
    input  logic        valid,
    input  logic [6:0]  seq,
    input  logic [11:0] reserved,
    output logic [30:0] narrow_wire
);
    import packet_pkg::*;
    control_packet_t packet;

    always_comb begin
        packet.tag = tag;
        packet.channel = channel;
        packet.valid = valid;
        packet.seq = seq;
        packet.reserved = reserved;
    end

    // Deliberate 32-to-31-bit truncation for the independent lint check.
    assign narrow_wire = packet;
endmodule
