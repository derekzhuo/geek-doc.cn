`timescale 1ns/1ps

module fsm_outputs #(
    parameter bit MEALY = 1'b0
) (
    input  logic clk,
    input  logic rst_n,
    input  logic req,
    input  logic done,
    output logic busy
);
    typedef enum logic {IDLE = 1'b0, BUSY = 1'b1} state_t;
    state_t state, next_state;

    always_comb begin
        next_state = state;
        case (state)
            IDLE: if (req)  next_state = BUSY;
            BUSY: if (done) next_state = IDLE;
            default: next_state = IDLE;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= IDLE;
        else
            state <= next_state;
    end

    generate
        if (MEALY) begin : g_mealy
            always_comb begin
                busy = ((state == IDLE) && req) ||
                       ((state == BUSY) && !done);
            end
        end else begin : g_moore
`ifdef BUG_MOORE_FOLLOWS_REQ
            always_comb busy = req;
`else
            always_comb busy = (state == BUSY);
`endif
        end
    endgenerate
endmodule
