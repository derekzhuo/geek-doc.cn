`timescale 1ns/1ps
module tb_comb_variants;
    logic a = 1'b0;
    logic b = 1'b0;
    logic bias = 1'bx;
    wire explicit_y;
    wire wildcard_y;
    wire always_y;
    integer checks = 0;
    integer errors = 0;

    comb_explicit u_explicit (
        .a(a), .b(b), .bias(bias), .y(explicit_y)
    );
    comb_wildcard u_wildcard (
        .a(a), .b(b), .bias(bias), .y(wildcard_y)
    );
    comb_always u_always (
        .a(a), .b(b), .bias(bias), .y(always_y)
    );

    task trace(input integer step);
        $strobe("TRACE time=%0t step=%0d a=%b b=%b bias=%b explicit=%b wildcard=%b always_comb=%b",
                $time, step, a, b, bias, explicit_y, wildcard_y, always_y);
    endtask

    task automatic check_bit(
        input string name,
        input logic actual,
        input logic expected
    );
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL check=%s time=%0t actual=%b expected=%b",
                         name, $time, actual, expected);
            end else begin
                $display("PASS check=%s time=%0t value=%b", name, $time, actual);
            end
        end
    endtask

    task automatic check_step(
        input integer step,
        input logic expected
    );
        begin
            #1ps;
            check_bit($sformatf("step%0d_explicit", step), explicit_y, expected);
            check_bit($sformatf("step%0d_wildcard", step), wildcard_y, expected);
            check_bit($sformatf("step%0d_always_comb", step), always_y, expected);
        end
    endtask

    initial begin
        // 声明初始化先于过程启动；time 0 不再制造 a、b、bias 变化事件。
        trace(0);
        check_step(0, 1'bx);

        #1ns bias = 1'b0;
        trace(1);
        check_step(1, 1'b0);

        // 只改变函数体暗读的 bias，形参 a、b 保持不变。
        #1ns bias = 1'b1;
        trace(2);
        check_step(2, 1'b1);

        // 后续激励分别命中显式形参，验证陈旧值能在下一事件恢复。
        #1ns a = 1'b1;
        trace(3);
        check_step(3, 1'b0);

        #1ns b = 1'b1;
        trace(4);
        check_step(4, 1'b1);

        #1ns;
        $display("TEST_SUMMARY checks=%0d errors=%0d explicit_y=%b wildcard_y=%b always_y=%b",
                 checks, errors, explicit_y, wildcard_y, always_y);
        if (errors != 0)
            $fatal(1, "sensitivity self-check failed errors=%0d", errors);
        $display("TEST_PASS checks=%0d errors=0", checks);
        $finish;
    end
endmodule
