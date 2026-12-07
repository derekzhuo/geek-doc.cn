// 与 fsm_moore 行为完全相同，唯一区别：状态寄存器显式带 fsm_encoding="one-hot" 属性
// fsm_recode 对带属性的 FSM 直接采用 one-hot，-encoding 参数只对 auto/无属性 FSM 生效
module fsm_moore_attr_onehot (
    input  wire       clk,
    input  wire       rst,
    input  wire       go,
    output reg  [2:0] mode
);
    localparam S0 = 3'd0, S1 = 3'd1, S2 = 3'd2,
               S3 = 3'd3, S4 = 3'd4, S5 = 3'd5;

    (* fsm_encoding = "one-hot" *) reg [2:0] state;
    reg [2:0] next;

    always @(posedge clk) begin
        if (rst) state <= S0;
        else     state <= next;
    end

    always @(*) begin
        next = state;
        case (state)
            S0: if (go) next = S1;
            S1: if (go) next = S2; else next = S0;
            S2: if (go) next = S3; else next = S1;
            S3: if (go) next = S4; else next = S2;
            S4: if (go) next = S5; else next = S3;
            S5:          next = S0;
            default:     next = S0;
        endcase
    end

    always @(*) begin
        case (state)
            S0: mode = 3'd0;
            S1: mode = 3'd1;
            S2: mode = 3'd2;
            S3: mode = 3'd4;
            S4: mode = 3'd5;
            S5: mode = 3'd7;
            default: mode = 3'd0;
        endcase
    end
endmodule
