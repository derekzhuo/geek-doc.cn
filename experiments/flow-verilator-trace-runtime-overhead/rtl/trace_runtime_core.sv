module trace_lane #(
    parameter logic [19:0] SEED = 20'hACE1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        enable,
    output logic        valid,
    output logic [23:0] data,
    output logic [31:0] checksum
);
    logic [19:0] lfsr;
    logic [23:0] stage1, stage2;
    logic        s1_valid, s2_valid;
    logic        ready;
    logic [3:0]  beat;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) beat <= '0;
        else        beat <= beat + 4'd1;
    end

    assign ready = beat[1:0] != 2'b11;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lfsr <= SEED;
        end else if (enable) begin
            lfsr <= {lfsr[18:0], 1'b0} ^ (lfsr[19] ? 20'h90421 : 20'h0);
        end
    end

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
            stage1   <= {4'h0, lfsr} + {8'h0, lfsr[19:4]};
            s1_valid <= ready;
            stage2   <= s1_valid ? stage1 + (stage1 << 2) : stage2;
            s2_valid <= s1_valid;
            valid    <= s2_valid & ready;
            data     <= stage2;
            if (s2_valid & ready) begin
                checksum <= checksum + {8'h0, stage2};
            end
        end
    end
endmodule

module trace_runtime_core #(
    parameter int unsigned LANES = 6
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        enable,
    output logic        valid    [LANES],
    output logic [23:0] data     [LANES],
    output logic [31:0] checksum [LANES]
);
    for (genvar i = 0; i < LANES; i++) begin : g_lanes
        trace_lane #(
            .SEED(20'hACE1 ^ 20'(20'h1021 * (i + 1)))
        ) u_lane (
            .clk(clk),
            .rst_n(rst_n),
            .enable(enable),
            .valid(valid[i]),
            .data(data[i]),
            .checksum(checksum[i])
        );
    end
endmodule
