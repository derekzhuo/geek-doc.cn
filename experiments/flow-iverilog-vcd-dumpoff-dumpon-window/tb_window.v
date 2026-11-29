`timescale 1ns/1ps

module tb;
    reg clk = 1'b0;
    reg rst = 1'b1;
    reg valid = 1'b0;
    reg ready = 1'b0;
    wire [7:0] count;

    handshake_counter dut (
        .clk(clk), .rst(rst), .valid(valid), .ready(ready), .count(count)
    );

    always #5 clk = ~clk;

    // Sample after the nonblocking assignment at each active clock edge.
    always @(posedge clk) begin
        #0.001;
        $display("REF t=%0t count=%0d valid=%b ready=%b rst=%b",
                 $time, count, valid, ready, rst);
    end

    initial begin
        $dumpfile("build/window.vcd");
        $dumpvars(0, tb);

        repeat (2) @(negedge clk);
        #1 rst = 1'b0;                    // 21ns: release reset

        @(negedge clk); #1;
        valid = 1'b1; ready = 1'b1;      // 31ns: first visible transfer

        @(negedge clk); #1;              // 41ns: before the next transfer
        $dumpoff;
        $display("MARK OFF id=1 t=%0t count=%0d valid=%b ready=%b rst=%b",
                 $time, count, valid, ready, rst);

        @(negedge clk); #1;              // 51ns: hidden transfer occurred at 45ns
        $dumpon;
        $display("MARK ON id=1 t=%0t count=%0d valid=%b ready=%b rst=%b",
                 $time, count, valid, ready, rst);
        valid = 1'b0; ready = 1'b0;

        @(negedge clk); #1;              // 61ns: valid without ready
        valid = 1'b1; ready = 1'b0;

        @(negedge clk); #1;              // 71ns: pause in a pending transaction
        $dumpoff;
        $display("MARK OFF id=2 t=%0t count=%0d valid=%b ready=%b rst=%b",
                 $time, count, valid, ready, rst);

        @(negedge clk); #1;              // 81ns: ready changes while recording is off
        ready = 1'b1;

        @(negedge clk); #1;              // 91ns: hidden transfer occurred at 85ns
        $dumpon;
        $display("MARK ON id=2 t=%0t count=%0d valid=%b ready=%b rst=%b",
                 $time, count, valid, ready, rst);
        valid = 1'b0; ready = 1'b0;

        @(negedge clk); #1;              // 101ns: one more visible transfer
        valid = 1'b1; ready = 1'b1;

        @(negedge clk); #1;              // 111ns: pause, then apply reset
        $dumpoff;
        $display("MARK OFF id=3 t=%0t count=%0d valid=%b ready=%b rst=%b",
                 $time, count, valid, ready, rst);
        rst = 1'b1; valid = 1'b0; ready = 1'b0;

        @(negedge clk); #1;              // 121ns: reset was applied at 115ns
        rst = 1'b0;

        @(negedge clk); #1;              // 131ns: reopen after reset release
        $dumpon;
        $display("MARK ON id=3 t=%0t count=%0d valid=%b ready=%b rst=%b",
                 $time, count, valid, ready, rst);

        @(negedge clk); #1;
        $display("SIM_DONE t=%0t count=%0d", $time, count);
        $finish;
    end
endmodule
