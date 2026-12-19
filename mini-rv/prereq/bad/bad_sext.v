`default_nettype none

// 反例：把 12 位立即数零扩展到 32 位，负数会变成正数。
module bad_sext (
    input  wire [11:0] imm,
    output wire [31:0] extended
);
    assign extended = {{20{1'b0}}, imm};
endmodule

`default_nettype wire
