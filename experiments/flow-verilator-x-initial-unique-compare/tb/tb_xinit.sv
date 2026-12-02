// Observes power-up values and the first few increments of an unreset counter.
// Clock comes from cpp/tb_main.cpp under --no-timing.
module tb_xinit #(
    parameter int WIDTH = 8,
    parameter bit USE_RESET = 0
) (
    input  logic clk,
    output int   tb_status
);

    logic rst_n = 0;
    logic en;
    logic [WIDTH-1:0] count;
    logic rolled;

    unreset_counter #(.WIDTH(WIDTH), .USE_RESET(USE_RESET)) dut (
        .clk(clk), .rst_n(rst_n), .en(en),
        .count(count), .rolled(rolled)
    );

    integer step;
    initial begin
        step = 0;
        en = 1;
        tb_status = 0;
        // The very first sample is the power-up value each --x-initial mode picks.
        $display("cfg USE_RESET=%0d powerup count=%h rolled=%b", USE_RESET, count, rolled);
    end

    always @(posedge clk) begin
        step = step + 1;
        if (step == 3) rst_n = 1;
        if (step <= 6) begin
            $display("step=%0d rst_n=%b count=%h rolled=%b", step, rst_n, count, rolled);
        end
        if (step == 8) begin
            $display("PASS x-initial observe run");
            $finish;
        end
    end

endmodule
