`timescale 1ns/1ps

module tb_sequential_swap_pipe;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic en = 1'b0;
    logic [7:0] din_a = 8'h00;
    logic [7:0] din_b = 8'h00;
    logic [7:0] swap_a, swap_b, pipe1, pipe2;
    logic race_source = 1'b0;
    logic race_q;
    logic race_arm = 1'b0;
    logic race_next = 1'b0;
    integer current_cycle = 0;
    integer cycle;

    sequential_swap_pipe dut (.*);

    always #5 clk = ~clk;

    task automatic drive_input(input integer n);
        begin
            case (n)
                 1: begin din_a = 8'h00; din_b = 8'h00; en = 1'b0; end
                 2: begin din_a = 8'h11; din_b = 8'ha1; en = 1'b1; end
                 3: begin din_a = 8'h22; din_b = 8'hb2; en = 1'b1; end
                 4: begin din_a = 8'h33; din_b = 8'hc3; en = 1'b1; end
                 5: begin din_a = 8'h44; din_b = 8'hd4; en = 1'b0; end
                 6: begin din_a = 8'h55; din_b = 8'he5; en = 1'b1; end
                 7: begin din_a = 8'h66; din_b = 8'hf6; en = 1'b1; end
                 8: begin din_a = 8'h77; din_b = 8'h07; en = 1'b1; end
                 9: begin din_a = 8'h88; din_b = 8'h18; en = 1'b0; end
                10: begin din_a = 8'h99; din_b = 8'h29; en = 1'b1; end
                11: begin din_a = 8'haa; din_b = 8'h3a; en = 1'b1; end
                12: begin din_a = 8'hbb; din_b = 8'h4b; en = 1'b1; end
                default: begin din_a = 8'hxx; din_b = 8'hxx; en = 1'bx; end
            endcase
        end
    endtask

    // 与 DUT 同在 active region 执行：这里只记录，不把竞态结果当合格判据。
    always @(posedge clk) begin
        if (race_arm)
            race_source = race_next;
        if (current_cycle >= 1 && current_cycle <= 12)
            $display("ACTIVE_SAMPLE cycle=%0d pipe2=%02x", current_cycle, pipe2);
        if (race_arm)
            $display("RACE_ACTIVE source=%0b race_q=%0b", race_source, race_q);
    end

    initial begin
        // 第5拍天然还有一次复位采样；第1个编号向量从15 ns开始。
        for (cycle = 1; cycle <= 12; cycle = cycle + 1) begin
            @(negedge clk);
            current_cycle = cycle;
            rst_n = (cycle == 1) ? 1'b0 : 1'b1;
            drive_input(cycle);
            @(posedge clk);
            #1;
            $display("STATE cycle=%0d time=%0t rst_n=%0b en=%0b din_a=%02x din_b=%02x swap_a=%02x swap_b=%02x pipe1=%02x pipe2=%02x",
                     cycle, $time, rst_n, en, din_a, din_b,
                     swap_a, swap_b, pipe1, pipe2);
        end

        // 同沿竞争：TB 阻塞翻转 source，DUT 同时用 NBA 采样 source。
        @(negedge clk);
        current_cycle = 0;
        en = 1'b0;
        race_source = 1'b0;
        race_next = 1'b1;
        race_arm = 1'b1;
        @(posedge clk);
        #1;
        $display("RACE_OBS source=%0b race_q=%0b schedule_class=%s",
                 race_source, race_q, race_q ? "new" : "old");

        // 安全对照：在负沿提前驱动，下一正沿没有 TB 写过程竞争。
        @(negedge clk);
        race_arm = 1'b0;
        race_source = 1'b0;
        @(posedge clk);
        #1;
        $display("RACE_SAFE source=%0b race_q=%0b", race_source, race_q);
        $display("SIM_COMPLETE cycles=12");
        $finish;
    end
endmodule
