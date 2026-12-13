module tb_top;
  logic clk = 0, rst_n = 0;
  logic [7:0] op, a, b, alu_y, fifo_dout, crc_out;
  logic alu_zero, fpush, fpop, fifo_full, fifo_empty, cvalid;
  int errors = 0;

  always #5 clk = ~clk;
  dut_top dut (.*);

  initial begin
    op = 0; a = 0; b = 0; fpush = 0; fpop = 0; cvalid = 0;
    repeat (2) @(posedge clk);
    rst_n = 1;
    @(posedge clk); #1;

    // ALU 通路
    op = types_pkg::ALU_OP_ADD; a = 8'h10; b = 8'h20;
    @(posedge clk); #1;
    if (alu_y !== 8'h30) begin $display("FAIL top alu path %02x", alu_y); errors++; end
    else $display("PASS top alu path");

    // FIFO 通路：组合读，写指针推进后、pop 前 dout 即应指向入口数据
    fpush = 1; a = 8'h5A; @(posedge clk); #1; fpush = 0;
    if (fifo_dout !== 8'h5A) begin $display("FAIL top fifo path %02x", fifo_dout); errors++; end
    else $display("PASS top fifo path");
    fpop  = 1; @(posedge clk); #1; fpop = 0;

    // CRC 通路
    cvalid = 1; b = 8'h01; @(posedge clk); #1; cvalid = 0;
    if (crc_out !== 8'h07) begin $display("FAIL top crc path %02x", crc_out); errors++; end
    else $display("PASS top crc path");

    if (errors == 0) $display("TB RESULT: tb_top PASS");
    else             $display("TB RESULT: tb_top FAIL (%0d errors)", errors);
    $finish(errors == 0 ? 0 : 1);
  end
endmodule
