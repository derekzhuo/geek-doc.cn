// Signedness lint matrix lab: one parameterized design under six configurations.
// The module deliberately mixes a narrow operand with a wider accumulator so
// that WIDTH / WIDTHX lint warnings and signed-extension behavior differ by case.
module signed_math #(
    parameter int WIDTH = 8,
    parameter bit IS_SIGNED = 0
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic [WIDTH-1:0]      a,
    input  logic [WIDTH-1:0]      b,
    output logic [WIDTH:0]        sum,
    output logic                  a_gt_b
);

    // IS_SIGNED retypes the same nets; the expression text stays identical
    // across cases so any lint/runtime delta is attributable to signedness.
    if (IS_SIGNED) begin : g_signed
        logic signed [WIDTH-1:0] sa;
        logic signed [WIDTH-1:0] sb;
        logic signed [WIDTH:0]   ssum;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                sa   <= '0;
                sb   <= '0;
                ssum <= '0;
            end else begin
                sa   <= a;
                sb   <= b;
                // Narrow-to-wide assignment: sign extension only when signed.
                ssum <= sa + sb;
            end
        end
        always_comb begin
            sum    = ssum;
            a_gt_b = sa > sb;
        end
    end else begin : g_unsigned
        logic [WIDTH-1:0] ua;
        logic [WIDTH-1:0] ub;
        logic [WIDTH:0]   usum;
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                ua   <= '0;
                ub   <= '0;
                usum <= '0;
            end else begin
                ua   <= a;
                ub   <= b;
                usum <= ua + ub;
            end
        end
        always_comb begin
            sum    = usum;
            a_gt_b = ua > ub;
        end
    end

endmodule
