`timescale 1ns/1ps

module tb_uninitialized;
    reg         sel;
    wire [3:0]  exact_selector;
    wire [3:0]  casez_selector;
    wire [3:0]  casex_selector;
    wire [3:0]  casez_item;
    wire [3:0]  casex_item;

    case_selectors dut (
        .sel(sel),
        .exact_selector(exact_selector),
        .casez_selector(casez_selector),
        .casex_selector(casex_selector),
        .casez_item(casez_item),
        .casex_item(casex_item)
    );

    initial begin
`ifndef INJECT_UNINITIALIZED
        sel = 1'b0;
`endif
        #1;
        $display("UNINITIALIZED_TEST selector=%b casex_branch=%0d", sel, casex_selector);

        // 输出落入合法分支不等于输入有效；先检查选择信号本身。
        if ($isunknown(sel)) begin
            $display("FAIL: selector contains X/Z; a valid casex branch is not validity evidence");
            $fatal(1, "uninitialized selector reached casex");
        end
        if (casex_selector !== 4'd0) begin
            $fatal(1, "initialized selector selected branch %0d instead of 0", casex_selector);
        end
        $display("PASS: initialized selector=0 selected expected branch 0");
        $finish;
    end
endmodule
