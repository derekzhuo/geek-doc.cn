// 反例演示：同一激励下，加法累加器与被改成减法的版本从第 1 个使能周期即发散
module acc_good (
    input wire clk, input wire rst_n, input wire en,
    input wire [7:0] din, output reg [7:0] sum
);
    always @(posedge clk)
        if (!rst_n) sum <= 8'd0;
        else if (en) sum <= sum + din;
endmodule

module acc_bad (
    input wire clk, input wire rst_n, input wire en,
    input wire [7:0] din, output reg [7:0] sum
);
    always @(posedge clk)
        if (!rst_n) sum <= 8'd0;
        else if (en) sum <= sum - din;
endmodule

module cex_tb;
    reg clk = 0; reg rst_n = 0; reg en = 0;
    reg [7:0] din = 8'd1;
    wire [7:0] good_sum, bad_sum;
    always #5 clk = ~clk;

    acc_good u_good (.clk(clk), .rst_n(rst_n), .en(en), .din(din), .sum(good_sum));
    acc_bad  u_bad  (.clk(clk), .rst_n(rst_n), .en(en), .din(din), .sum(bad_sum));

    integer k;
    initial begin
        $display("cycle good bad match");
        repeat (2) @(posedge clk);
        rst_n = 1; en = 1;
        for (k = 1; k <= 4; k = k + 1) begin
            @(posedge clk);
            #1 $display("%5d %4d %3d %s", k, good_sum, bad_sum,
                       (good_sum === bad_sum) ? "OK" : "DIVERGE");
        end
        $finish;
    end
endmodule
