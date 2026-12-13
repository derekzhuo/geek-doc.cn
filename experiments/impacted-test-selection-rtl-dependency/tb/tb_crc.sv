module tb_crc;
  logic clk = 0, rst_n = 0, valid;
  logic [7:0] din, crc;
  int errors = 0;

  always #5 clk = ~clk;
  crc8 dut (.clk(clk), .rst_n(rst_n), .valid(valid), .din(din), .crc(crc));

  // CRC-8 (poly 0x07, init 0x00) 参考模型；纯函数无重入，静态生命周期即可
  function logic [7:0] crc_step;
    input logic [7:0] cur;
    input logic [7:0] x;
    logic [7:0] v;
    integer i;
    begin
      v = cur ^ x;
      for (i = 0; i < 8; i++)
        v = v[7] ? (v << 1) ^ 8'h07 : (v << 1);
      crc_step = v;
    end
  endfunction

  initial begin
    valid = 0; din = '0;
    repeat (2) @(posedge clk);
    rst_n = 1;
    @(posedge clk); #1;
    if (crc !== 8'h00) begin $display("FAIL crc reset value"); errors++; end

    begin
      logic [7:0] refc;
      integer j;
      refc = 8'h00;
      for (j = 0; j < 8; j++) begin
        valid = 1; din = 8'hA0 + j;
        refc = crc_step(refc, din);
        @(posedge clk); #1;
        if (crc !== refc) begin
          $display("FAIL crc step %0d: got %02x expect %02x", j, crc, refc);
          errors++;
        end
      end
      valid = 0;
      $display("PASS crc 8-byte stream, final=%02x", crc);
    end

    if (errors == 0) $display("TB RESULT: tb_crc PASS");
    else             $display("TB RESULT: tb_crc FAIL (%0d errors)", errors);
    $finish(errors == 0 ? 0 : 1);
  end
endmodule
