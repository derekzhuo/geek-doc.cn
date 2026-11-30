module macro_probe;
  localparam int OBSERVED_WIDTH = `PAYLOAD_W;

  initial begin
    $display("MACRO_WIDTH=%0d", OBSERVED_WIDTH);
    if (OBSERVED_WIDTH != 8 && OBSERVED_WIDTH != 16)
      $fatal(1, "UNEXPECTED_MACRO_WIDTH=%0d", OBSERVED_WIDTH);
    $finish;
  end
endmodule
