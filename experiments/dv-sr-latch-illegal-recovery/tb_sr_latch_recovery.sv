`timescale 1ns/1ps

module tb_sr_latch_recovery;
    reg s;
    reg r;
    reg enable;
    wire b_q;
    wire b_qn;
    wire g_q;
    wire g_qn;
    wire gr_q;
    wire gr_qn;
    wire accept;
    integer errors;

    sr_latch_behavioral u_behavioral (
        .s(s), .r(r), .q(b_q), .qn(b_qn)
    );

    sr_latch_gate u_gate (
        .s(s), .r(r), .q(g_q), .qn(g_qn)
    );

    sr_latch_gate #(.Q_DELAY(1), .QN_DELAY(2)) u_gate_reversed (
        .s(s), .r(r), .q(gr_q), .qn(gr_qn)
    );

    assign accept = enable & b_q;

    task enter_illegal;
        begin
            s = 1'b1;
            r = 1'b1;
            #5;
            $display("ILLEGAL t=%0t sr=%b%b behavior=%b%b gate=%b%b gate_rev=%b%b",
                     $time, s, r, b_q, b_qn, g_q, g_qn, gr_q, gr_qn);
            if ({b_q, b_qn} !== 2'b00) begin
                $display("ERROR behavioral illegal state must be 00");
                errors = errors + 1;
            end
            if ({g_q, g_qn} !== 2'b00) begin
                $display("ERROR gate illegal state must be 00");
                errors = errors + 1;
            end
        end
    endtask

    task report_case;
        input [8*20-1:0] name;
        begin
            #6;
            $display("CASE %0s t=%0t sr=%b%b behavior=%b%b gate=%b%b gate_rev=%b%b accept=%b",
                     name, $time, s, r, b_q, b_qn, g_q, g_qn, gr_q, gr_qn, accept);
        end
    endtask

    task expect_pair;
        input [1:0] actual;
        input [1:0] expected;
        input [8*20-1:0] name;
        begin
            if (actual !== expected) begin
                $display("ERROR %0s expected=%b actual=%b", name, expected, actual);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("results/sr_latch_recovery.vcd");
        $dumpvars(0, tb_sr_latch_recovery);

        errors = 0;
        enable = 1'b1;
        s = 1'b0;
        r = 1'b0;

        enter_illegal();
        $display("ACTION simultaneous_release");
        s = 1'b0;
        r = 1'b0;
        report_case("simultaneous");
        expect_pair({b_q, b_qn}, 2'bxx, "behavior_simultaneous");
        expect_pair({g_q, g_qn}, 2'b01, "gate_simultaneous_model");
        expect_pair({gr_q, gr_qn}, 2'b10, "gate_reversed_model");
        if (accept !== 1'bx) begin
            $display("ERROR simultaneous release must taint accept");
            errors = errors + 1;
        end

        enter_illegal();
        $display("ACTION release_r_first");
        r = 1'b0;
        #3;
        s = 1'b0;
        report_case("r_first");
        expect_pair({b_q, b_qn}, 2'b01, "behavior_r_first");
        expect_pair({g_q, g_qn}, 2'b01, "gate_r_first");
        expect_pair({gr_q, gr_qn}, 2'b01, "gate_reversed_r_first");
        if (accept !== 1'b0) begin
            $display("ERROR r-first recovery should reset behavioral q");
            errors = errors + 1;
        end

        enter_illegal();
        $display("ACTION release_s_first");
        s = 1'b0;
        #3;
        r = 1'b0;
        report_case("s_first");
        expect_pair({b_q, b_qn}, 2'b10, "behavior_s_first");
        expect_pair({g_q, g_qn}, 2'b10, "gate_s_first");
        expect_pair({gr_q, gr_qn}, 2'b10, "gate_reversed_s_first");
        if (accept !== 1'b1) begin
            $display("ERROR s-first recovery should set behavioral q");
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("RESULT PASS cases=3 behavior_sim=xx gate_sim=01 gate_rev_sim=10");
        end else begin
            $display("RESULT FAIL errors=%0d", errors);
            $fatal(1, "recovery matrix failed");
        end
        $finish;
    end
endmodule
