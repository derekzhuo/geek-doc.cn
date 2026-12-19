`default_nettype none

// 组合逻辑：进入 always 块先给 y 默认值，所有分支都不存在保持旧值的路径。
module prereq_mux32 (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire        sel,
    output reg  [31:0] y
);
    always @(*) begin
        y = a;
        if (sel)
            y = b;
    end
endmodule

`default_nettype wire
