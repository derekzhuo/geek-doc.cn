// 结构 B（共享生成）：单一 clk、单一分频使能逻辑，
// en 扇出到全部消费模块。时钟与使能的采样关系与结构 A 完全一致，
// 区别只在事件来源从 N 份收敛为 1 份。
module top_shared #(
    parameter int N = 8,
    parameter int DIV = 4
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [15:0] stim [N],
    output logic [31:0] checksum [N],
    output int          sample_count [N]
);
    logic en;
    int   divcnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            divcnt <= 0;
            en     <= 1'b0;
        end else if (divcnt >= DIV - 1) begin
            divcnt <= 0;
            en     <= 1'b1;
        end else begin
            divcnt <= divcnt + 1;
            en     <= 1'b0;
        end
    end

    for (genvar i = 0; i < N; i++) begin : g_consumer
        sampler #(.IDX(i)) u_sampler (
            .clk(clk), .rst_n(rst_n), .en(en),
            .data(stim[i]), .checksum(checksum[i]),
            .sample_count(sample_count[i])
        );
    end
endmodule
