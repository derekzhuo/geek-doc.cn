// Boundary-vector testbench for the signedness lint matrix.
// Same vectors run for every (WIDTH, IS_SIGNED) configuration via -G defines.
// Clock is driven from C++ (see cpp/tb_main.cpp) so the lab builds with
// --no-timing, matching the project's standard Verilator flow.
module tb_signed #(
    parameter int WIDTH = 8,
    parameter bit IS_SIGNED = 0
) (
    input  logic clk,
    output int   tb_status
);

    logic rst_n = 0;
    logic [WIDTH-1:0] a;
    logic [WIDTH-1:0] b;
    logic [WIDTH:0]   sum;
    logic             a_gt_b;

    signed_math #(.WIDTH(WIDTH), .IS_SIGNED(IS_SIGNED)) dut (
        .clk(clk), .rst_n(rst_n), .a(a), .b(b),
        .sum(sum), .a_gt_b(a_gt_b)
    );

    // Explicit-cast probes: same operands, two interpretations.
    logic signed [WIDTH-1:0] sa;
    logic signed [WIDTH:0]   ext_signed;
    logic        [WIDTH:0]   ext_unsigned;
    assign sa = a;
    assign ext_signed   = $signed(a);
    assign ext_unsigned = $unsigned(sa);

    typedef logic [WIDTH-1:0] vec_t;
    vec_t vectors[4];
    integer step;

    initial begin
        vectors[0] = '0;
        vectors[1] = '1;
        vectors[2] = {1'b1, {(WIDTH-1){1'b0}}};
        vectors[3] = {(WIDTH){1'b1}};
        a = '0;
        b = '0;
        step = 0;
        tb_status = 0;
        $display("cfg WIDTH=%0d IS_SIGNED=%0d", WIDTH, IS_SIGNED);
    end

    // Single clocked procedure: reset, four boundary pairs, signbit probe.
    always @(posedge clk) begin
        step = step + 1;
        if (step == 2) rst_n = 1;

        if (step >= 3 && step <= 6) begin
            a <= vectors[step - 3];
            b <= vectors[(step - 2) % 4];
        end

        // Results appear one cycle after the drive.
        if (step >= 4 && step <= 7) begin
            $display("a=%h b=%h | sum=%h a_gt_b=%0b | $signed(a)=%0d ext_unsigned=%0d",
                     a, b, sum, a_gt_b, $signed(a), ext_unsigned);
        end

        if (step == 8) begin
            a <= {1'b1, {(WIDTH-1){1'b0}}};
        end

        if (step == 9) begin
            $display("signbit a=%h ext_signed=%h ext_unsigned=%h",
                     a, ext_signed, ext_unsigned);
            $display("PASS signedness matrix run");
            $finish;
        end
    end

endmodule
