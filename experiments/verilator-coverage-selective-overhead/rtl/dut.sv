// 多车道数据通路：LANES 个 32 位 ALU 车道 + 节拍计数器，制造足够多的行/翻转计数点
module dut #(parameter int LANES = 8, parameter int W = 32) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic [2:0]       op,
    input  logic [W-1:0]     a,
    input  logic [W-1:0]     b,
    output logic [W-1:0]     result [LANES],
    output logic [LANES-1:0] lane_valid
);
    logic [3:0] tick;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) tick <= '0;
        else        tick <= tick + 1'b1;
    end

    genvar i;
    generate
        for (i = 0; i < LANES; i++) begin: g_lane
            logic [2:0] lane_op;
            assign lane_op = op + i[2:0] + tick[2:0];
            alu_lane #(.W(W)) u_lane (
                .clk   (clk),
                .rst_n (rst_n),
                .op    (lane_op),
                .a     (a + W'(i)),
                .b     (b ^ (W'(i) << 3)),
                .acc   (result[i])
            );
            assign lane_valid[i] = (tick == i[3:0]);
        end
    endgenerate
endmodule
