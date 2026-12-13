module tb_fifo;
  logic clk = 0, rst_n = 0;
  logic push, pop, full, empty;
  logic [7:0] din, dout;
  int errors = 0;

  always #5 clk = ~clk;
  sync_fifo dut (.clk(clk), .rst_n(rst_n), .push(push), .pop(pop),
                  .din(din), .dout(dout), .full(full), .empty(empty));

  task cycle;
    begin
      @(posedge clk); #1;
    end
  endtask

  initial begin
    push = 0; pop = 0; din = '0;
    repeat (2) @(posedge clk);
    rst_n = 1; cycle;
    if (!empty) begin $display("FAIL fifo not empty after reset"); errors++; end

    for (int i = 1; i <= 4; i++) begin
      push = 1; din = i * 8'h11; cycle;
    end
    push = 0;
    if (!full) begin $display("FAIL fifo not full after 4 pushes"); errors++; end
    else        $display("PASS fifo full flag");

    for (int i = 1; i <= 4; i++) begin
      // dout 是组合读，指向当前 rptr；先采样再让 pop 沿推进指针
      if (dout !== i * 8'h11) begin
        $display("FAIL fifo pop %0d: got %02x expect %02x", i, dout, i * 8'h11);
        errors++;
      end
      pop = 1; cycle;
    end
    pop = 0;
    if (!empty) begin $display("FAIL fifo not empty after 4 pops"); errors++; end
    else         $display("PASS fifo order and empty flag");

    if (errors == 0) $display("TB RESULT: tb_fifo PASS");
    else             $display("TB RESULT: tb_fifo FAIL (%0d errors)", errors);
    $finish(errors == 0 ? 0 : 1);
  end
endmodule
