// Parameterized lane array. Every lane gets a distinct ID, effective input
// and coefficient; all lane accumulators enter the top-level hash.
module rss_lane #(
    parameter logic [31:0] LANE_ID = 32'd1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] sample,
    output logic [63:0] acc,
    output logic [31:0] tag
);
    logic [31:0] state0;
    logic [31:0] state1;
    logic [31:0] effective_input;
    logic [31:0] coefficient;

    always_comb begin
        effective_input = sample ^ LANE_ID;
        coefficient = 32'h9e3779b1 ^ (LANE_ID * 32'h85ebca6b);
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state0 <= LANE_ID;
            state1 <= ~LANE_ID;
            acc <= 64'd0;
            tag <= 32'd0;
        end else begin
            state0 <= state0 * coefficient + effective_input;
            state1 <= {state1[27:0], state1[31:28]} ^ state0 ^ effective_input;
            acc <= acc + {32'd0, state0} + {32'd0, state1} + LANE_ID;
            tag <= state0 ^ state1 ^ LANE_ID;
        end
    end
endmodule

module rss_top #(
    parameter integer N_LANES = 1
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] sample,
    output logic [63:0] hash
);
    logic [63:0] acc [N_LANES];
    logic [31:0] tag [N_LANES];

    for (genvar i = 0; i < N_LANES; i++) begin : g_lane
        rss_lane #(
            .LANE_ID(32'd1 + i)
        ) u_lane (
            .clk(clk),
            .rst_n(rst_n),
            .sample(sample),
            .acc(acc[i]),
            .tag(tag[i])
        );
    end

    always_comb begin
        hash = 64'hcbf29ce484222325;
        for (integer i = 0; i < N_LANES; i++) begin
            hash ^= acc[i] + {32'd0, tag[i]} + i[63:0];
            hash = {hash[62:0], hash[63]} ^ 64'h9e3779b97f4a7c15;
        end
    end
endmodule
