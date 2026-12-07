// 参考模型包装：把 RTL 的 fsm_moore 包成 ref_dut，与门级网表 gate_dut 同接口
module ref_dut (
    input  wire       clk,
    input  wire       rst,
    input  wire       go,
    output wire [2:0] mode
);
    fsm_moore u_ref (.clk(clk), .rst(rst), .go(go), .mode(mode));
endmodule
