module mul_datapath #(
    parameter integer WIDTH = 4,
    parameter integer HOLD_DONE = 0
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             op_start,
    input  wire [WIDTH-1:0] a,
    input  wire [WIDTH-1:0] b,
    input  wire             done_ack,
    output reg              dp_done,
    output reg  [2*WIDTH-1:0] product
);
    localparam integer COUNT_W = 3;

    reg [2*WIDTH-1:0] multiplicand;
    reg [WIDTH-1:0]   multiplier;
    reg [2*WIDTH-1:0] accumulator;
    reg [COUNT_W-1:0] iteration;
    reg               active;

    always @(posedge clk) begin
        if (!rst_n) begin
            multiplicand <= {2*WIDTH{1'b0}};
            multiplier   <= {WIDTH{1'b0}};
            accumulator  <= {2*WIDTH{1'b0}};
            iteration    <= {COUNT_W{1'b0}};
            active       <= 1'b0;
            dp_done      <= 1'b0;
            product      <= {2*WIDTH{1'b0}};
        end else if (op_start) begin
            multiplicand <= {{WIDTH{1'b0}}, a};
            multiplier   <= b;
            accumulator  <= {2*WIDTH{1'b0}};
            iteration    <= {COUNT_W{1'b0}};
            active       <= 1'b1;
            dp_done      <= 1'b0;
        end else if (active) begin
            if (multiplier[0])
                accumulator <= accumulator + multiplicand;
            else
                accumulator <= accumulator;

            multiplicand <= multiplicand << 1;
            multiplier   <= multiplier >> 1;

            if (iteration == WIDTH-1) begin
                active  <= 1'b0;
                dp_done <= 1'b1;
                if (multiplier[0])
                    product <= accumulator + multiplicand;
                else
                    product <= accumulator;
            end else begin
                iteration <= iteration + 1'b1;
            end
        end else begin
            if (done_ack)
                dp_done <= 1'b0;
            else if (!HOLD_DONE)
                dp_done <= 1'b0;
        end
    end
endmodule


module mul_top #(
    parameter integer WIDTH = 4,
    parameter integer HOLD_DONE = 0
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             start,
    input  wire [WIDTH-1:0] a,
    input  wire [WIDTH-1:0] b,
    output reg              accept,
    output reg              done,
    output reg              overflow,
    output wire             busy,
    output wire [2*WIDTH-1:0] product
);
    localparam [1:0] IDLE     = 2'd0;
    localparam [1:0] RUN      = 2'd1;
    localparam [1:0] WAIT_LOW = 2'd2;

    reg [1:0] state;
    reg       start_d;
    reg       pending;
    reg [WIDTH-1:0] pending_a;
    reg [WIDTH-1:0] pending_b;
    reg [WIDTH-1:0] op_a;
    reg [WIDTH-1:0] op_b;
    reg       op_start;
    reg       done_ack;
    wire      dp_done;

    wire request_event = start & ~start_d;

`ifdef BAD_LEVEL_START
    wire idle_start = start;
`else
    wire idle_start = request_event;
`endif

`ifdef BAD_DROP_REQUEST
    wire request_while_busy = 1'b0;
`else
    wire request_while_busy = request_event;
`endif

    assign busy = (state != IDLE) || pending;

    mul_datapath #(
        .WIDTH(WIDTH),
        .HOLD_DONE(HOLD_DONE)
    ) u_datapath (
        .clk(clk),
        .rst_n(rst_n),
        .op_start(op_start),
        .a(op_a),
        .b(op_b),
        .done_ack(done_ack),
        .dp_done(dp_done),
        .product(product)
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            state     <= IDLE;
            start_d   <= 1'b0;
            pending   <= 1'b0;
            pending_a <= {WIDTH{1'b0}};
            pending_b <= {WIDTH{1'b0}};
            op_a      <= {WIDTH{1'b0}};
            op_b      <= {WIDTH{1'b0}};
            op_start  <= 1'b0;
            done_ack  <= 1'b0;
            accept    <= 1'b0;
            done      <= 1'b0;
            overflow  <= 1'b0;
        end else begin
            start_d  <= start;
            op_start <= 1'b0;
            accept   <= 1'b0;
            done     <= 1'b0;
            overflow <= 1'b0;

            case (state)
                IDLE: begin
                    done_ack <= 1'b0;
                    if (pending) begin
                        op_a      <= pending_a;
                        op_b      <= pending_b;
                        op_start  <= 1'b1;
                        accept    <= 1'b1;
                        pending   <= 1'b0;
                        state     <= RUN;
                    end else if (idle_start) begin
                        op_a      <= a;
                        op_b      <= b;
                        op_start  <= 1'b1;
                        accept    <= 1'b1;
                        state     <= RUN;
                    end
                end

                RUN: begin
                    if (dp_done) begin
                        done     <= 1'b1;
                        done_ack <= 1'b1;
                        state    <= WAIT_LOW;

                        if (request_while_busy) begin
                            if (!pending) begin
                                pending   <= 1'b1;
                                pending_a <= a;
                                pending_b <= b;
                            end else begin
                                overflow <= 1'b1;
                            end
                        end
                    end else begin
                        if (request_while_busy) begin
                            if (!pending) begin
                                pending   <= 1'b1;
                                pending_a <= a;
                                pending_b <= b;
                            end else begin
                                overflow <= 1'b1;
                            end
                        end
                    end
                end

                WAIT_LOW: begin
                    if (!dp_done) begin
                        done_ack <= 1'b0;
                        if (pending) begin
                            op_a      <= pending_a;
                            op_b      <= pending_b;
                            op_start  <= 1'b1;
                            accept    <= 1'b1;
                            state     <= RUN;
                            if (request_while_busy) begin
                                pending   <= 1'b1;
                                pending_a <= a;
                                pending_b <= b;
                            end else begin
                                pending <= 1'b0;
                            end
                        end else if (request_while_busy) begin
                            op_a      <= a;
                            op_b      <= b;
                            op_start  <= 1'b1;
                            accept    <= 1'b1;
                            state     <= RUN;
                        end else begin
                            state <= IDLE;
                        end
                    end else if (request_while_busy) begin
                        if (!pending) begin
                            pending   <= 1'b1;
                            pending_a <= a;
                            pending_b <= b;
                        end else begin
                            overflow <= 1'b1;
                        end
                    end
                end

                default: begin
                    state    <= IDLE;
                    pending  <= 1'b0;
                    done_ack <= 1'b0;
                end
            endcase

`ifdef BAD_DONE_REPEAT
            done <= dp_done;
`endif
        end
    end
endmodule
