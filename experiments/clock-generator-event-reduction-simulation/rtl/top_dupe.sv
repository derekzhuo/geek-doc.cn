// 结构 A（重复生成）：N 个消费模块各用各的时钟线 clks[i]，
// 各自实例化一份完全相同的分频使能逻辑。EN_MISMATCH=1 时，
// SHIFT_IDX 号模块的分频计数器初值错开一拍，用于阴性对照。
module top_dupe #(
    parameter int N = 8,
    parameter int DIV = 4,
    parameter bit EN_MISMATCH = 0,
    parameter int SHIFT_IDX = 0
) (
    input  logic        clks [N],
    input  logic        rst_n,
    input  logic [15:0] stim [N],
    output logic [31:0] checksum [N],
    output int          sample_count [N]
);
    for (genvar i = 0; i < N; i++) begin : g_consumer
        logic        en;
        int          divcnt;

        always @(posedge clks[i] or negedge rst_n) begin
            if (!rst_n) begin
                divcnt <= (EN_MISMATCH && i == SHIFT_IDX) ? 1 : 0;
                en     <= 1'b0;
            end else if (divcnt >= DIV - 1) begin
                divcnt <= 0;
                en     <= 1'b1;
            end else begin
                divcnt <= divcnt + 1;
                en     <= 1'b0;
            end
        end

        sampler #(.IDX(i)) u_sampler (
            .clk(clks[i]), .rst_n(rst_n), .en(en),
            .data(stim[i]), .checksum(checksum[i]),
            .sample_count(sample_count[i])
        );
    end
endmodule
