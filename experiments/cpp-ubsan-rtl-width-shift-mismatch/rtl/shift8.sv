`timescale 1ns/1ps

module shift8 (
    input  logic [7:0]  din,
    input  logic [5:0]  shamt,
    input  logic [1:0]  op,
    output logic [7:0]  dout
);
    localparam logic [1:0] OP_SHL = 2'd0;
    localparam logic [1:0] OP_LSR = 2'd1;
    localparam logic [1:0] OP_ASR = 2'd2;

    logic signed [7:0] signed_din;
    assign signed_din = din;

    always_comb begin
        case (op)
            OP_SHL: dout = din << shamt;
            OP_LSR: dout = din >> shamt;
            OP_ASR: dout = signed_din >>> shamt;
            default: dout = 8'h00;
        endcase
    end
endmodule
