`timescale 1ns/1ps

module reset_audit (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       in_valid,
    input  wire [7:0] in_data,
    output reg        out_valid,
    output reg  [7:0] out_data
);
    reg stale_pending;

    // Deterministic power-on state for zero-delay simulation; tested resets occur later.
    initial begin
        out_valid = 1'b0;
        out_data = 8'h00;
        stale_pending = 1'b0;
    end

    always @(posedge clk) begin
        if (!rst_n) begin
`ifdef MUTATE_KEEP_VALID
            out_valid <= out_valid;
`else
            out_valid <= 1'b0;
`endif

`ifdef VARIANT_FULL
            out_data <= 8'h00;
`endif

`ifdef MUTATE_STALE_REQUEUE
            stale_pending <= 1'b1;
`else
            stale_pending <= 1'b0;
`endif
        end else begin
`ifdef MUTATE_STALE_REQUEUE
            out_valid <= in_valid | stale_pending;
            stale_pending <= 1'b0;
`else
            out_valid <= in_valid;
`endif
            if (in_valid)
                out_data <= in_data;
        end
    end
endmodule
