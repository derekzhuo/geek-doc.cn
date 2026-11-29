`timescale 1ns/1ps

module mod10_counter (
    input  wire       clk,
    input  wire       rst,
    input  wire       load,
    input  wire       en,
    input  wire [3:0] load_value,
    output reg  [3:0] count
);

    always @(posedge clk) begin
        if (rst) begin
            count <= 4'd0;
        end
`ifdef BUG_RELOAD_RACE
        // 故障注入：终端值上让使能抢在同步装载之前。
        else if (en && count == 4'd9) begin
            count <= 4'd0;
        end
`endif
        else if (load) begin
            if (load_value <= 4'd9)
                count <= load_value;
            else
                count <= 4'd0;
        end
        else if (en) begin
            if (count < 4'd9)
                count <= count + 4'd1;
            else
                count <= 4'd0;
        end
    end

endmodule
