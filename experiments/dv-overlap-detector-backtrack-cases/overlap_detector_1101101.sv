`timescale 1ns/1ps

module overlap_detector_1101101 #(
    parameter bit OVERLAP = 1'b1
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       bit_in,
    output logic       detect,
    output logic [2:0] prefix_len
);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prefix_len <= 3'd0;
            detect     <= 1'b0;
        end else begin
            detect <= 1'b0;
            case (prefix_len)
                3'd0: prefix_len <= bit_in ? 3'd1 : 3'd0;
                3'd1: prefix_len <= bit_in ? 3'd2 : 3'd0;
                3'd2: prefix_len <= bit_in ? 3'd2 : 3'd3;
                3'd3: prefix_len <= bit_in ? 3'd4 : 3'd0;
                3'd4: prefix_len <= bit_in ? 3'd5 : 3'd0;
                3'd5: prefix_len <= bit_in ? 3'd2 : 3'd6;
                3'd6: begin
                    if (bit_in) begin
                        detect <= 1'b1;
                        if (OVERLAP) begin
`ifdef BUG_OVERLAP_CLEAR
                            prefix_len <= 3'd0;
`else
                            prefix_len <= 3'd4;
`endif
                        end else begin
                            prefix_len <= 3'd0;
                        end
                    end else begin
                        prefix_len <= 3'd0;
                    end
                end
                default: prefix_len <= 3'd0;
            endcase
        end
    end

endmodule
