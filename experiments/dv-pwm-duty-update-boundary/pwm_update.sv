`timescale 1ns/1ps

module pwm_update (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       wr_en,
    input  logic [2:0] wr_data,
    output logic       pwm_out,
    output logic [2:0] counter,
    output logic [2:0] active_compare,
    output logic [2:0] pending_compare
);
    localparam logic [2:0] MAX_COUNT = 3'd7;
    localparam logic [2:0] COMMIT_COUNT = MAX_COUNT;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            counter         <= 3'd0;
            active_compare  <= 3'd2;
            pending_compare <= 3'd2;
        end else begin
            if (counter == MAX_COUNT)
                counter <= 3'd0;
            else
                counter <= counter + 1'b1;

`ifdef IMMEDIATE_MODE
            if (wr_en)
                active_compare <= wr_data;
`else
            if (wr_en) begin
                pending_compare <= wr_data;
`ifdef BUG_SHADOW_BYPASS
                active_compare <= wr_data;
`endif
            end
            if (counter == COMMIT_COUNT)
                active_compare <= pending_compare;
`endif
        end
    end

    assign pwm_out = (counter < active_compare);
endmodule
