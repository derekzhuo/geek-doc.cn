module tb_alu;
  logic clk = 0, rst_n = 0;
  logic [7:0] op, a, b, y;
  logic zero;
  integer errors = 0;
  integer checks = 0;

  always #5 clk = ~clk;
  alu dut (.clk(clk), .rst_n(rst_n), .op(op), .a(a), .b(b), .y(y), .zero(zero));

  task check;
    input [7:0] expv;
    input integer id;
    begin
      @(posedge clk);
      #1;
      checks = checks + 1;
      if (y !== expv) begin
        $display("FAIL case %0d: got %02x expect %02x", id, y, expv);
        errors = errors + 1;
      end else $display("PASS case %0d: y=%02x", id, y);
    end
  endtask

  initial begin
    repeat (2) @(posedge clk);
    rst_n = 1;
    op = types_pkg::ALU_OP_ADD; a = 8'h03; b = 8'h04; check(8'h07, 1);
    op = types_pkg::ALU_OP_ADD; a = 8'hFF; b = 8'h01; check(8'h00, 2);
    op = types_pkg::ALU_OP_XOR; a = 8'hF0; b = 8'h0F; check(8'hFF, 3);
    op = 8'hFF;             a = 8'hF0; b = 8'h0F; check(8'h00, 4);
    if (errors == 0) $display("TB RESULT: tb_alu PASS (%0d checks)", checks);
    else            $display("TB RESULT: tb_alu FAIL (%0d errors)", errors);
    $finish(errors == 0 ? 0 : 1);
  end
endmodule
