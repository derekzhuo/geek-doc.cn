module tb_param;
  logic [31:0] d0, d1, d2, d3;
  logic [31:0] l0, l1, l2, l3;
  integer failures;

  param_dut #(
    .BASE(32'h0000_1000), .STRIDE(4), .COUNT(4)
  ) u_default (
    .addr0(d0), .addr1(d1), .addr2(d2), .addr3(d3)
  );

  param_dut #(
    .BASE(32'h0000_2000),
`ifdef BUG_BAD_OVERRIDE
    .STRIDE(7),
`else
    .STRIDE(8),
`endif
    .COUNT(3)
  ) u_local (
    .addr0(l0), .addr1(l1), .addr2(l2), .addr3(l3)
  );

  task automatic check_value(
    input string instance,
    input integer index,
    input logic [31:0] actual,
    input logic [31:0] expected
  );
    begin
      if (actual !== expected) begin
        $display("MISMATCH instance=%s index=%0d actual=%08x expected=%08x",
                 instance, index, actual, expected);
        failures = failures + 1;
      end
    end
  endtask

  initial begin
    failures = 0;
    #1;
    $display("CSV,default,0,%08x", d0);
    $display("CSV,default,1,%08x", d1);
    $display("CSV,default,2,%08x", d2);
    $display("CSV,default,3,%08x", d3);
    $display("CSV,local,0,%08x", l0);
    $display("CSV,local,1,%08x", l1);
    $display("CSV,local,2,%08x", l2);
    $display("CSV,local,3,%08x", l3);

    check_value("default", 0, d0, 32'h0000_1000);
    check_value("default", 1, d1, 32'h0000_1004);
    check_value("default", 2, d2, 32'h0000_1008);
    check_value("default", 3, d3, 32'h0000_100c);
    check_value("local", 0, l0, 32'h0000_2000);
    check_value("local", 1, l1, 32'h0000_2008);
    check_value("local", 2, l2, 32'h0000_2010);
    check_value("local", 3, l3, 32'hffff_ffff);

    $display("SUMMARY instances=2 values=8 failures=%0d", failures);
    if (failures != 0)
      $fatal(1, "SELF_CHECK_FAILED failures=%0d", failures);
    $display("PARAM_REGRESSION_PASS");
    $finish;
  end
endmodule
