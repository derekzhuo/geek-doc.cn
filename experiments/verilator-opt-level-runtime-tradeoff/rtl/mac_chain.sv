// 参数化乘加链：足够深的组合运算，让仿真成为计算密集型负载
module mac_chain #(
    parameter int N = 16,
    parameter int W = 16
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic [W-1:0]      din,
    output logic [63:0]       dout
);
    logic [63:0] stage [0:N];

    assign stage[0] = {{(64-W){1'b0}}, din};

    genvar i;
    generate
        for (i = 0; i < N; i++) begin : g_mac
            always_ff @(posedge clk or negedge rst_n) begin
                if (!rst_n)
                    stage[i+1] <= '0;
                else
                    // 每级乘一个奇数系数再加级值，制造可校验的确定性运算
                    stage[i+1] <= stage[i] * (64'(2*i + 3)) + stage[i] + 64'(din);
            end
        end
    endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) dout <= '0;
        else        dout <= stage[N];
    end
endmodule
