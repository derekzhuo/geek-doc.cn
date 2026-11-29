`timescale 1ns/1ps
module tb_sync;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg en = 1'b0;
    reg async_in = 1'b0;
    wire sync_out;
    reg ref1 = 1'b0;
    reg ref2 = 1'b0;
    integer errors = 0;
    integer checks = 0;
    integer sample = 0;
    reg [1023:0] vcd_path;

    sync_dut dut (
        .clk(clk), .rst_n(rst_n), .en(en),
        .async_in(async_in), .sync_out(sync_out)
    );

    always #5 clk = ~clk;
    always @(negedge clk) begin
        if (!rst_n) en <= 1'b0;
        else en <= ~en;
    end

`ifdef ENABLE_MODEL
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ref1 <= 1'b0;
            ref2 <= 1'b0;
        end else if (en) begin
            ref1 <= async_in;
            ref2 <= ref1;
        end
    end
`else
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ref1 <= 1'b0;
            ref2 <= 1'b0;
        end else begin
            ref1 <= async_in;
            ref2 <= ref1;
        end
    end
`endif

    task drive;
        input value;
        begin
            #2 async_in = value;
        end
    endtask

    initial begin
        if ($value$plusargs("VCD=%s", vcd_path))
            $dumpfile(vcd_path);
        $dumpvars(0, tb_sync);

        repeat (2) @(posedge clk);
        #1 rst_n = 1'b1;

        // Changes are deliberately away from clk edges. Both short and long
        // levels are included; all variants receive this exact same sequence.
        drive(1'b1);
        drive(1'b0);
        drive(1'b1);
        repeat (3) @(negedge clk);
        drive(1'b0);
        drive(1'b1);
        drive(1'b0);
        repeat (2) @(negedge clk);
        drive(1'b1);
        repeat (4) @(negedge clk);
        drive(1'b0);
        drive(1'b1);
        drive(1'b0);
        repeat (5) @(negedge clk);

        if (errors == 0)
            $display("TEST_PASS checks=%0d errors=0", checks);
        else begin
            $display("TEST_FAIL checks=%0d errors=%0d", checks, errors);
            $fatal(1, "synchronizer output differs from independent model");
        end
        $finish;
    end

    always @(posedge clk) begin
        #1;
        if (rst_n) begin
            sample = sample + 1;
            checks = checks + 1;
            if (sync_out !== ref2) begin
                errors = errors + 1;
                $display("CHECK_FAIL sample=%0d time=%0t async=%b en=%b expected=%b actual=%b",
                         sample, $time, async_in, en, ref2, sync_out);
            end else begin
                $display("CHECK_PASS sample=%0d time=%0t async=%b en=%b value=%b",
                         sample, $time, async_in, en, sync_out);
            end
        end
    end
endmodule
