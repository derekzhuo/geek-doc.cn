`timescale 1ns/1ps

module fsm_illegal_spec #(
    parameter integer MODE = 0
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       advance,
    output logic       busy,
    output logic       done,
    output logic       error
);
    localparam integer MODE_RECOVER = 0;
    localparam integer MODE_HOLD    = 1;
    localparam integer MODE_REPORT  = 2;

    localparam logic [2:0] IDLE  = 3'b000;
    localparam logic [2:0] LOAD  = 3'b001;
    localparam logic [2:0] RUN   = 3'b011;
    localparam logic [2:0] FLUSH = 3'b010;
    localparam logic [2:0] DONE  = 3'b110;

    logic [2:0] state;
    logic [2:0] next_state;
    logic       illegal;
    logic       report_seen;

    always_comb begin
        next_state = state;
        if (advance) begin
            case (state)
                IDLE:  next_state = LOAD;
                LOAD:  next_state = RUN;
                RUN:   next_state = FLUSH;
                FLUSH: next_state = DONE;
                DONE:  next_state = IDLE;
                default: begin
`ifdef BUG_NO_DEFAULT_RECOVERY
                    next_state = state;
`else
                    if (MODE == MODE_RECOVER)
                        next_state = IDLE;
`endif
                end
            endcase
        end else if (MODE == MODE_RECOVER) begin
            case (state)
                IDLE, LOAD, RUN, FLUSH, DONE: next_state = state;
                default: begin
`ifdef BUG_NO_DEFAULT_RECOVERY
                    next_state = state;
`else
                    next_state = IDLE;
`endif
                end
            endcase
        end
    end

    always_comb begin
        case (state)
            IDLE, LOAD, RUN, FLUSH, DONE: illegal = 1'b0;
            default: illegal = 1'b1;
        endcase
        busy = (state == LOAD) || (state == RUN) || (state == FLUSH);
        done = (state == DONE);
        if (MODE == MODE_RECOVER)
            error = illegal;
        else if (MODE == MODE_REPORT)
            error = illegal | report_seen;
        else
            error = 1'b0;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= IDLE;
            report_seen <= 1'b0;
        end else begin
            state <= next_state;
            if ((MODE == MODE_REPORT) && illegal)
                report_seen <= 1'b1;
        end
    end
endmodule
