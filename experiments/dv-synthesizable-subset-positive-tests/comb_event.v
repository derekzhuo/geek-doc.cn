`timescale 1ns/1ps
module comb_event (
    input  wire [3:0] req,
    output reg        valid,
    output reg  [1:0] grant
);
    always @* begin
        valid = |req;
        @(req);
        casez (req)
            4'b1???: grant = 2'd3;
            4'b01??: grant = 2'd2;
            4'b001?: grant = 2'd1;
            default: grant = 2'd0;
        endcase
    end
endmodule
