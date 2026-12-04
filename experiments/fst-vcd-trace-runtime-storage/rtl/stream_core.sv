// 多通道流处理核：4 个独立通道，每通道含 LFSR 激励、valid/ready 握手与
// 16 位累加/旋转流水，层次化信号足够丰富，用于波形格式开销的公平对照。
module stream_channel #(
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
    logic [15:0] stage1, stage2;
    logic        s1_valid, s2_valid;
    logic        ready;

    // 下游每 4 周期反压一次，制造 valid/ready 握手起伏
    logic [3:0] beat;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) beat <= '0;
        else        beat <= beat + 4'd1;
    end
    assign ready = (beat[1:0] != 2'b11);

    // 16 位 Galois LFSR，每使能周期推进
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lfsr <= SEED;
        end else if (enable) begin
            lfsr <= {lfsr[14:0], 1'b0} ^ (lfsr[15] ? 16'hB400 : 16'h0);
        end
    end

    // 两级流水：先字节交换加旋转，再累加
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stage1   <= '0;
            s1_valid <= 1'b0;
            stage2   <= '0;
            s2_valid <= 1'b0;
            valid    <= 1'b0;
            data     <= '0;
            checksum <= '0;
        end else if (enable) begin
            stage1   <= {lfsr[7:0], lfsr[15:8]} + {4'h0, lfsr[15:4]};
            s1_valid <= ready;
            stage2   <= s1_valid ? stage1 + (stage1 << 3) : stage2;
            s2_valid <= s1_valid;
            valid    <= s2_valid & ready;
            data     <= stage2;
            if (s2_valid & ready) checksum <= checksum + {16'h0, stage2};
        end
    end
endmodule

module stream_core #(
    parameter int unsigned CHANNELS = 4
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic              enable,
    output logic              valid    [CHANNELS],
    output logic [15:0]       data     [CHANNELS],
    output logic [31:0]       checksum [CHANNELS]
);
    for (genvar i = 0; i < CHANNELS; i++) begin : g_channels
        stream_channel #(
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
