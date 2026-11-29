`timescale 1ns/1ps

module tb_vending_machine;
    logic       clk = 1'b0;
    logic       rst_n = 1'b0;
    logic       coin_valid = 1'b0;
    logic [3:0] coin_value = 4'd0;
    logic [5:0] balance;
    logic       vend;
    logic       change_valid;
    logic [5:0] change_value;

    integer checks = 0;
    integer errors = 0;
    integer cycle = 0;
    integer vend_count = 0;
    integer change_count = 0;
    integer change_sum = 0;

    vending_machine dut (.*);
    always #5 clk = ~clk;

    task automatic check_cycle(input string field, input integer actual,
                               input integer expected);
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("CHECK cycle=%0d field=%s actual=%0d expected=%0d",
                         cycle, field, actual, expected);
            end
        end
    endtask

    task automatic check_total(input string field, input integer actual,
                               input integer expected);
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("CHECK name=%s actual=%0d expected=%0d",
                         field, actual, expected);
            end
        end
    endtask

    task automatic step(
        input logic       drive_rst_n,
        input logic       drive_coin_valid,
        input logic [3:0] drive_coin_value,
        input integer     expected_balance,
        input integer     expected_vend,
        input integer     expected_change_valid,
        input integer     expected_change_value
    );
        begin
            @(negedge clk);
            cycle      = cycle + 1;
            rst_n      = drive_rst_n;
            coin_valid = drive_coin_valid;
            coin_value = drive_coin_value;
            @(posedge clk);
            #1;
            $display("CYCLE n=%0d rst_n=%0d coin_valid=%0d coin_value=%0d balance=%0d vend=%0d change_valid=%0d change_value=%0d",
                     cycle, rst_n, coin_valid, coin_value, balance, vend,
                     change_valid, change_value);
            check_cycle("balance", balance, expected_balance);
            check_cycle("vend", vend, expected_vend);
            check_cycle("change_valid", change_valid, expected_change_valid);
            check_cycle("change_value", change_value, expected_change_value);
            if (vend === 1'b1)
                vend_count = vend_count + 1;
            if (change_valid === 1'b1) begin
                change_count = change_count + 1;
                change_sum = change_sum + change_value;
            end
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        #1;
        check_cycle("reset_balance", balance, 0);
        check_cycle("reset_vend", vend, 0);
        check_cycle("reset_change_valid", change_valid, 0);
        check_cycle("reset_change_value", change_value, 0);

        // 连投币：5+1+1=7，随后10元应找3元。
        step(1, 1, 5,  5, 0, 0, 0);
        step(1, 1, 1,  6, 0, 0, 0);
        step(1, 1, 1,  0, 1, 1, 0);
        step(1, 0, 0,  0, 0, 0, 0);
        step(1, 1, 10, 0, 1, 1, 3);
        step(1, 0, 0,  0, 0, 0, 0);

        // 提交周期再投5元：该币被忽略，不得形成第二笔交易。
        step(1, 1, 10, 0, 1, 1, 3);
        step(1, 1, 5,  0, 0, 0, 0);
        step(1, 0, 0,  0, 0, 0, 0);

        // 6元尚未达到售价，复位取消事务；释放后重新投币。
        step(1, 1, 5,  5, 0, 0, 0);
        step(1, 1, 1,  6, 0, 0, 0);
        step(0, 0, 0,  0, 0, 0, 0);
        step(1, 0, 0,  0, 0, 0, 0);
        step(1, 1, 1,  1, 0, 0, 0);
        step(1, 1, 5,  6, 0, 0, 0);
        step(1, 1, 1,  0, 1, 1, 0);
        step(1, 0, 0,  0, 0, 0, 0);
        step(1, 0, 0,  0, 0, 0, 0);

        check_total("vend_count", vend_count, 4);
        check_total("change_count", change_count, 4);
        check_total("change_sum", change_sum, 6);

        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=%0d vend=%0d change=%0d change_sum=%0d",
                     checks, errors, vend_count, change_count, change_sum);
            $finish;
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d vend=%0d change=%0d change_sum=%0d",
                     checks, errors, vend_count, change_count, change_sum);
            $fatal(1, "directed transaction contract failed");
        end
    end
endmodule
