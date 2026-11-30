`timescale 1ns/1ps
module resolution_tb;
  logic a, b;
  wire resolved;
  wire strong_pull;
  string run_id, csv_path;
  integer fd, vectors, errors;

  assign resolved = a;
  assign resolved = b;
  assign (strong1, strong0) strong_pull = a;
  assign (pull1, pull0) strong_pull = b;

  function automatic logic equal_strength_expected(input logic da, input logic db);
    begin
      if (da === 1'bz && db === 1'bz) equal_strength_expected = 1'bz;
      else if (da === 1'bz) equal_strength_expected = db;
      else if (db === 1'bz) equal_strength_expected = da;
      else if (da === db) equal_strength_expected = da;
      else equal_strength_expected = 1'bx;
    end
  endfunction

  function automatic logic strong_pull_expected(input logic da, input logic db);
    begin
      if (da === 1'bz) strong_pull_expected = db;
      else strong_pull_expected = da;
    end
  endfunction

  task automatic check_default(input string id, input logic da, input logic db);
    logic expected;
    begin
      a = da;
      b = db;
      expected = equal_strength_expected(da, db);
      #1;
      vectors = vectors + 1;
      if (resolved !== expected) errors = errors + 1;
      $fdisplay(fd, "%s,%s,default,%b,%b,%b,%b,strong,strong", run_id, id, a, b, resolved, expected);
      $display("RESOLUTION_OBS run_id=%s id=%s class=default a=%b b=%b y=%b expected=%b", run_id, id, a, b, resolved, expected);
    end
  endtask

  task automatic check_strength(input string id, input logic da, input logic db);
    logic expected;
    begin
      a = da;
      b = db;
      expected = strong_pull_expected(da, db);
      #1;
      vectors = vectors + 1;
      if (strong_pull !== expected) errors = errors + 1;
      $fdisplay(fd, "%s,%s,strength,%b,%b,%b,%b,strong,pull", run_id, id, a, b, strong_pull, expected);
      $display("RESOLUTION_OBS run_id=%s id=%s class=strength a=%b b=%b y=%b expected=%b", run_id, id, a, b, strong_pull, expected);
    end
  endtask

  initial begin
    if (!$value$plusargs("RUN_ID=%s", run_id)) $fatal(1, "RUN_ID is required");
    if (!$value$plusargs("CSV=%s", csv_path)) $fatal(1, "CSV is required");
    fd = $fopen(csv_path, "w");
    if (fd == 0) $fatal(1, "cannot open CSV");
    vectors = 0;
    errors = 0;
    $fdisplay(fd, "run_id,id,class,a,b,y,resolution_expected,strength_a,strength_b");
    check_default("R01", 1'b0, 1'b0);
    check_default("R02", 1'b0, 1'b1);
    check_default("R03", 1'b0, 1'bz);
    check_default("R04", 1'b0, 1'bx);
    check_default("R05", 1'b1, 1'b0);
    check_default("R06", 1'b1, 1'b1);
    check_default("R07", 1'b1, 1'bz);
    check_default("R08", 1'b1, 1'bx);
    check_default("R09", 1'bz, 1'b0);
    check_default("R10", 1'bz, 1'b1);
    check_default("R11", 1'bz, 1'bz);
    check_default("R12", 1'bz, 1'bx);
    check_strength("S01", 1'b0, 1'b1);
    check_strength("S02", 1'b1, 1'b0);
    check_strength("S03", 1'bz, 1'b0);
    check_strength("S04", 1'bz, 1'b1);
    check_strength("S05", 1'b0, 1'b0);
    $fclose(fd);
    $display("RESOLUTION_SUMMARY vectors=%0d errors=%0d", vectors, errors);
    if (errors != 0) $fatal(1, "resolution mismatch");
    $finish;
  end
endmodule
