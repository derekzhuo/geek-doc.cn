`timescale 1ns/1ps

// Negative control: the source withdraws VALID and changes DATA before READY.
// The receiver never samples beat A. Beat B is transferred later, so the log
// demonstrates both the stability violation and the resulting lost beat.
module tb_valid_drop_negative;

    reg clk;
    reg resetn;

    reg        source_valid;
    reg [31:0] source_data;
    reg        receiver_ready;

    integer transfers = 0;
    integer stability_violations = 0;
    reg [31:0] received_data = 32'd0;

    reg        valid_q = 0;
    reg        ready_q = 0;
    reg [31:0] data_q = 0;

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (resetn) begin
            if (valid_q && !ready_q &&
                (!source_valid || source_data !== data_q)) begin
                stability_violations = stability_violations + 1;
                $display("NEGATIVE_DETECT t=%0t VALID/DATA changed before READY", $time);
            end

            if (source_valid && receiver_ready) begin
                transfers = transfers + 1;
                received_data = source_data;
                $display("NEGATIVE_XFER   t=%0t data=0x%08x", $time, source_data);
            end
        end

        valid_q <= source_valid;
        ready_q <= receiver_ready;
        data_q  <= source_data;
    end

    initial begin
        clk = 0;
        resetn = 0;
        source_valid = 0;
        source_data = 0;
        receiver_ready = 0;

        repeat (4) @(negedge clk);
        resetn = 1;

        @(negedge clk);
        source_valid = 1;
        source_data = 32'h0000_00a0;
        repeat (2) @(negedge clk);
        $display("NEGATIVE_STEP   A valid=1 ready=0 for two cycles");

        @(negedge clk);
        source_valid = 0;
        source_data = 32'hxxxx_xxxx;
        $display("NEGATIVE_STEP   A withdrawn without handshake");

        repeat (2) @(negedge clk);
        source_valid = 1;
        source_data = 32'h0000_00b0;
        receiver_ready = 1;
        @(negedge clk);
        receiver_ready = 0;
        @(negedge clk);

        $display("NEGATIVE_RESULT transfers=%0d received=0x%08x violations=%0d",
                 transfers, received_data, stability_violations);

        if (transfers == 1 && received_data == 32'h0000_00b0 &&
            stability_violations == 1) begin
            $display("TB_NEGATIVE_RESULT: PASS expected loss reproduced; A was never transferred");
            $finish;
        end

        $display("TB_NEGATIVE_RESULT: FAIL unexpected observation");
        $fatal(1);
    end

    initial begin
        #5000;
        $display("TB_NEGATIVE_RESULT: FAIL timeout");
        $fatal(1);
    end

endmodule
