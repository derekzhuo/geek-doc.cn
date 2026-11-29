`timescale 1ps/1ps

module independent_bit_sync #(
    parameter [3:0] OLD_WORD = 4'h3,
    parameter [3:0] NEW_WORD = 4'h4
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [3:0] async_word,
    output wire [3:0] sync1,
    output wire [3:0] sync2,
    output wire       accepts_word
);
    genvar bit_index;
    generate
        for (bit_index = 0; bit_index < 4; bit_index = bit_index + 1) begin : g_bit
            reg stage1;
            reg stage2;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    stage1 <= 1'b0;
                    stage2 <= 1'b0;
                end else begin
                    stage1 <= async_word[bit_index];
                    stage2 <= stage1;
                end
            end
            assign sync1[bit_index] = stage1;
            assign sync2[bit_index] = stage2;
        end
    endgenerate

`ifdef BUG_IGNORE_WORD_CONSISTENCY
    assign accepts_word = 1'b1;
`else
    assign accepts_word = (sync2 == OLD_WORD) || (sync2 == NEW_WORD);
`endif
endmodule
