module free_running_timer #(
    parameter WIDTH = 64
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             preset,
    input  wire [WIDTH-1:0] preset_val,
    input  wire             read_lo,
    input  wire [31:0]      cmp_lo,
    input  wire [31:0]      cmp_hi,
    output wire [31:0]      cnt_lo,
    output wire [31:0]      cnt_hi,
    output wire [WIDTH-1:0] cnt,
    output wire             match
);
    reg [WIDTH-1:0] cnt_q;
    reg [31:0]      snap_lo;
    reg [31:0]      snap_hi;

    always @(posedge clk) begin
        if (!rst_n) begin
            cnt_q   <= {WIDTH{1'b0}};
            snap_lo <= 32'h0;
            snap_hi <= 32'h0;
        end else begin
            cnt_q <= preset ? preset_val : (cnt_q + {{WIDTH-1{1'b0}}, 1'b1});
            if (read_lo) begin
                snap_lo <= cnt_q[31:0];
                snap_hi <= cnt_q[WIDTH-1:32];
            end
        end
    end

    assign cnt    = cnt_q;
    assign cnt_lo = snap_lo;
    assign cnt_hi = snap_hi;
    assign match  = (cnt_q == {cmp_hi, cmp_lo});
endmodule
