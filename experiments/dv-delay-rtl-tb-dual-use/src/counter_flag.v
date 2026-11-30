`timescale 1ns/1ps

module counter_flag (
    input  wire clk,
    input  wire start,
    output reg  flag
);
    reg [1:0] count;

    initial begin
        flag  = 1'b0;
        count = 2'd0;
    end

    always @(posedge clk) begin
        if (start) begin
            flag  <= 1'b1;
            count <= 2'd2;
        end else if (count != 2'd0) begin
`ifdef MUTATE_COUNTER
            if (count == 2'd2) begin
                flag  <= 1'b0;
                count <= count - 1'b1;
            end else
`endif
            if (count == 2'd1) begin
                flag  <= 1'b0;
                count <= 2'd0;
            end else begin
                count <= count - 1'b1;
            end
        end
    end
endmodule
