module activity_dut #(
    parameter bit GATED = 1'b0
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       en,
    input  logic [3:0] d,
    output logic [3:0] q,
    output logic [3:0] inv
);
    logic gclk;

    generate
        if (!GATED) begin : gen_clock_enable
            assign gclk = clk;
            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n)
                    q <= 4'b0000;
                else if (en)
                    q <= d;
            end
        end else begin : gen_gated_clock
`ifdef BUG_GATING_DIRECT_AND
            assign gclk = clk & en;
`else
            logic en_latched;
            always_latch begin
                if (!clk)
                    en_latched <= en;
            end
            assign gclk = clk & en_latched;
`endif
            always_ff @(posedge gclk or negedge rst_n) begin
                if (!rst_n)
                    q <= 4'b0000;
                else
                    q <= d;
            end
        end
    endgenerate

    assign inv = ~q;
endmodule
