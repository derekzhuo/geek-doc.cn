`timescale 1ns/1ps
module functional_tb;
  logic a, b;
  wire y;
  string run_id, csv_path, mode;
  integer fd, vectors, errors;

`ifdef RECOVERED
  recovered_dut dut(.a(a), .b(b), .y(y));
`else
  normal_dut dut(.a(a), .b(b), .y(y));
`endif

  task automatic check_vector(input logic va, input logic vb);
    logic independent_expected;
    begin
      a = va;
      b = vb;
      independent_expected = va ^ vb;
      #1;
      vectors = vectors + 1;
      if (y !== independent_expected) errors = errors + 1;
      $fdisplay(fd, "%s,V%0d,%b,%b,%b,%b", run_id, vectors, a, b, y, independent_expected);
      $display("FUNCTIONAL_OBS run_id=%s mode=%s id=V%0d a=%b b=%b y=%b expected=%b", run_id, mode, vectors, a, b, y, independent_expected);
    end
  endtask

  initial begin
    if (!$value$plusargs("RUN_ID=%s", run_id)) $fatal(1, "RUN_ID is required");
    if (!$value$plusargs("CSV=%s", csv_path)) $fatal(1, "CSV is required");
    if (!$value$plusargs("MODE=%s", mode)) $fatal(1, "MODE is required");
    fd = $fopen(csv_path, "w");
    if (fd == 0) $fatal(1, "cannot open CSV");
    vectors = 0;
    errors = 0;
    $fdisplay(fd, "run_id,id,a,b,y,functional_expected");
    check_vector(1'b0, 1'b0);
    check_vector(1'b0, 1'b1);
    check_vector(1'b1, 1'b0);
    check_vector(1'b1, 1'b1);
    $fclose(fd);
    $display("FUNCTIONAL_SUMMARY mode=%s vectors=%0d errors=%0d", mode, vectors, errors);
    if (errors != 0) $fatal(1, "functional mismatch");
    $finish;
  end
endmodule
