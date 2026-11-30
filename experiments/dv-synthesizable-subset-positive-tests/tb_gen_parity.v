`timescale 1ns/1ps
module tb_gen_parity;
    reg  [3:0] data;
    wire       parity;
    integer i;
    integer errors;

    gen_parity dut (.data(data), .parity(parity));

    function expected;
        input [3:0] value;
        begin
            case (value)
                4'h0, 4'h3, 4'h5, 4'h6, 4'h9, 4'ha, 4'hc, 4'hf: expected = 1'b0;
                default: expected = 1'b1;
            endcase
        end
    endfunction

    initial begin
        errors = 0;
        for (i = 0; i < 16; i = i + 1) begin
            data = i[3:0];
            #1;
            if (parity !== expected(i[3:0])) begin
                $display("FAIL data=%h got=%b expected=%b", i[3:0], parity, expected(i[3:0]));
                errors = errors + 1;
            end
        end
        if (errors != 0) $fatal(1, "gen_parity errors=%0d", errors);
        $display("PASS gen_parity 16/16 independent table");
        $finish;
    end
endmodule
