// 采样消费模块：在 clk 上升沿且 en 有效时采样 data，
// 用 FNV-1a 风格迭代累积 checksum，并记录采样次数。
module sampler #(parameter int IDX = 0) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        en,
    input  logic [15:0] data,
    output logic [31:0] checksum,
    output int          sample_count
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            checksum     <= 32'h811c9dc5 ^ (32'(IDX) * 32'h01000193);
            sample_count <= 0;
        end else if (en) begin
            checksum     <= (checksum ^ {16'h0000, data}) * 32'h01000193;
            sample_count <= sample_count + 1;
        end
    end
endmodule
