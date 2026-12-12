`timescale 1ns/1ps

module delay_probe;
    logic a;
    wire y;

    assign #7 y = a;

    initial begin
        $display("PROBE delay start");
        a = 1'b0;
        #1;
        a = 1'b1;
        #2;
        a = 1'b0;
        #20;
        a = 1'b1;
        #10;
        a = 1'b0;
        #20;
        $display("PROBE delay end");
        $finish;
    end

    always @(y) begin
        $display("DELAY_EVENT t=%0t a=%b y=%b", $time, a, y);
    end
endmodule
