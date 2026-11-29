`timescale 1ns/1ps

module tb_storage_variants;
    reg d;
    reg en;
    reg clk;
    wire q_comb;
    wire q_latch;
    wire q_ff;
    integer checks;
    integer errors;

    comb_complete u_comb (.d(d), .en(en), .q(q_comb));
`ifdef FAULT_LATCH_SENS
    latch_bad_posedge u_latch (.d(d), .en(en), .q(q_latch));
`else
    latch_level u_latch (.d(d), .en(en), .q(q_latch));
`endif
    ff_posedge u_ff (.d(d), .clk(clk), .q(q_ff));

    task check_all;
        input expected_comb;
        input expected_latch;
        input expected_ff;
        input [8*24-1:0] name;
        begin
            #1;
            checks = checks + 1;
            if ((q_comb !== expected_comb) ||
                (q_latch !== expected_latch) ||
                (q_ff !== expected_ff)) begin
                errors = errors + 1;
                $display("CHECK id=%0d name=%0s time=%0t comb=%b/%b latch=%b/%b ff=%b/%b verdict=FAIL",
                         checks, name, $time, q_comb, expected_comb,
                         q_latch, expected_latch, q_ff, expected_ff);
            end else begin
                $display("CHECK id=%0d name=%0s time=%0t comb=%b latch=%b ff=%b verdict=PASS",
                         checks, name, $time, q_comb, q_latch, q_ff);
            end
        end
    endtask

    task check_comb_latch;
        input expected_comb;
        input expected_latch;
        input [8*24-1:0] name;
        begin
            #1;
            checks = checks + 1;
            if ((q_comb !== expected_comb) ||
                (q_latch !== expected_latch)) begin
                errors = errors + 1;
                $display("CHECK id=%0d name=%0s time=%0t comb=%b/%b latch=%b/%b ff=not_checked verdict=FAIL",
                         checks, name, $time, q_comb, expected_comb,
                         q_latch, expected_latch);
            end else begin
                $display("CHECK id=%0d name=%0s time=%0t comb=%b latch=%b ff=not_checked verdict=PASS",
                         checks, name, $time, q_comb, q_latch);
            end
        end
    endtask

    initial begin
        checks = 0;
        errors = 0;
        d = 0;
        en = 0;
        clk = 0;

        #1 en = 1;
        check_comb_latch(0, 0, "open_capture");

        #1 clk = 1;
        check_all(0, 0, 0, "clock_sample_zero");

        #1 clk = 0; d = 1;
        check_all(1, 1, 0, "transparent_change");

        #1 en = 0; d = 0;
        check_all(1, 1, 0, "closed_hold_zero");

        #1 d = 1;
        check_all(0, 1, 0, "closed_hold_one");

        #1 en = 1; d = 0;
        check_all(0, 0, 0, "reopen_capture");

        #1 d = 1; clk = 1;
        check_all(1, 1, 1, "clock_sample_one");

        #1 clk = 0; en = 0; d = 0;
        check_all(1, 1, 1, "final_hold");

        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=%0d", checks, errors);
            $finish;
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d", checks, errors);
            $fatal(1, "storage behavior mismatch");
        end
    end
endmodule
