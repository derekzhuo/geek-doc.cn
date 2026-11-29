`timescale 1ns/1ps

module tb_style_equivalence;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg req = 1'b0;
    reg ack = 1'b0;

    wire [1:0] one_state;
    wire [1:0] two_state;
    wire [1:0] three_state;
    wire one_busy, two_busy, three_busy;
    wire one_done, two_done, three_done;

    integer cycles = 0;
    integer checks = 0;
    integer mismatches = 0;
    reg diagnostic_printed = 1'b0;

    fsm_one u_one (
        .clk(clk), .rst_n(rst_n), .req(req), .ack(ack),
        .state(one_state), .busy(one_busy), .done(one_done)
    );
    fsm_two u_two (
        .clk(clk), .rst_n(rst_n), .req(req), .ack(ack),
        .state(two_state), .busy(two_busy), .done(two_done)
    );
`ifdef INJECT_MISSING_DEFAULT
    fsm_three_fault u_three (
`else
    fsm_three u_three (
`endif
        .clk(clk), .rst_n(rst_n), .req(req), .ack(ack),
        .state(three_state), .busy(three_busy), .done(three_done)
    );

    always #5 clk = ~clk;

    task compare_value;
        input [8*24-1:0] label;
        input [1:0] expected;
        input [1:0] observed;
        begin
            checks = checks + 1;
            if (expected !== observed) begin
                mismatches = mismatches + 1;
                $display("MISMATCH cycle=%0d point=%0s expected=%b observed=%b",
                         cycles, label, expected, observed);
`ifdef INJECT_MISSING_DEFAULT
                if (!diagnostic_printed) begin
                    $display("DIAG fault: missing hold default reuses stale DONE next-state value in WAIT");
                    diagnostic_printed = 1'b1;
                end
`endif
            end
        end
    endtask

    task check_cycle;
        begin
            compare_value("one-two-state", one_state, two_state);
            compare_value("one-two-busy", {1'b0, one_busy}, {1'b0, two_busy});
            compare_value("one-two-done", {1'b0, one_done}, {1'b0, two_done});
            compare_value("one-three-state", one_state, three_state);
            compare_value("one-three-busy", {1'b0, one_busy}, {1'b0, three_busy});
            compare_value("one-three-done", {1'b0, one_done}, {1'b0, three_done});
            compare_value("two-three-state", two_state, three_state);
            compare_value("two-three-busy", {1'b0, two_busy}, {1'b0, three_busy});
            compare_value("two-three-done", two_done, three_done);
        end
    endtask

    task step;
        input req_value;
        input ack_value;
        begin
            @(negedge clk);
            req = req_value;
            ack = ack_value;
            @(posedge clk);
            #1;
            cycles = cycles + 1;
            check_cycle;
        end
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        // Same legal stimulus for all implementations: hold, request,
        // delayed acknowledge, DONE return, and irrelevant-input cases.
        step(0, 0); step(0, 0);
        step(1, 0); step(0, 0); step(0, 1); step(0, 0);
        step(1, 1); step(1, 0); step(0, 1); step(1, 1);
        step(0, 0); step(0, 0);
        step(1, 0); step(0, 1); step(0, 0);
        step(1, 0); step(1, 0); step(0, 0); step(0, 1);
        step(0, 0); step(1, 0); step(0, 0); step(0, 1);
        step(0, 0);

`ifdef INJECT_MISSING_DEFAULT
        $display("SUMMARY fault-injection: cycles=%0d checks=%0d mismatches=%0d FAIL",
                 cycles, checks, mismatches);
        if (mismatches != 0)
            $fatal(1, "expected injected fault was detected");
        else
            $fatal(1, "injected fault escaped detection");
`else
        $display("SUMMARY normal: cycles=%0d checks=%0d mismatches=%0d %s",
                 cycles, checks, mismatches, mismatches == 0 ? "PASS" : "FAIL");
        if (mismatches != 0)
            $fatal(1, "normal equivalence regression failed");
        $finish;
`endif
    end
endmodule
