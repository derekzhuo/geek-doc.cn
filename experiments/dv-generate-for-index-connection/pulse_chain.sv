`timescale 1ns/1ps

module pulse_chain #(
    parameter integer N = 5
) (
    input  wire clk,
    input  wire rst,
    input  wire inject,
    output wire pulse_out
);
    wire [N:0] tap;

    assign tap[0] = inject;

    generate
        for (genvar i = 0; i < N; i = i + 1) begin : g_stage
`ifdef MUTATE_OFF_BY_ONE
            // Fault: every stage after the first reads the preceding-previous tap.
            localparam integer SRC = (i == 0) ? 0 : i - 1;
`else
            localparam integer SRC = i;
`endif
            delay1 u_delay (
                .clk  (clk),
                .rst  (rst),
                .din  (tap[SRC]),
                .q    (tap[i + 1])
            );
        end
    endgenerate

    assign pulse_out = tap[N];
endmodule
