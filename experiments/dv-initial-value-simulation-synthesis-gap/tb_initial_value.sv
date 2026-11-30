`timescale 1ns/1ps

module tb_initial_value;
    logic clk = 1'b0;
    logic d = 1'b0;
    logic rst_n = 1'b0;
    logic initial_q;
    logic reset_q;
    string run_id;

    initial_value u_initial (
        .clk(clk),
        .d(d),
        .q(initial_q)
    );

    reset_value u_reset (
        .clk(clk),
        .rst_n(rst_n),
        .d(d),
        .q(reset_q)
    );

    always #5 clk = ~clk;

    task automatic observe;
        $display("TRACE run=%s time=%0.0f initial_q=%b reset_q=%b",
                 run_id, $realtime, initial_q, reset_q);
    endtask

    initial begin
        if (!$value$plusargs("RUN_ID=%s", run_id)) begin
            $display("TRACE_ERROR missing_run_id");
            $finish(2);
        end

        #0;
        observe();
        #1;
        observe();

        @(posedge clk);
        #1;
        observe();

        d = 1'b1;
        rst_n = 1'b1;
        @(posedge clk);
        #1;
        observe();

        d = 1'b0;
        @(posedge clk);
        #1;
        observe();
        $finish;
    end
endmodule
