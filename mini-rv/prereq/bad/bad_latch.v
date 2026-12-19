`default_nettype none

// 反例：en=0 时 y 未赋值，组合块需要记住旧值。
module bad_latch (
    input  wire       a,
    input  wire       en,
    output reg        y
);
    always @(*) begin
        if (en)
            y = a;
    end
endmodule

`default_nettype wire
