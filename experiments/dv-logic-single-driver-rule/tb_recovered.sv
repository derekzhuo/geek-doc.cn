`timescale 1ns/1ps

module tb_recovered;
  logic a;
  logic b;
  wire logic dual_y;
  wire logic mixed_y;
  integer fd;
  integer errors;
  integer test_count;
  string csv_name;
  string vcd_name;

  dual_cont u_dual(.a(a), .b(b), .y(dual_y));
  mixed_cont_proc u_mixed(.a(a), .b(b), .y(mixed_y));

  task automatic check_vector(input logic ta, input logic tb);
    logic expected;
    begin
      a = ta;
      b = tb;
      #1;
      expected = ta ^ tb;
      test_count = test_count + 1;
      $fdisplay(fd, "%0d,%b,%b,%b,%b", test_count, ta, tb, dual_y, mixed_y);
      if ((dual_y !== expected) || (mixed_y !== expected)) begin
        errors = errors + 1;
        $display("FAIL recovered_vector=%0d a=%b b=%b dual=%b mixed=%b expected=%b",
                 test_count, ta, tb, dual_y, mixed_y, expected);
      end else begin
        $display("PASS recovered_vector=%0d a=%b b=%b dual=%b mixed=%b",
                 test_count, ta, tb, dual_y, mixed_y);
      end
    end
  endtask

  initial begin
    if (!$value$plusargs("CSV=%s", csv_name)) csv_name = "results/recovered.csv";
    if (!$value$plusargs("VCD=%s", vcd_name)) vcd_name = "results/recovered.vcd";
    fd = $fopen(csv_name, "w");
    if (fd == 0) $fatal(1, "cannot open CSV");
    $fdisplay(fd, "vector,a,b,dual_y,mixed_y");
    $dumpfile(vcd_name);
    $dumpvars(0, tb_recovered);
    errors = 0;
    test_count = 0;
    check_vector(1'b0, 1'b0);
    check_vector(1'b0, 1'b1);
    check_vector(1'b1, 1'b0);
    check_vector(1'b1, 1'b1);
    check_vector(1'b0, 1'bx);
    check_vector(1'bx, 1'b0);
    check_vector(1'b1, 1'bx);
    check_vector(1'bx, 1'b1);
    check_vector(1'bx, 1'bx);
    $fclose(fd);
    $display("RECOVERY_SUMMARY vectors=%0d errors=%0d", test_count, errors);
    if (errors != 0) $fatal(1, "recovery checks failed");
    $display("RECOVERY_PASS");
    $finish;
  end
endmodule
