// 16 个相互独立的三级流水通道：genvar 生成的并行实例让 Verilator
// 能把 eval 切分给多个 mTask，用于 --threads 扩展性与确定性对照。
module pipe_channel #(
    parameter logic [15:0] SEED = 16'hACE1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        enable,
    output logic        valid,
    output logic [15:0] data,
    output logic [31:0] checksum
);
    logic [15:0] lfsr;
    logic [15:0] s1, s2;
    logic        s1_valid, s2_valid;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            lfsr <= SEED;
        else if (enable)
            lfsr <= {lfsr[14:0], 1'b0} ^ (lfsr[15] ? 16'hB400 : 16'h0);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s1       <= '0;
            s1_valid <= 1'b0;
            s2       <= '0;
            s2_valid <= 1'b0;
            valid    <= 1'b0;
            data     <= '0;
            checksum <= '0;
        end else if (enable) begin
            s1       <= {lfsr[7:0], lfsr[15:8]} + {4'h0, lfsr[15:4]};
            s1_valid <= 1'b1;
            s2       <= s1_valid ? s1 + (s1 << 3) + (s1 >> 2) : s2;
            s2_valid <= s1_valid;
            valid    <= s2_valid;
            data     <= s2;
            if (s2_valid) checksum <= checksum + {16'h0, s2};
        end
    end
endmodule

module multi_pipe #(
    parameter int unsigned CHANNELS = 16
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        enable,
    output logic        valid    [CHANNELS],
    output logic [15:0] data     [CHANNELS],
    output logic [31:0] checksum [CHANNELS]
);
    for (genvar i = 0; i < CHANNELS; i++) begin : g_channels
        pipe_channel #(
            .SEED(16'hACE1 ^ 16'(16'h1021 * (i + 1)))
        ) u_channel (
            .clk(clk),
            .rst_n(rst_n),
            .enable(enable),
            .valid(valid[i]),
            .data(data[i]),
            .checksum(checksum[i])
        );
    end
endmodule
