`timescale 1ns/1ps

module tb_single_driver;
  logic a;
  logic b;
  logic undriven;
  wire logic cont_y;
  wire logic proc_y;
  wire logic resolved_y;
  integer fd;
  integer errors;
  integer test_count;
  string csv_name;
  string vcd_name;

  single_cont u_cont(.a(a), .b(b), .y(cont_y));
  single_proc u_proc(.a(a), .b(b), .y(proc_y));
  dual_wire_logic u_wire(.a(a), .b(b), .y(resolved_y));

  function automatic logic resolved(input logic da, input logic db);
    if (da === db) resolved = da;
    else if ((da === 1'bz) && (db !== 1'bz)) resolved = db;
    else if ((db === 1'bz) && (da !== 1'bz)) resolved = da;
    else resolved = 1'bx;
  endfunction

  task automatic check_vector(input logic ta, input logic tb);
    logic expected_xor;
    logic expected_resolved;
    begin
      a = ta;
      b = tb;
      #1;
      expected_xor = ta ^ tb;
      expected_resolved = resolved(ta, tb);
      test_count = test_count + 1;
      $fdisplay(fd, "%0d,%b,%b,%b,%b,%b", test_count, ta, tb,
                cont_y, proc_y, resolved_y);
      if ((cont_y !== expected_xor) || (proc_y !== expected_xor) ||
          (resolved_y !== expected_resolved)) begin
        errors = errors + 1;
        $display("FAIL vector=%0d a=%b b=%b cont=%b proc=%b resolved=%b expected_xor=%b expected_resolved=%b",
                 test_count, ta, tb, cont_y, proc_y, resolved_y,
                 expected_xor, expected_resolved);
      end else begin
        $display("PASS vector=%0d a=%b b=%b cont=%b proc=%b resolved=%b",
                 test_count, ta, tb, cont_y, proc_y, resolved_y);
      end
    end
  endtask

  initial begin
    if (!$value$plusargs("CSV=%s", csv_name)) csv_name = "results/single_driver.csv";
    if (!$value$plusargs("VCD=%s", vcd_name)) vcd_name = "results/single_driver.vcd";
    fd = $fopen(csv_name, "w");
    if (fd == 0) $fatal(1, "cannot open CSV");
    $fdisplay(fd, "vector,a,b,cont_y,proc_y,resolved_y");
    $dumpfile(vcd_name);
    $dumpvars(0, tb_single_driver);
    errors = 0;
    test_count = 0;
    a = 1'b0;
    b = 1'b0;
    #1;
    if (undriven !== 1'bx) begin
      errors = errors + 1;
      $display("FAIL undriven=%b expected=x", undriven);
    end else begin
      $display("PASS undriven_logic=x");
    end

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
    $display("BASELINE_SUMMARY vectors=%0d undriven_checks=1 errors=%0d", test_count, errors);
    if (errors != 0) $fatal(1, "baseline checks failed");
    $display("BASELINE_PASS");
    $finish;
  end

endmodule
