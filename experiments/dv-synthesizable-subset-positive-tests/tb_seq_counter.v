`timescale 1ns/1ps
module tb_seq_counter;
    reg        clk;
    reg        rst;
    reg        en;
    wire [3:0] count;
    integer checks;

    seq_counter dut (.clk(clk), .rst(rst), .en(en), .count(count));

    task tick_expect;
        input [3:0] value;
        begin
            #5 clk = 1'b1;
            #1;
            checks = checks + 1;
            if (count !== value) begin
                $display("FAIL tick=%0d got=%h expected=%h", checks, count, value);
                $fatal(1, "seq_counter mismatch");
            end
            #4 clk = 1'b0;
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        en = 0;
        checks = 0;
        tick_expect(4'd0);
        rst = 0;
        tick_expect(4'd0);
        en = 1;
        tick_expect(4'd1);
        tick_expect(4'd2);
        tick_expect(4'd3);
        rst = 1;
        tick_expect(4'd0);
        rst = 0;
        tick_expect(4'd1);
        en = 0;
        tick_expect(4'd1);
        en = 1;
        tick_expect(4'd2);
        if (checks != 9) $fatal(1, "seq_counter checks=%0d", checks);
        $display("PASS seq_counter 9/9 directed edges");
        $finish;
    end
endmodule
