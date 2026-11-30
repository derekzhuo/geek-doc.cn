module fsm_encoding #(
    parameter integer ENCODING = 0
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic [1:0] req,
    output logic [2:0] state_id,
    output logic [5:0] state_code
);
    localparam logic [2:0] IDLE    = 3'd0;
    localparam logic [2:0] FETCH   = 3'd1;
    localparam logic [2:0] DECODE  = 3'd2;
    localparam logic [2:0] EXECUTE = 3'd3;
    localparam logic [2:0] WRITE   = 3'd4;
    localparam logic [2:0] WAIT    = 3'd5;

    localparam logic [5:0] BIN_IDLE    = 6'b000000;
    localparam logic [5:0] BIN_FETCH   = 6'b000001;
    localparam logic [5:0] BIN_DECODE  = 6'b000010;
    localparam logic [5:0] BIN_EXECUTE = 6'b000011;
    localparam logic [5:0] BIN_WRITE   = 6'b000100;
    localparam logic [5:0] BIN_WAIT    = 6'b000101;

    localparam logic [5:0] GRAY_IDLE    = 6'b000000;
    localparam logic [5:0] GRAY_FETCH   = 6'b000001;
    localparam logic [5:0] GRAY_DECODE  = 6'b000011;
    localparam logic [5:0] GRAY_EXECUTE = 6'b000010;
`ifdef BUG_GRAY_WRITE_CODE
    localparam logic [5:0] GRAY_WRITE   = 6'b000111;
`else
    localparam logic [5:0] GRAY_WRITE   = 6'b000110;
`endif
    localparam logic [5:0] GRAY_WAIT    = 6'b000100;

    localparam logic [5:0] ONEHOT_IDLE    = 6'b000001;
    localparam logic [5:0] ONEHOT_FETCH   = 6'b000010;
    localparam logic [5:0] ONEHOT_DECODE  = 6'b000100;
    localparam logic [5:0] ONEHOT_EXECUTE = 6'b001000;
    localparam logic [5:0] ONEHOT_WRITE   = 6'b010000;
    localparam logic [5:0] ONEHOT_WAIT    = 6'b100000;

    logic [5:0] state;
    logic [5:0] next_state;
    logic [2:0] next_id;

    function automatic logic [5:0] encode(input logic [2:0] id);
        begin
            case (id)
                IDLE:    encode = (ENCODING == 0) ? BIN_IDLE    : (ENCODING == 1) ? GRAY_IDLE    : ONEHOT_IDLE;
                FETCH:   encode = (ENCODING == 0) ? BIN_FETCH   : (ENCODING == 1) ? GRAY_FETCH   : ONEHOT_FETCH;
                DECODE:  encode = (ENCODING == 0) ? BIN_DECODE  : (ENCODING == 1) ? GRAY_DECODE  : ONEHOT_DECODE;
                EXECUTE: encode = (ENCODING == 0) ? BIN_EXECUTE : (ENCODING == 1) ? GRAY_EXECUTE : ONEHOT_EXECUTE;
                WRITE:   encode = (ENCODING == 0) ? BIN_WRITE   : (ENCODING == 1) ? GRAY_WRITE   : ONEHOT_WRITE;
                WAIT:    encode = (ENCODING == 0) ? BIN_WAIT    : (ENCODING == 1) ? GRAY_WAIT    : ONEHOT_WAIT;
                default: encode = (ENCODING == 0) ? BIN_IDLE    : (ENCODING == 1) ? GRAY_IDLE    : ONEHOT_IDLE;
            endcase
        end
    endfunction

    function automatic logic [2:0] decode(input logic [5:0] code);
        begin
            if (ENCODING == 0) begin
                case (code)
                    BIN_IDLE:    decode = IDLE;
                    BIN_FETCH:   decode = FETCH;
                    BIN_DECODE:  decode = DECODE;
                    BIN_EXECUTE: decode = EXECUTE;
                    BIN_WRITE:   decode = WRITE;
                    BIN_WAIT:    decode = WAIT;
                    default:     decode = IDLE;
                endcase
            end else if (ENCODING == 1) begin
                case (code)
                    GRAY_IDLE:    decode = IDLE;
                    GRAY_FETCH:   decode = FETCH;
                    GRAY_DECODE:  decode = DECODE;
                    GRAY_EXECUTE: decode = EXECUTE;
                    GRAY_WRITE:   decode = WRITE;
                    GRAY_WAIT:    decode = WAIT;
                    default:      decode = IDLE;
                endcase
            end else begin
                case (code)
                    ONEHOT_IDLE:    decode = IDLE;
                    ONEHOT_FETCH:   decode = FETCH;
                    ONEHOT_DECODE:  decode = DECODE;
                    ONEHOT_EXECUTE: decode = EXECUTE;
                    ONEHOT_WRITE:   decode = WRITE;
                    ONEHOT_WAIT:    decode = WAIT;
                    default:        decode = IDLE;
                endcase
            end
        end
    endfunction

    assign state_code = state;

    always_comb begin
        state_id = decode(state);
        case (state_id)
            IDLE:    next_id = FETCH;
            FETCH:   next_id = DECODE;
            DECODE:  next_id = (req == 2'd0) ? EXECUTE : WAIT;
            EXECUTE: next_id = WRITE;
            WRITE:   next_id = (req == 2'd0) ? FETCH : IDLE;
            WAIT:    next_id = IDLE;
            default: next_id = IDLE;
        endcase
        next_state = encode(next_id);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= encode(IDLE);
        else
            state <= next_state;
    end
endmodule
