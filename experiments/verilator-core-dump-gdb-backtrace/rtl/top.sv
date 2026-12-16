module top;
    import "DPI-C" function void inspect_packet(input int cycle, input int token);

    initial begin
        $display("SV_BEFORE_DPI cycle=7 token=105");
        inspect_packet(7, 105);
        $display("SV_AFTER_DPI");
        $finish;
    end
endmodule
