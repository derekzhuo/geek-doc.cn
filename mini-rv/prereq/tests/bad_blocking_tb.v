`timescale 1ns/1ps
`default_nettype none

module bad_blocking_tb;
    reg clk = 0;
    reg rst_n = 1;
    reg [7:0] d = 8'h00;
    wire [7:0] q1;
    wire [7:0] q2;
    integer errors = 0;

    bad_blocking dut (
        .clk(clk), .rst_n(rst_n), .d(d), .q1(q1), .q2(q2)
    );

    always #5 clk = ~clk;

    initial begin
        #1 rst_n = 0;
        #1 rst_n = 1;

        @(negedge clk);
        d = 8'haa;
        @(posedge clk);
        #1;
        $display("first edge: q1=%02x q2=%02x (good expects q2=00)", q1, q2);
        if (q2 !== 8'h00) errors = errors + 1;

        @(negedge clk);
        d = 8'h55;
        @(posedge clk);
        #1;
        $display("second edge: q1=%02x q2=%02x (good expects q2=aa)", q1, q2);
        if (q2 !== 8'haa) errors = errors + 1;

        if (errors != 0)
            $fatal(1, "bad blocking behavior detected");
        $finish(0);
    end
endmodule

`default_nettype wire
