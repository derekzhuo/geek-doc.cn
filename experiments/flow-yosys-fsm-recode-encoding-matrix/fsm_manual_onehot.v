// 边界对照：手工 one-hot——六个独立 1 位寄存器各自置位/清位，没有编码状态向量
// 也没有 case(state) 结构，fsm_detect/fsm_extract 找不到可提取的编码 FSM
// 行为与 fsm_moore 等价（同样的推进顺序与 mode 输出），但实现风格绕开了 FSM 识别
module fsm_manual_onehot (
    input  wire       clk,
    input  wire       rst,
    input  wire       go,
    output reg  [2:0] mode
);
    reg s0, s1, s2, s3, s4, s5;

    always @(posedge clk) begin
        if (rst) begin
            s0 <= 1'b1; {s1, s2, s3, s4, s5} <= 5'b0;
        end else begin
            s0 <= (rst) || (s0 && !go) || (s1 && !go) || s5;
            s1 <= (s0 && go) || (s2 && !go);
            s2 <= (s1 && go) || (s3 && !go);
            s3 <= (s2 && go) || (s4 && !go);
            s4 <= (s3 && go);
            s5 <= (s4 && go);
        end
    end

    always @(*) begin
        if (s0) mode = 3'd0;
        else if (s1) mode = 3'd1;
        else if (s2) mode = 3'd2;
        else if (s3) mode = 3'd4;
        else if (s4) mode = 3'd5;
        else if (s5) mode = 3'd7;
        else mode = 3'd0;
    end
endmodule
