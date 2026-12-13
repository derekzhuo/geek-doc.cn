// 故意不收敛的振荡环：en 拉高后 x 每一趟组合求值都翻转，
// 不存在稳定不动点，用于触发 Verilator 运行时 100 趟收敛上限。
module osc (
    input  logic en,
    input  logic seed,
    output logic x
);
    assign x = en ? ~x : seed;
endmodule
