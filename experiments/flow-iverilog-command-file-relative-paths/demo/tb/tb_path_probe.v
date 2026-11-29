`timescale 1ns/1ps

module tb_path_probe;
    reg  [7:0] din;
    wire [7:0] dout;

    path_probe dut (
        .din  (din),
        .dout (dout)
    );

    initial begin
        din = 8'h00;
        #1;
        if (dout !== 8'h5a) begin
            $display("TEST FAIL din=00 dout=%h expected=5a", dout);
            $fatal(1);
        end

        din = 8'hff;
        #1;
        if (dout !== 8'ha5) begin
            $display("TEST FAIL din=ff dout=%h expected=a5", dout);
            $fatal(1);
        end

        $display("TEST PASS path_probe dout=%h", dout);
        $finish;
    end
endmodule
