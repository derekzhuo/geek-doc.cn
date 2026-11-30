`timescale 1ns/1ps

module tb_output_contract;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg req = 1'b0;
    reg done = 1'b0;
    reg inhibit = 1'b0;
    wire comb_grant;
    wire registered_grant;
    integer event_fd;
    integer monitor_enable = 0;
    reg [8*256-1:0] event_path;

    fsm_output_contract #(.REGISTER_OUTPUT(0)) u_comb (
        .clk(clk), .rst_n(rst_n), .req(req), .done(done), .inhibit(inhibit), .grant(comb_grant)
    );

    fsm_output_contract #(.REGISTER_OUTPUT(1)) u_registered (
        .clk(clk), .rst_n(rst_n), .req(req), .done(done), .inhibit(inhibit), .grant(registered_grant)
    );

    always #5 clk = ~clk;

    task record_event;
        input [8*16-1:0] implementation;
        input value;
        integer off_edge;
        begin
            off_edge = ((($time - 5) % 10) != 0);
            $fdisplay(event_fd, "%0s,%0d,%0d,%0d",
                      implementation, $time, value, off_edge);
        end
    endtask

    always @(comb_grant) begin
        if (monitor_enable)
            record_event("comb", comb_grant);
    end

    always @(registered_grant) begin
        if (monitor_enable)
            record_event("registered", registered_grant);
    end

    initial begin
        if (!$value$plusargs("EVENTS=%s", event_path)) begin
            $display("TB_FAIL missing +EVENTS=<csv-path>");
            $finish_and_return(2);
        end
        event_fd = $fopen(event_path, "w");
        if (event_fd == 0) begin
            $display("TB_FAIL cannot open event log");
            $finish_and_return(2);
        end

        #12 rst_n = 1'b1;
        monitor_enable = 1;

        // First request is accepted at 25 ns.
        #4  req = 1'b1;
        #10 req = 1'b0;
        // An inhibit pulse wholly between active edges disturbs only comb grant.
        #4  inhibit = 1'b1;
        #2  inhibit = 1'b0;
        // This done pulse crosses the 35 ns active edge.
        #2  done = 1'b1;
        #2  done = 1'b0;

        // Second request: accepted at 45 ns, completed at 55 ns.
        #2  req = 1'b1;
        #8  req = 1'b0;
        #4  done = 1'b1;
        #6  done = 1'b0;

        // Third request: accepted at 65 ns, completed at 85 ns.
        #2  req = 1'b1;
        #8  req = 1'b0;
        #4  inhibit = 1'b1;
        #2  inhibit = 1'b0;
        #8  done = 1'b1;
        #6  done = 1'b0;

        #24;
        $fclose(event_fd);
        $display("TB_COMPLETE time_ns=%0d", $time);
        $finish;
    end

endmodule
