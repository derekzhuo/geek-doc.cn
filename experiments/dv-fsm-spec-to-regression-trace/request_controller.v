module request_controller (
    input  wire clk,
    input  wire rst_n,
    input  wire start,
    input  wire hold,
    output wire ready,
    output wire busy,
    output wire done
);
    localparam [1:0] ST_IDLE = 2'd0;
    localparam [1:0] ST_RUN  = 2'd1;
    localparam [1:0] ST_DONE = 2'd2;
    localparam [1:0] ST_HOLD = 2'd3;

    reg [1:0] state;
    reg [1:0] next_state;

    always @* begin
        next_state = state;
        case (state)
            ST_IDLE: begin
                if (start)
                    next_state = ST_RUN;
            end
            ST_RUN: begin
                if (!hold)
                    next_state = ST_DONE;
            end
            ST_DONE: begin
`ifdef BREAK_DONE_PULSE
                next_state = ST_HOLD;
`else
                next_state = ST_IDLE;
`endif
            end
            ST_HOLD: begin
                next_state = ST_IDLE;
            end
            default: begin
                next_state = ST_IDLE;
            end
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n)
            state <= ST_IDLE;
        else
            state <= next_state;
    end

    assign ready = (state == ST_IDLE);
    assign busy  = (state == ST_RUN);
`ifdef BREAK_DONE_PULSE
    assign done  = (state == ST_DONE) || (state == ST_HOLD);
`else
    assign done  = (state == ST_DONE);
`endif
endmodule
