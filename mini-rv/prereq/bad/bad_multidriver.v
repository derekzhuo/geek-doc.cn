`default_nettype none

// 反例：两个 always 块都对 q 过程赋值。
module bad_multidriver (
    input  wire       clk,
    input  wire       d,
    input  wire       sel,
    output reg        q
);
    always @(posedge clk) begin
        if (sel)
            q <= d;
    end

    always @(posedge clk) begin
        if (!sel)
            q <= ~d;
    end
endmodule

`default_nettype wire
