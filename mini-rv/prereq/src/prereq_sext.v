`default_nettype none

// 立即数符号扩展：复制输入最高位，而不是无条件补零。
module prereq_sext #(
    parameter IN_W  = 12,
    parameter OUT_W = 32
) (
    input  wire [IN_W-1:0]  imm,
    output wire [OUT_W-1:0] extended
);
    assign extended = {{(OUT_W-IN_W){imm[IN_W-1]}}, imm};
endmodule

`default_nettype wire
