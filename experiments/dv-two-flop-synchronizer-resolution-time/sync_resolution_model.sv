`timescale 1ns/1ps

// Teaching model only: the delayed assignment is an abstract resolution event,
// not a standard-cell timing model and not synthesizable synchronizer RTL.
module sync_resolution_model (
    input  wire clk,
    input  wire rst_n,
    input  wire d_async,
    input  integer resolution_delay_ns,
    output wire q_one,
    output wire q_two
);
    reg meta;
    reg sync;
    reg sampled_d;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            meta <= 1'b0;
            sync <= 1'b0;
            sampled_d <= 1'b0;
        end else begin
            if (d_async !== sampled_d) begin
                meta <= 1'bx;
                meta <= #(resolution_delay_ns) d_async;
            end
            sampled_d <= d_async;
`ifndef BYPASS_SECOND
            sync <= meta;
`endif
        end
    end

    assign q_one = meta;
`ifdef BYPASS_SECOND
    assign q_two = meta;
`else
    assign q_two = sync;
`endif
endmodule
