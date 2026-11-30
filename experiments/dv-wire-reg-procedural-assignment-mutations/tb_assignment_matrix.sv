`timescale 1ns/1ps
module tb_assignment_matrix;
  reg a, b, clk, d;
  wire y_wire, y_comb, q_ff;
  integer errors;

  continuous_wire u_wire(.a(a), .b(b), .y(y_wire));
  procedural_comb u_comb(.a(a), .b(b), .y(y_comb));
  procedural_ff u_ff(.clk(clk), .d(d), .q(q_ff));

  task check3;
    input [8*24-1:0] name;
    input actual;
    input expected;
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
    clk = 0; d = 0;
    a = 0; b = 0; #1;
    check3("wire_00", y_wire, 0);
    check3("comb_00", y_comb, 1);
    a = 0; b = 1; #1;
    check3("wire_01", y_wire, 1);
    check3("comb_01", y_comb, 0);
    a = 1; b = 0; #1;
    check3("wire_10", y_wire, 1);
    check3("comb_10", y_comb, 0);
    a = 1; b = 1; #1;
    check3("wire_11", y_wire, 0);
    check3("comb_11", y_comb, 1);
    d = 1; #1;
    check3("ff_before_edge", q_ff, 1'bx);
    clk = 1; #1;
    check3("ff_sample_one", q_ff, 1);
    d = 0; #1;
    check3("ff_hold_one", q_ff, 1);
    clk = 0; #1; clk = 1; #1;
    check3("ff_sample_zero", q_ff, 0);
    if (errors == 0) begin
      $display("TEST_PASS checks=12 errors=0");
      $finish;
    end else begin
      $display("TEST_FAIL checks=12 errors=%0d", errors);
      $fatal(1, "assignment behavior mismatch");
    end
  end
endmodule
