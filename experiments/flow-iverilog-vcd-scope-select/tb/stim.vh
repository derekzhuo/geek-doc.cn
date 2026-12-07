// 三个 testbench 共用的时钟、复位与确定性激励，约 2000 拍。
// 本文件被 tb_full.v / tb_dut.v / tb_single.v 以 `include 方式拼进 module 体内，
// 三者唯一的差异是 $dumpvars 的层次与深度参数。
localparam integer CYCLES = 2000;

initial begin
    clk   = 1'b0;
    rst_n = 1'b0;
    valid = 1'b0;
    ready = 1'b0;
end

always #5 clk = ~clk;

initial begin
    repeat (5) @(negedge clk);
    rst_n = 1'b1;

    for (i = 0; i < CYCLES; i = i + 1) begin
        @(negedge clk);
        valid = (i % 3 != 0);
        ready = (i % 2 == 0);
    end

    repeat (2) @(negedge clk);
    $display("SIM_FINISH cycles=%0d count=%0d state=%0d regA=%0d regB=%0d valid_d=%b",
             CYCLES, count, state, regA, regB, valid_d);
    $finish;
end
