`timescale 1ns/1ps

module d_ff_ref (
    input  logic clk,
    input  logic rst_n,
    input  logic set_n,
    input  logic d,
    output logic q
);
    always @(posedge clk or negedge rst_n or negedge set_n) begin
        if (!rst_n)
            q <= 1'b0;
        else if (!set_n)
            q <= 1'b1;
        else
            q <= d;
    end
endmodule

module jk_ff (
    input  logic clk,
    input  logic rst_n,
    input  logic set_n,
    input  logic j,
    input  logic k,
    output logic q
);
    always @(posedge clk or negedge rst_n or negedge set_n) begin
        if (!rst_n)
            q <= 1'b0;
        else if (!set_n)
            q <= 1'b1;
        else begin
            case ({j, k})
                2'b00: q <= q;
                2'b01: q <= 1'b0;
                2'b10: q <= 1'b1;
                2'b11: q <= ~q;
            endcase
        end
    end
endmodule
