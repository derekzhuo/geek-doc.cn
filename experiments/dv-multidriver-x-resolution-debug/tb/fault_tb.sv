`timescale 1ns/1ps
module fault_tb;
  logic a, b;
  wire y;
  string run_id, csv_path;
  integer fd, vectors, resolution_errors, conflicts;

  fault_dut dut(.a(a), .b(b), .y(y));

  task automatic check_vector(input logic va, input logic vb);
    logic resolution_expected, functional_expected;
    begin
      a = va;
      b = vb;
      resolution_expected = (va === vb) ? va : 1'bx;
      functional_expected = va ^ vb;
      #1;
      vectors = vectors + 1;
      if (y !== resolution_expected) resolution_errors = resolution_errors + 1;
      if (y === 1'bx) conflicts = conflicts + 1;
      $fdisplay(fd, "%s,F%0d,%b,%b,%b,%b,%b", run_id, vectors, a, b, y, resolution_expected, functional_expected);
      $display("FAULT_OBS run_id=%s id=F%0d a=%b b=%b y=%b resolution_expected=%b functional_expected=%b", run_id, vectors, a, b, y, resolution_expected, functional_expected);
    end
  endtask

  initial begin
    if (!$value$plusargs("RUN_ID=%s", run_id)) $fatal(1, "RUN_ID is required");
    if (!$value$plusargs("CSV=%s", csv_path)) $fatal(1, "CSV is required");
    fd = $fopen(csv_path, "w");
    if (fd == 0) $fatal(1, "cannot open CSV");
    vectors = 0;
    resolution_errors = 0;
    conflicts = 0;
    $fdisplay(fd, "run_id,id,a,b,y,resolution_expected,functional_expected");
    check_vector(1'b0, 1'b0);
    check_vector(1'b0, 1'b1);
    check_vector(1'b1, 1'b0);
    check_vector(1'b1, 1'b1);
    $fclose(fd);
    $display("FAULT_SUMMARY vectors=%0d resolution_errors=%0d conflicts=%0d", vectors, resolution_errors, conflicts);
    if (resolution_errors != 0 || conflicts != 2) $fatal(1, "unexpected resolution result");
    $finish;
  end
endmodule
