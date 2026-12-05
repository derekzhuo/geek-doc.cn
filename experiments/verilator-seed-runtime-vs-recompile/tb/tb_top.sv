module tb_top;
  /* verilator lint_off WIDTHEXPAND */
  /* verilator lint_off WIDTHTRUNC */
  // RECOMPILE 模式：Verilator -GSEED=<n> 在 elaboration 期覆盖此参数
  parameter int SEED = 1;
  parameter int TXNS = 100000;

  logic        clk /* verilator public */;
  logic        rst_n;
  logic        in_valid;
  logic [31:0] in_data;
  logic        out_valid;
  logic [31:0] out_data;

  int          seed = SEED;
  int          txns = TXNS;
  bit          seed_from_plusarg;
  int          cycle;
  int          drv_i;
  int          seen;
  bit [63:0]   checksum;
  logic [31:0] rng;
  logic        done /* verilator public */ = 1'b0;

  poly_acc dut (
    .clk(clk),
    .rst_n(rst_n),
    .in_valid(in_valid),
    .in_data(in_data),
    .out_valid(out_valid),
    .out_data(out_data)
  );

  function automatic logic [31:0] xorshift32(input logic [31:0] x);
    x = x ^ (x << 13);
    x = x ^ (x >> 17);
    x = x ^ (x << 5);
    return x;
  endfunction

  function automatic bit [63:0] fnv_step(input bit [63:0] h, input logic [31:0] v);
    for (int i = 0; i < 4; i++) begin
      h = h ^ v[8*i +: 8];
      h = h * 64'd1099511628211;
    end
    return h;
  endfunction

  initial begin
    checksum = 64'hcbf29ce484222325;
    clk      = 1'b0;
    rst_n    = 1'b0;
    in_valid = 1'b0;
    in_data  = '0;
    if ($value$plusargs("SEED=%d", seed)) begin
      seed_from_plusarg = 1'b1;
    end
    void'($value$plusargs("TXNS=%d", txns));
    if (seed == 0) begin
      $fatal(1, "SEED must be non-zero for xorshift32");
    end
  end

  always @(negedge clk) begin
    if (!done) begin
      cycle++;
      if (cycle <= 2) begin
        if (cycle == 2) rst_n <= 1'b1;
      end else if (cycle <= 2 + txns) begin
        drv_i = cycle - 3;
        rng = xorshift32(rng ^ (seed + drv_i));
        in_data  <= rng;
        in_valid <= 1'b1;
        if (out_valid) begin
          checksum = fnv_step(checksum, out_data);
          seen++;
        end
      end else begin
        in_valid <= 1'b0;
        if (out_valid) begin
          checksum = fnv_step(checksum, out_data);
          seen++;
        end
        if (seen == txns) begin
          $display("SUMMARY seed=%0d source=%s txns=%0d seen=%0d checksum=0x%016h",
                   seed, seed_from_plusarg ? "plusarg" : "macro",
                   txns, seen, checksum);
          done = 1'b1;
        end
      end
    end
  end
endmodule
