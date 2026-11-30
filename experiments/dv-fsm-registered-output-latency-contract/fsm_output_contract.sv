`timescale 1ns/1ps

module fsm_output_contract #(
    parameter integer REGISTER_OUTPUT = 0
) (
    input  wire clk,
    input  wire rst_n,
    input  wire req,
    input  wire done,
    input  wire inhibit,
    output wire grant
);
    localparam [0:0] IDLE = 1'b0;
    localparam [0:0] BUSY = 1'b1;

    reg state;
    reg next_state;
    wire grant_comb;

    always @* begin
        next_state = state;
        case (state)
            IDLE: if (req)  next_state = BUSY;
            BUSY: if (done) next_state = IDLE;
            default: next_state = IDLE;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= IDLE;
        else
            state <= next_state;
    end

    // The combinational interface acknowledges BUSY unless inhibit is asserted.
    assign grant_comb = (state == BUSY) && !inhibit;

    generate
        if (REGISTER_OUTPUT == 0) begin : g_comb_output
            assign grant = grant_comb;
        end else begin : g_registered_output
`ifdef BUG_BYPASS_REGISTER
            // Deliberate fault: violate the one-cycle registered-output contract.
            assign grant = grant_comb;
`else
            reg grant_q;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n)
                    grant_q <= 1'b0;
                else
                    grant_q <= grant_comb;
            end
            assign grant = grant_q;
`endif
        end
    endgenerate
endmodule
