// tb_good_packet.sv —— good_packet 定向测试台：
// 覆盖复位初态、两次正常握手、一次下游反压（out_ready 拉低）三个场景。
`timescale 1ns/1ps
`default_nettype none

module tb_good_packet;

    localparam int DATA_W = 8;

    logic               clk;
    logic               rst_n;
    logic               in_valid;
    logic               in_ready;
    logic [DATA_W-1:0]  in_data;
    logic               out_valid;
    logic               out_ready;
    logic [DATA_W-1:0]  out_data;

    int errors = 0;

    good_packet #(.DATA_W(DATA_W)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 发起一次上游握手：拉高 valid 并保持数据，直到 in_ready 响应
    task automatic send_packet(input logic [DATA_W-1:0] payload);
        begin
            @(posedge clk);
            in_valid <= 1'b1;
            in_data  <= payload;
            do @(posedge clk); while (!in_ready);
            in_valid <= 1'b0;
            in_data  <= '0;
        end
    endtask

    // 等待下游握手并核对数据
    task automatic expect_packet(input logic [DATA_W-1:0] payload);
        begin
            do @(posedge clk); while (!out_valid);
            if (out_data !== payload) begin
                $display("MISMATCH: expect 0x%0h got 0x%0h", payload, out_data);
                errors++;
            end
            @(posedge clk);
        end
    endtask

    initial begin
        rst_n     = 1'b0;
        in_valid  = 1'b0;
        in_data   = '0;
        out_ready = 1'b1;
        repeat (3) @(posedge clk);
        // 在时钟下降沿释放复位，模拟 reset_sync 同步后的释放时刻，避开有效沿竞争
        @(negedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        if (out_valid !== 1'b0) begin
            $display("MISMATCH: out_valid should be low after reset");
            errors++;
        end

        send_packet(8'h48);
        expect_packet(8'h48);

        // 反压两拍：out_ready 拉低期间数据必须保持
        send_packet(8'h49);
        out_ready = 1'b0;
        repeat (2) @(posedge clk);
        if (out_data !== 8'h49 || out_valid !== 1'b1) begin
            $display("MISMATCH: data not held under backpressure");
            errors++;
        end
        out_ready = 1'b1;
        @(posedge clk);

        send_packet(8'h4a);
        expect_packet(8'h4a);

        if (errors == 0)
            $display("RTL_STYLE_TEST_PASS errors=0");
        else
            $display("RTL_STYLE_TEST_FAIL errors=%0d", errors);
        $finish;
    end

endmodule

`default_nettype wire
