`timescale 1ps/1ps

module teaching_async_release_ff #(
    parameter integer WINDOW_PS = 2000,
    parameter integer OFFSET_PS = 0
) (
    input  wire clk,
    input  wire rst_n,
    input  wire d,
    output reg  q
);
    integer last_release_ps;

    always @(posedge rst_n)
        last_release_ps = $time;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= 1'b0;
`ifdef BUG_IGNORE_RELEASE_WINDOW
        else
            q <= d;
`else
        else if (($time - last_release_ps) >= (WINDOW_PS + OFFSET_PS))
            q <= d;
        else
            q <= 1'bx;
`endif
    end
endmodule
