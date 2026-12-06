// tb_top.sv —— 同一 DUT 上的三类用例入口，plusarg 选择：
//   +TEST=directed 定向向量 / +TEST=random 固定种子约束随机 / +TEST=error 反压超时与协议错误注入
`timescale 1ns/1ps

module tb_top;
    localparam int DATA_W = 8;
    localparam int DEPTH  = 4;

    logic        clk;
    logic        rst_n;
    logic        in_valid;
    logic        in_ready;
    logic [7:0]  in_data;
    logic        in_last;
    logic        out_valid;
    logic        out_ready;
    logic [7:0]  out_data;
    logic        out_last;
    logic [2:0]  fill_cnt;

    initial clk = 0;
    always #5 clk = ~clk;

    stream_fifo #(.DATA_W(DATA_W), .DEPTH(DEPTH)) dut (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .in_ready(in_ready),
        .in_data(in_data),   .in_last(in_last),
        .out_valid(out_valid), .out_ready(out_ready),
        .out_data(out_data),   .out_last(out_last),
        .fill_cnt(fill_cnt)
    );

    stream_driver drv (
        .clk(clk), .rst_n(rst_n), .in_ready(in_ready),
        .in_valid(in_valid), .in_data(in_data), .in_last(in_last)
    );

    stream_sink sink (
        .clk(clk), .out_ready(out_ready)
    );

    stream_checker ck (
        .clk(clk), .rst_n(rst_n)
    );

    stream_monitor mon (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .in_ready(in_ready),
        .in_data(in_data),   .in_last(in_last),
        .out_valid(out_valid), .out_ready(out_ready),
        .out_data(out_data),   .out_last(out_last)
    );

    string test_name;

    // ---------------- 定向用例：已知向量 + 确定预期 ----------------
    task automatic run_directed();
        bit [7:0] p0[] = '{8'h48, 8'h49, 8'h4a};
        bit [7:0] p1[] = '{8'h10, 8'h11};
        bit [7:0] p2[] = '{8'h7f};
        ck.set_name("directed");
        ck.reset_checker();
        drv.rng_state  = 32'd20261207;
        sink.rng_state = 32'd20261208;
        sink.run_random(3000, 2);
        drv.reset_signals();
        drv.send_packet(p0, 3, 0);
        drv.send_packet(p1, 2, 0);
        drv.send_packet(p2, 1, 0);
        repeat (40) @(posedge clk);
        ck.report();
        $finish;
    endtask

    // ---------------- 约束随机用例：固定种子，可复现 ----------------
    task automatic run_random();
        bit [7:0]  pkt[];
        int        len;
        int unsigned seed;
        ck.set_name("random");
        ck.reset_checker();
        drv.rng_state  = 32'd1111;
        sink.rng_state = 32'd2222;
        seed = 32'd20261207;
        sink.run_random(9000, 4);
        drv.reset_signals();
        for (int p = 0; p < 12; p++) begin
            seed = seed * 1103515245 + 12345;
            len  = 1 + int'((seed >> 8) % 6);   // 包长 1..6，约束写死在表达式里
            pkt  = new[len];
            for (int i = 0; i < len; i++) begin
                seed = seed * 1103515245 + 12345;
                pkt[i] = seed[7:0];
            end
            drv.send_packet(pkt, len, 3);        // 拍间空闲 0..3 拍
        end
        repeat (60) @(posedge clk);
        ck.report();
        $finish;
    endtask

    // ---------------- 错误注入：反压超时 + 协议违例 ----------------
    task automatic run_error();
        bit [7:0] fill_beats[];
        ck.set_name("error");
        ck.reset_checker();
        drv.rng_state  = 32'd3333;
        sink.rng_state = 32'd4444;
        drv.reset_signals();
        sink.init_sink();

        // 场景一：下游反压 20 拍，FIFO 写满后上游 parked，数据必须保持
        fill_beats = new[DEPTH];
        for (int i = 0; i < DEPTH; i++) fill_beats[i] = 8'ha0 + i;
        sink.hold_ready_low(26);
        drv.send_packet(fill_beats, DEPTH, 0);
        repeat (25) @(posedge clk);
        sink.drain(40);
        repeat (30) @(posedge clk);
        if (ck.max_stall < 20)
            $display("CHECKER_ERROR expected max_stall>=20, got %0d", ck.max_stall);

        // 场景二：FIFO 满时篡改 parked 数据，监视器必须报违例，DUT 不得收入脏数据
        sink.hold_ready_low(30);
        repeat (2) @(posedge clk);
        drv.inject_data_instability(8'h5a, 8'ha5);
        repeat (4) @(posedge clk);
        sink.drain(60);
        repeat (40) @(posedge clk);
        if (ck.violations < 1)
            $display("CHECKER_ERROR expected protocol violation, got %0d", ck.violations);
        ck.report();
        $finish;
    endtask

    initial begin
        if (!$value$plusargs("TEST=%s", test_name)) test_name = "directed";
        $display("TB_START test=%0s seed_fixed=20261207", test_name);
        rst_n = 1'b0;
        sink.init_sink();
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);
        // iverilog 13 对字符串 case 标签支持不完整，用 if/else 链分发用例
        if (test_name == "directed")
            run_directed();
        else if (test_name == "random")
            run_random();
        else if (test_name == "error")
            run_error();
        else begin
            $display("UNKNOWN_TEST %0s", test_name);
            $finish;
        end
    end

    initial begin
        #200000;
        $display("TB_TIMEOUT test=%0s", test_name);
        $finish;
    end
endmodule
