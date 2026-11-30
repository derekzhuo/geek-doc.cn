`timescale 1ns/1ps

module tb_pulse_chain #(
    parameter integer N = 5
);
    reg clk;
    reg rst;
    reg inject;
    wire pulse_out;
    integer cycle;
    integer errors;

    pulse_chain #(.N(N)) dut (
        .clk       (clk),
        .rst       (rst),
        .inject    (inject),
        .pulse_out (pulse_out)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!rst) begin
            #1 cycle = cycle + 1;
        end
    end

    generate
        for (genvar k = 0; k < N; k = k + 1) begin : g_check
            always @(posedge clk) begin
                if (!rst) begin
                    #2;
                    $display("TRACE cycle=%0d cell=%0d q=%b",
                             cycle, k, dut.g_stage[k].u_delay.q);
                    if (dut.g_stage[k].u_delay.q !== (cycle == k)) begin
                        errors = errors + 1;
                        $display("MISMATCH cycle=%0d cell=%0d expected=%0d actual=%b",
                                 cycle, k, (cycle == k), dut.g_stage[k].u_delay.q);
                    end
                end
            end
        end
    endgenerate

    initial begin
        clk = 1'b0;
        rst = 1'b1;
        inject = 1'b0;
        cycle = -1;
        errors = 0;

        repeat (2) @(negedge clk);
        rst = 1'b0;
        inject = 1'b1;
        @(negedge clk);
        inject = 1'b0;
        repeat (N + 4) @(negedge clk);
        #3;

        if (errors == 0) begin
            $display("TEST_COMPLETE N=%0d errors=0", N);
            $finish;
        end else begin
            $fatal(1, "TEST_FAIL N=%0d errors=%0d", N, errors);
        end
    end
endmodule
