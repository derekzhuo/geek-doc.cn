// 穷举自校验 testbench：8 位有符号/无符号比较 65536 组 + 优先级/平衡 mux 树全选码
`timescale 1ns/1ps
module tb_comparator_mux_tree;
    localparam WIDTH = 8;
    reg  [WIDTH-1:0] a, b;
    wire             ult, ugt, slt, sgt;
    reg  [3:0]       req;
    reg  [1:0]       sel;
    reg  [WIDTH-1:0] d0, d1, d2, d3;
    wire [WIDTH-1:0] grant_pri, data_bal;

    integer ia, ib, r, s, p;
    integer cmp_err, pri_err, bal_err, total = 0;
    integer signed_a, signed_b;
    reg [WIDTH-1:0] exp_pri, exp_bal;
    reg [WIDTH-1:0] pat[0:3];

    comparator_mux_tree #(.WIDTH(WIDTH)) dut (
        .a(a), .b(b), .ult(ult), .ugt(ugt), .slt(slt), .sgt(sgt),
        .req(req), .sel(sel), .d0(d0), .d1(d1), .d2(d2), .d3(d3),
        .grant_pri(grant_pri), .data_bal(data_bal)
    );

    initial begin
        cmp_err = 0; pri_err = 0; bal_err = 0;
        d0 = 8'h11; d1 = 8'h22; d2 = 8'h33; d3 = 8'h44;
        pat[0] = d0; pat[1] = d1; pat[2] = d2; pat[3] = d3;

        // 1) 穷举 8 位输入对：同时核对无符号与补码有符号比较
        for (ia = 0; ia < 256; ia = ia + 1) begin
            for (ib = 0; ib < 256; ib = ib + 1) begin
                a = ia[WIDTH-1:0]; b = ib[WIDTH-1:0];
                #1;  // 等连续赋值稳定，否则零延时循环里读到的是上一组输出
                signed_a = (ia >= 128) ? (ia - 256) : ia;
                signed_b = (ib >= 128) ? (ib - 256) : ib;
                if (ult !== (ia < ib))  cmp_err = cmp_err + 1;
                if (ugt !== (ia > ib))  cmp_err = cmp_err + 1;
                if (slt !== (signed_a < signed_b)) cmp_err = cmp_err + 1;
                if (sgt !== (signed_a > signed_b)) cmp_err = cmp_err + 1;
                total = total + 1;
            end
        end

        // 2) 穷举独热请求（含无请求与多热）：固定优先级 0 > 1 > 2 > 3
        for (r = 0; r < 16; r = r + 1) begin
            req = r[3:0];
            #1;
            if (req[0])      exp_pri = d0;
            else if (req[1]) exp_pri = d1;
            else if (req[2]) exp_pri = d2;
            else if (req[3]) exp_pri = d3;
            else             exp_pri = 8'h00;
            if (grant_pri !== exp_pri) pri_err = pri_err + 1;
        end

        // 3) 穷举 2 位选择下标：平衡 mux 树与参考数组一致
        for (s = 0; s < 4; s = s + 1) begin
            sel = s[1:0];
            #1;
            exp_bal = pat[s];
            if (data_bal !== exp_bal) bal_err = bal_err + 1;
        end

        $display("comparator_pairs=%0d cmp_err=%0d pri_cases=16 pri_err=%0d bal_cases=4 bal_err=%0d",
                 total, cmp_err, pri_err, bal_err);
        if (cmp_err == 0 && pri_err == 0 && bal_err == 0)
            $display("RESULT=PASS");
        else
            $display("RESULT=FAIL");
        $finish;
    end
endmodule
