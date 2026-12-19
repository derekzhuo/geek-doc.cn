`timescale 1ns/1ps
`default_nettype none

module bad_datapath_tb;
    reg [3:0] a = 4'd15;
    reg [3:0] b = 4'd1;
    reg [11:0] imm = 12'hfff;
    wire [4:0] sum;
    wire [31:0] extended;
    integer errors = 0;

    bad_adder u_adder (.a(a), .b(b), .sum(sum));
    bad_sext u_sext (.imm(imm), .extended(extended));

    initial begin
        #10;
        $display("15+1: expected 16, got %0d", sum);
        if (sum !== 5'd16) errors = errors + 1;

        $display("sign extend fff: expected ffffffff, got %08x", extended);
        if (extended !== 32'hffffffff) errors = errors + 1;

        if (errors != 0)
            $fatal(1, "bad width/sign behavior detected");
        $finish(0);
    end
endmodule

`default_nettype wire
