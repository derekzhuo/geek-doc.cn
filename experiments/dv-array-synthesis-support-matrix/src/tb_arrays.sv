`timescale 1ns/1ps
module tb_arrays;
    logic       clk;
    logic       we;
    logic [1:0] addr;
    logic [7:0] wdata;
    logic [7:0] rdata;
    integer errors;
    integer passed;
    logic [7:0] expected;

    `DUT_MODULE dut (
        .clk(clk), .we(we), .addr(addr), .wdata(wdata), .rdata(rdata)
    );

    function automatic logic [7:0] pattern(input integer index);
        case (index)
            0: pattern = 8'ha5;
            1: pattern = 8'h99;
            2: pattern = 8'hdd;
            default: pattern = 8'h11;
        endcase
    endfunction

    initial begin
        clk = 1'b0;
        we = 1'b0;
        addr = 2'b00;
        wdata = 8'h00;
        errors = 0;
        passed = 0;
        #1;

        for (int i = 0; i < 4; i++) begin
            addr = i[1:0];
            wdata = pattern(i);
            we = 1'b1;
            #4 clk = 1'b1;
            #1 clk = 1'b0;
            #1;
        end
        we = 1'b0;

        for (int i = 0; i < 4; i++) begin
            addr = i[1:0];
            expected = pattern(i);
            #1;
            if (rdata !== expected) begin
                errors++;
                $display("CHECK array=%s step=%0d expected=%02x actual=%02x FAIL", `ARRAY_NAME, i, expected, rdata);
            end else begin
                passed++;
                $display("CHECK array=%s step=%0d expected=%02x actual=%02x PASS", `ARRAY_NAME, i, expected, rdata);
            end
        end

        $display("SUMMARY array=%s checks=4 passed=%0d failed=%0d", `ARRAY_NAME, passed, errors);
`ifdef EXPECT_FAULT
        if (errors > 0)
            $fatal(1, "injected read fault detected");
        else
            $fatal(2, "injected read fault escaped");
`else
        if (errors > 0)
            $fatal(1, "array readback mismatch");
        $display("RESULT array=%s PASS", `ARRAY_NAME);
`endif
        $finish;
    end
endmodule
