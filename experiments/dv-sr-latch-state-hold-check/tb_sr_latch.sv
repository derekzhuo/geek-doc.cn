`timescale 1ns/1ps

module tb_sr_latch;
    logic s;
    logic r;
    wire q;
    wire qn;

    logic ref_q;
    integer checks;
    integer errors;
    string vcd_path;

    sr_latch dut (
        .s  (s),
        .r  (r),
        .q  (q),
        .qn (qn)
    );

    task automatic apply_and_check(
        input string name,
        input logic next_s,
        input logic next_r
    );
        logic expected_qn;
        logic step_failed;
        begin
            s = next_s;
            r = next_r;

            // 独立规格模型：只使用输入定义次态，不读取 DUT 内部节点。
            case ({next_s, next_r})
                2'b10: ref_q = 1'b1;
                2'b01: ref_q = 1'b0;
                2'b00: ref_q = ref_q;
                default: $fatal(2, "Illegal directed stimulus S=R=1");
            endcase
            expected_qn = ~ref_q;

            // 两级门各 1 ns；4 ns 后检查稳定状态。
            #4;
            checks = checks + 1;
            step_failed = 1'b0;

            if (q !== ref_q) begin
                errors = errors + 1;
                step_failed = 1'b1;
                $display("ERROR check=%0d field=Q expected=%b actual=%b", checks, ref_q, q);
            end
            if (qn !== expected_qn) begin
                errors = errors + 1;
                step_failed = 1'b1;
                $display("ERROR check=%0d field=QN expected=%b actual=%b", checks, expected_qn, qn);
            end
            if ({q, qn} === 2'bxx || {q, qn} === 2'bzz) begin
                errors = errors + 1;
                step_failed = 1'b1;
                $display("ERROR check=%0d field=KNOWN actual_Q=%b actual_QN=%b", checks, q, qn);
            end
            if (qn !== ~q) begin
                errors = errors + 1;
                step_failed = 1'b1;
                $display("ERROR check=%0d field=COMPLEMENT Q=%b QN=%b", checks, q, qn);
            end

            $display("CHECK id=%0d name=%s S=%b R=%b Q=%b QN=%b expected_Q=%b expected_QN=%b verdict=%s",
                     checks, name, s, r, q, qn, ref_q, expected_qn,
                     step_failed ? "FAIL" : "PASS");
        end
    endtask

    initial begin
        if (!$value$plusargs("vcd=%s", vcd_path))
            vcd_path = "results/sr_latch.vcd";
        $dumpfile(vcd_path);
        $dumpvars(0, tb_sr_latch);

        s = 1'b0;
        r = 1'b0;
        ref_q = 1'b0;
        checks = 0;
        errors = 0;

        apply_and_check("RESET_ENTER",        1'b0, 1'b1);
        apply_and_check("RESET_HOLD",         1'b0, 1'b0);
        apply_and_check("SET_ENTER",          1'b1, 1'b0);
        apply_and_check("SET_HOLD_A",         1'b0, 1'b0);
        apply_and_check("SET_HOLD_B",         1'b0, 1'b0);
        apply_and_check("RESET_AGAIN",        1'b0, 1'b1);
        apply_and_check("RESET_HOLD_AGAIN",   1'b0, 1'b0);
        apply_and_check("SET_AGAIN",          1'b1, 1'b0);
        apply_and_check("SET_HOLD_AFTER_RETURN", 1'b0, 1'b0);
        apply_and_check("RESET_FINAL",        1'b0, 1'b1);

        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=%0d", checks, errors);
            $finish;
        end else begin
            $fatal(1, "TEST_FAIL checks=%0d errors=%0d", checks, errors);
        end
    end
endmodule
