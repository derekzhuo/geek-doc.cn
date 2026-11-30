`timescale 1ns/1ps
module tb_multi_wire;
  reg a, b;
  wire y;
  integer errors;
  multi_wire dut(.a(a), .b(b), .y(y));

  task check;
    input actual;
    input expected;
    input [8*8-1:0] name;
    begin
      if (actual !== expected) begin
        $display("CHECK name=%0s actual=%b expected=%b verdict=FAIL", name, actual, expected);
        errors = errors + 1;
      end else begin
        $display("CHECK name=%0s actual=%b expected=%b verdict=PASS", name, actual, expected);
      end
    end
  endtask

  initial begin
    errors = 0;
    a=0; b=0; #1; check(y, 0, "drive_00");
    a=0; b=1; #1; check(y, 1'bx, "drive_01");
    a=1; b=0; #1; check(y, 1'bx, "drive_10");
    a=1; b=1; #1; check(y, 1, "drive_11");
    if (errors == 0) begin
      $display("TEST_PASS checks=4 errors=0");
      $finish;
    end else begin
      $display("TEST_FAIL checks=4 errors=%0d", errors);
      $fatal(1, "net resolution mismatch");
    end
  end
endmodule
