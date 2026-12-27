`timescale 1ns/1ps
module tb_loadable_counter;
    localparam WIDTH = 8;
    reg clk, rst_n, load, en;
    reg [WIDTH-1:0] din;
    wire [WIDTH-1:0] cnt;
    wire tc;

    loadable_counter #(.WIDTH(WIDTH)) dut (
        .clk(clk), .rst_n(rst_n), .load(load), .en(en), .din(din), .cnt(cnt), .tc(tc)
    );

    always #5 clk = ~clk;

    integer seed;
    integer i, checks;
    reg [WIDTH-1:0] ref;
    reg [31:0] rnd;
    reg fail;

    task automatic step(input r, input l, input e, input [WIDTH-1:0] d);
        begin
            rst_n = r; load = l; en = e; din = d;
            if (!r)      ref = {WIDTH{1'b0}};
            else if (l)  ref = d;
            else if (e)  ref = ref + {{WIDTH-1{1'b0}}, 1'b1};
            #9;
            #1;
            if (cnt !== ref || tc !== (ref == {WIDTH{1'b1}})) begin
                $display("FAIL i=%0d rst_n=%b load=%b en=%b din=%02h cnt=%02h ref=%02h tc=%b",
                         i, r, l, e, d, cnt, ref, tc);
                fail = 1'b1;
            end
            checks = checks + 1;
        end
    endtask

    initial begin
        clk = 0; rst_n = 0; load = 0; en = 0; din = 0;
        seed = 32'h2026_1228; ref = 0; checks = 0; fail = 0;
        #2;
        // 1) 复位优先于 load 与 en
        for (i = 0; i < 4; i = i + 1) step(1'b0, 1'b1, 1'b1, 8'hA5);
        $display("CASE1 reset priority: cnt=%02h tc=%b", cnt, tc);
        // 2) load 优先于 en，连续 load
        step(1'b1, 1'b1, 1'b1, 8'hFE);
        step(1'b1, 1'b1, 1'b1, 8'hFE);
        step(1'b1, 1'b1, 1'b1, 8'hFF);
        $display("CASE2 load priority + tc: cnt=%02h tc=%b", cnt, tc);
        // 3) 从 0xFF 回绕到 0x00
        step(1'b1, 1'b0, 1'b1, 8'h00);
        step(1'b1, 1'b0, 1'b1, 8'h00);
        $display("CASE3 wraparound: cnt=%02h tc=%b", cnt, tc);
        // 4) en=0 保持
        step(1'b1, 1'b0, 1'b0, 8'h00);
        step(1'b1, 1'b0, 1'b0, 8'h00);
        $display("CASE4 hold: cnt=%02h tc=%b", cnt, tc);
        // 5) 随机 500 拍，覆盖最大最小值附近与连续 load
        for (i = 0; i < 500; i = i + 1) begin
            rnd = $random(seed);
            step(1'b1, rnd[0], rnd[1], rnd[15:8]);
        end
        if (fail) $display("RESULT=FAIL checks=%0d", checks);
        else      $display("RESULT=PASS checks=%0d", checks);
        $finish;
    end
endmodule
