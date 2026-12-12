`timescale 1ns/1ps

module four_state_probe;
    logic [3:0] driven;
    logic output_enable;
    wire [3:0] shared_bus;

    assign shared_bus = output_enable ? driven : 4'bzzzz;

    initial begin
        $display("PROBE four-state start");
        output_enable = 1'b1;
        driven = 4'b0101;
        #10;
        $display("BUS_KNOWN t=%0t q=%b unknown=%b case_known=%b",
                 $time, shared_bus, $isunknown(shared_bus),
                 shared_bus === 4'b0101);

        output_enable = 1'b0;
        #10;
        $display("BUS_HIGHZ t=%0t q=%b unknown=%b",
                 $time, shared_bus, $isunknown(shared_bus));

        output_enable = 1'b1;
        driven = 4'b01x0;
        #10;
        $display("BUS_UNKNOWN t=%0t q=%b unknown=%b case_unknown=%b logical_eq=%b",
                 $time, shared_bus, $isunknown(shared_bus),
                 shared_bus === 4'b01x0,
                 shared_bus == 4'b0100);

        $display("PROBE four-state end");
        $finish;
    end
endmodule
