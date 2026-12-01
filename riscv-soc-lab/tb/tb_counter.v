// counter 模块的定向测试台：复位、保持、使能计数三段激励，
// 比对期望值，失配立即报错，全部通过后打印 PASS 标记。
`timescale 1ns/1ps
module tb_counter;
    localparam integer WIDTH = 8;

    reg               clk = 1'b0;
    reg               rst_n = 1'b0;
    reg               en = 1'b0;
    wire [WIDTH-1:0]  count;

    counter #(.WIDTH(WIDTH)) dut (
        .clk(clk), .rst_n(rst_n), .en(en), .count(count)
    );

    always #5 clk = ~clk;  // 100 MHz

    integer k;
    integer errors = 0;
    reg [WIDTH-1:0] prev;

    initial begin
        // 第一段：复位期输出必须为 0
        repeat (2) @(posedge clk);
        #1;
        if (count !== {WIDTH{1'b0}}) begin
            $display("FAIL reset: count=%0d", count);
            errors = errors + 1;
        end

        // 第二段：释放复位但不拉使能，连续沿输出保持 0
        rst_n = 1'b1;
        repeat (3) @(posedge clk);
        #1;
        if (count !== {WIDTH{1'b0}}) begin
            $display("FAIL hold: count=%0d", count);
            errors = errors + 1;
        end

        // 第三段：使能后每个时钟沿严格加一，用前后采样值比对，不手工数沿
        en = 1'b1;
        for (k = 0; k < 8; k = k + 1) begin
            prev = count;
            @(posedge clk);
            #1;
            if (count !== prev + 1'b1) begin
                $display("FAIL count step %0d: got=%0d exp=%0d", k, count, prev + 1'b1);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("SOC_LAB_SIM_PASS count=%0d", count);
        else
            $display("SOC_LAB_SIM_FAIL errors=%0d", errors);
        $finish;
    end
endmodule
