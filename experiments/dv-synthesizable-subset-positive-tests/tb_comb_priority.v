`timescale 1ns/1ps
module tb_comb_priority;
    reg  [3:0] req;
    wire       valid;
    wire [1:0] grant;
    integer i;
    integer errors;

    comb_priority dut (.req(req), .valid(valid), .grant(grant));

    function [2:0] expected;
        input [3:0] value;
        begin
            case (value)
                4'h0: expected = 3'b000;
                4'h1: expected = 3'b100;
                4'h2: expected = 3'b101;
                4'h3: expected = 3'b101;
                4'h4: expected = 3'b110;
                4'h5: expected = 3'b110;
                4'h6: expected = 3'b110;
                4'h7: expected = 3'b110;
                4'h8: expected = 3'b111;
                4'h9: expected = 3'b111;
                4'ha: expected = 3'b111;
                4'hb: expected = 3'b111;
                4'hc: expected = 3'b111;
                4'hd: expected = 3'b111;
                4'he: expected = 3'b111;
                4'hf: expected = 3'b111;
            endcase
        end
    endfunction

    initial begin
        errors = 0;
        for (i = 0; i < 16; i = i + 1) begin
            req = i[3:0];
            #1;
            if ({valid, grant} !== expected(i[3:0])) begin
                $display("FAIL req=%h got=%b%h expected=%b", i[3:0], valid, grant, expected(i[3:0]));
                errors = errors + 1;
            end
        end
        if (errors != 0) $fatal(1, "comb_priority errors=%0d", errors);
        $display("PASS comb_priority 16/16 independent table");
        $finish;
    end
endmodule
