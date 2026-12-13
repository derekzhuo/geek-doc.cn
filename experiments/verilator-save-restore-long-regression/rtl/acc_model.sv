// 带内部累积状态的被测设计：周期计数器 + Galois LFSR + FNV-1a 校验和，
// 有效数据同时通过 DPI-C 写入外部文件，制造「模型内状态 / 进程外状态」边界。
module acc_model (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        vld,
    input  logic [7:0]  data,
    output logic [31:0] cycle_count,
    output logic [31:0] lfsr,
    output logic [31:0] checksum
);
    import "DPI-C" function void dpi_emit(input int unsigned cycle,
                                          input byte unsigned data);

    localparam logic [31:0] FNV_OFFSET = 32'h811c9dc5;
    localparam logic [31:0] FNV_PRIME  = 32'h01000193;
    localparam logic [31:0] LFSR_SEED  = 32'h12345678;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cycle_count <= 32'd0;
            lfsr        <= LFSR_SEED;
            checksum    <= FNV_OFFSET;
        end else begin
            cycle_count <= cycle_count + 32'd1;
            // Galois LFSR，每拍与输入数据异或，保证状态随激励演化
            if (lfsr[0]) lfsr <= (lfsr >> 1) ^ 32'hedb88320 ^ {24'd0, data};
            else         lfsr <= (lfsr >> 1) ^ {24'd0, data};
            if (vld) begin
                checksum <= (checksum ^ {24'd0, data}) * FNV_PRIME;
                dpi_emit(cycle_count, data);
            end
        end
    end
endmodule
