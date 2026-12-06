// tb_components.sv —— 轻量测试平台四组件（模块形态，不依赖 UVM 与商用仿真器）
//   stream_driver  上游激励：valid-ready 发送、随机间隙、协议错误注入
//   stream_sink    下游从机：随机反压与定长反压两种 ready 策略
//   stream_monitor 沿采样：协议保持检查 + 事务采集，通过层次任务调用交给记分板
//   stream_checker 记分板：定长数组实现期望队列，逐拍比对，汇总并打印统一标记
// 形态说明：iverilog 13 的 class 不支持接口句柄与数组属性，组件以 module 承载，
// 复用粒度是“任务 + 端口”，分层职责与 UVM agent 的 driver/monitor/checker 一一对应。
`timescale 1ns/1ps

// ---------------- 上游驱动 ----------------
module stream_driver (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        in_ready,
    output logic        in_valid,
    output logic [7:0]  in_data,
    output logic        in_last
);
    int unsigned rng_state;

    function automatic int bounded_rand(input int max_val);
        rng_state = rng_state * 1103515245 + 12345;
        return int'(rng_state % (max_val + 1));
    endfunction

    task automatic reset_signals();
        begin
            in_valid <= 1'b0;
            in_data  <= '0;
            in_last  <= 1'b0;
        end
    endtask

    task automatic send_beat(input bit [7:0] data, input bit last);
        bit accepted;
        begin
            accepted = 1'b0;
            @(negedge clk);
            in_valid <= 1'b1;
            in_data  <= data;
            in_last  <= last;
            // 等到某个上升沿确实发生握手，再撤 valid；反压期间持续保持
            while (!accepted) begin
                @(posedge clk);
                if (in_ready) accepted = 1'b1;
            end
            @(negedge clk);
            in_valid <= 1'b0;
            in_last  <= 1'b0;
        end
    endtask

    task automatic send_packet(input bit [7:0] beats [], input int len, input int max_gap);
        begin
            for (int i = 0; i < len; i++) begin
                send_beat(beats[i], i == (len - 1));
                if (i < (len - 1) && max_gap > 0)
                    repeat (bounded_rand(max_gap)) @(negedge clk);
            end
        end
    endtask

    // 错误注入：反压期间保持 valid 却篡改 data，监视器必须抓到协议违例
    task automatic inject_data_instability(input bit [7:0] first_data,
                                           input bit [7:0] mutated_data);
        begin
            @(negedge clk);
            in_valid <= 1'b1;
            in_data  <= first_data;
            in_last  <= 1'b0;
            @(negedge clk);
            while (in_ready) @(negedge clk);       // 等到 FIFO 满、反压出现
            in_data <= mutated_data;               // 违例点：parked 期间 data 变化
            repeat (2) @(negedge clk);
            in_data <= first_data;                 // 恢复合法数据
            while (!in_ready) @(negedge clk);      // 等反压解除
            @(posedge clk);                        // 这一拍完成握手
            @(negedge clk);
            in_valid <= 1'b0;                      // 握手后才撤 valid，不产生次生违例
        end
    endtask
endmodule

// ---------------- 下游从机 ----------------
// 模式寄存器 + 自治 always 进程：配置任务只改模式与剩余周期，时序收敛在单一进程里，
// 避免在 automatic 任务里 fork 线程，也与 Verilator C++ 侧的 SinkAct 逐行对应。
module stream_sink (
    input  logic clk,
    output logic out_ready
);
    localparam int MODE_IDLE = 0;
    localparam int MODE_RANDOM = 1;
    localparam int MODE_HOLD_LOW = 2;
    localparam int MODE_DRAIN = 3;

    int unsigned rng_state;
    int          mode;
    int          cycles_left;
    int          stall_left;
    int          stall_max;

    function automatic int bounded_rand(input int max_val);
        rng_state = rng_state * 1103515245 + 12345;
        return int'(rng_state % (max_val + 1));
    endfunction

    task automatic init_sink();
        begin
            mode        = MODE_IDLE;
            cycles_left = 0;
            stall_left  = 0;
            out_ready   = 1'b0;
        end
    endtask

    task automatic run_random(input int cycles, input int max_stall);
        begin
            mode        = MODE_RANDOM;
            cycles_left = cycles;
            stall_max   = max_stall;
            stall_left  = 0;
        end
    endtask

    task automatic hold_ready_low(input int cycles);
        begin
            mode        = MODE_HOLD_LOW;
            cycles_left = cycles;
        end
    endtask

    task automatic drain(input int cycles);
        begin
            mode        = MODE_DRAIN;
            cycles_left = cycles;
        end
    endtask

    always @(negedge clk) begin
        case (mode)
            MODE_RANDOM: begin
                if (cycles_left <= 0) begin
                    mode      <= MODE_IDLE;
                    out_ready <= 1'b0;
                end else if (stall_left > 0) begin
                    out_ready   <= 1'b0;
                    stall_left  <= stall_left - 1;
                    cycles_left <= cycles_left - 1;
                end else begin
                    out_ready   <= 1'b1;
                    cycles_left <= cycles_left - 1;
                    if (bounded_rand(3) == 0)
                        stall_left <= bounded_rand(stall_max);
                end
            end
            MODE_HOLD_LOW: begin
                out_ready <= 1'b0;
                if (cycles_left <= 1) begin
                    mode      <= MODE_IDLE;
                    out_ready <= 1'b1;
                end
                cycles_left <= cycles_left - 1;
            end
            MODE_DRAIN: begin
                out_ready <= 1'b1;
                if (cycles_left <= 1) mode <= MODE_IDLE;
                cycles_left <= cycles_left - 1;
            end
            default: ;  // IDLE：保持上一拍 ready 电平，避免反压解除后又被拉低
        endcase
    end
endmodule

// ---------------- 记分板 ----------------
module stream_checker (
    input logic clk,
    input logic rst_n
);
    localparam int CAP = 1024;
    bit [7:0] exp_data [0:CAP-1];
    bit       exp_last [0:CAP-1];
    int       exp_head;
    int       exp_count;
    int       errors;
    int       beats;
    int       violations;
    int       max_stall;
    string    test_name;

    task automatic set_name(input string name);
        test_name = name;
    endtask

    task automatic reset_checker();
        begin
            exp_head   = 0;
            exp_count  = 0;
            errors     = 0;
            beats      = 0;
            violations = 0;
            max_stall  = 0;
        end
    endtask

    task automatic expect_push(input bit [7:0] data, input bit last);
        begin
            if (exp_count >= CAP) begin
                $display("CHECKER_FATAL expected queue overflow");
                errors++;
            end else begin
                exp_data[(exp_head + exp_count) % CAP] = data;
                exp_last[(exp_head + exp_count) % CAP] = last;
                exp_count++;
                $display("TXN_PUSH  data=0x%02x last=%0d pending=%0d",
                         data, last, exp_count);
            end
        end
    endtask

    task automatic check_actual(input bit [7:0] data, input bit last);
        begin
            beats++;
            $display("TXN_POP   data=0x%02x last=%0d beat=%0d", data, last, beats);
            if (exp_count == 0) begin
                $display("CHECKER_ERROR beat %0d unexpected output data=0x%02x last=%0d",
                         beats, data, last);
                errors++;
            end else begin
                if (exp_data[exp_head] !== data || exp_last[exp_head] !== last)
                    $display("CHECKER_ERROR beat %0d want data=0x%02x last=%0d got data=0x%02x last=%0d",
                             beats, exp_data[exp_head], exp_last[exp_head], data, last);
                if (exp_data[exp_head] !== data || exp_last[exp_head] !== last)
                    errors++;
                exp_head = (exp_head + 1) % CAP;
                exp_count--;
            end
        end
    endtask

    task automatic note_violation(input string reason);
        begin
            violations++;
            $display("PROTOCOL_VIOLATION %0s", reason);
        end
    endtask

    task automatic note_stall(input int cycles);
        if (cycles > max_stall) max_stall = cycles;
    endtask

    task automatic report();
        begin
            if (exp_count != 0) begin
                $display("CHECKER_ERROR %0d expected beats never observed", exp_count);
                errors++;
            end
            if (errors == 0)
                $display("TB_REUSE_TEST_PASS test=%0s errors=0 violations=%0d max_stall=%0d beats=%0d",
                         test_name, violations, max_stall, beats);
            else
                $display("TB_REUSE_TEST_FAIL test=%0s errors=%0d violations=%0d beats=%0d",
                         test_name, errors, violations, beats);
        end
    endtask
endmodule

// ---------------- 监视器 ----------------
module stream_monitor (
    input logic        clk,
    input logic        rst_n,
    input logic        in_valid,
    input logic        in_ready,
    input logic [7:0]  in_data,
    input logic        in_last,
    input logic        out_valid,
    input logic        out_ready,
    input logic [7:0]  out_data,
    input logic        out_last
);
    bit       prev_valid;
    bit       prev_ready;
    bit [7:0] prev_data;
    int       stall_run;

    // 测试台采样进程：普通 always 即可，组件本身不参与综合
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_valid <= 1'b0;
            prev_ready <= 1'b0;
            stall_run  <= 0;
        end else begin
            // 协议保持检查：上一拍 valid 已拉起且未握手，本拍 valid/data 必须保持
            if (prev_valid && !prev_ready) begin
                if (!in_valid)
                    tb_top.ck.note_violation("valid dropped before handshake");
                else if (in_data !== prev_data)
                    tb_top.ck.note_violation("data changed while valid parked");
            end
            if (in_valid && in_ready)
                tb_top.ck.expect_push(in_data, in_last);
            if (out_valid && out_ready)
                tb_top.ck.check_actual(out_data, out_last);
            if (out_valid && !out_ready) begin
                stall_run <= stall_run + 1;
                tb_top.ck.note_stall(stall_run + 1);
            end else begin
                stall_run <= 0;
            end
            prev_valid <= in_valid;
            prev_ready <= in_ready;
            prev_data  <= in_data;
        end
    end
endmodule
