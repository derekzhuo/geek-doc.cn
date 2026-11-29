`timescale 1ns/1ps

module tb_filter_bypass_fault;
    reg d;
    reg en;
    reg rst_n;
    wire q_filtered;
    wire en_internal;

    // Fault injection: the supposedly filtered path is connected directly to en.
    latch_filtered_enable #(.FILTER_DELAY(4), .BYPASS_FILTER(1)) u_fault (
        .d(d), .en(en), .rst_n(rst_n), .q(q_filtered), .en_internal(en_internal)
    );

    initial begin
        d = 1'b0;
        en = 1'b0;
        rst_n = 1'b0;
        #2;
        rst_n = 1'b1;
        #2;
        d = 1'b1;
        #2;
        $display("FAULT_INJECTION bypass_filter=1 width=2ns expected_q=0");
        en = 1'b1;
        #2;
        en = 1'b0;
        #10;
        $display("OBSERVED q_filtered=%b en_internal=%b", q_filtered, en_internal);
        if (q_filtered !== 1'b0)
            $fatal(1, "narrow pulse leaked through bypassed filter");
        $display("UNEXPECTED PASS: checker failed to detect bypass");
        $finish;
    end
endmodule
