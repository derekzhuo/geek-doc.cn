`timescale 1ns/1ps

module pipe_alu (
    input  logic        clk,
    input  logic        rst,
    input  logic        in_valid,
    input  logic [1:0]  op,
    input  logic [7:0]  a,
    input  logic [7:0]  b,
    output logic        out_valid,
    output logic [15:0] out_data
);
    logic        valid_1, valid_2;
    logic [15:0] data_1, data_2;
    logic [15:0] result;

    always_comb begin
        case (op)
            2'd0: result = {8'd0, a} + {8'd0, b};
            2'd1: result = {8'd0, a} - {8'd0, b};
            2'd2: result = {8'd0, a ^ b};
            default: result = a * b;
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            valid_1   <= 1'b0;
            data_1    <= 16'd0;
            valid_2   <= 1'b0;
            data_2    <= 16'd0;
            out_valid <= 1'b0;
            out_data  <= 16'd0;
        end else begin
            valid_1   <= in_valid;
            data_1    <= result;
            valid_2   <= valid_1;
            data_2    <= data_1;
            out_valid <= valid_2;
            out_data  <= data_2;
        end
    end
endmodule
