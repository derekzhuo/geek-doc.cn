`timescale 1ns/1ps

// Parameterized testbench for VCD dump-window strategies.
// plusargs:
//   MODE=full|fixed|trigger   VCD dumping strategy
//   VCD=<path>                output VCD path
//   TOTAL=<cycles>            total simulation cycles
//   FAIL=<cycle>              fault injection cycle
//   TRIG=<cycle>              trigger cycle (trigger mode)
//   WINDOW=<cycles>           half-open dump window length in cycles
module tb_window;
    reg clk = 0;
    reg rst_n = 0;
    reg enable = 1;
    reg inject_fault = 0;
    wire [15:0] count;
    wire err_flag;
    reg fail_detected = 0;

    integer total_cycles = 3000;
    integer fail_cycle = 2000;
    integer trig_cycle = 1900;
    integer window = 200;
    integer cycle = 0;
    reg [127:0] mode = "full";
    reg [511:0] vcd_path = "wave.vcd";
    integer window_open = 0;

    counter_dut dut (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .inject_fault(inject_fault),
        .count(count),
        .err_flag(err_flag)
    );

    always #5 clk = ~clk;

    initial begin
        if ($value$plusargs("MODE=%s", mode)) ;
        if ($value$plusargs("VCD=%s", vcd_path)) ;
        if ($value$plusargs("TOTAL=%d", total_cycles)) ;
        if ($value$plusargs("FAIL=%d", fail_cycle)) ;
        if ($value$plusargs("TRIG=%d", trig_cycle)) ;
        if ($value$plusargs("WINDOW=%d", window)) ;

        $dumpfile(vcd_path);
        // Dump the DUT hierarchy and only the TB signals needed for localization.
        // The mode/vcd_path string regs are plumbing, not design state, and would
        // also make the VCD content depend on the host-side output path.
        $dumpvars(0, dut);
        $dumpvars(0, clk, rst_n, enable, inject_fault, cycle, fail_detected, window_open);
        if (mode != "full") $dumpoff;

        $display("INFO mode=%0s total=%0d fail=%0d trig=%0d window=%0d",
                 mode, total_cycles, fail_cycle, trig_cycle, window);

        rst_n = 0;
        repeat (2) @(posedge clk);
        rst_n = 1;
    end

    always @(posedge clk) begin
        if (rst_n) begin
            cycle <= cycle + 1;
            inject_fault <= (cycle == fail_cycle);

            if (mode == "fixed") begin
                if (!window_open && cycle == fail_cycle - window) begin
                    $dumpon;
                    window_open = 1;
                    $display("INFO dumpon fixed cycle=%0d", cycle);
                end
                if (window_open && cycle == fail_cycle + window) begin
                    $dumpoff;
                    window_open = 0;
                    $display("INFO dumpoff fixed cycle=%0d", cycle);
                end
            end else if (mode != "full") begin
                // trigger-on/early/late modes use event-triggered dump gating.
                if (!window_open && cycle == trig_cycle) begin
                    $dumpon;
                    window_open = 1;
                    $display("INFO dumpon trigger cycle=%0d", cycle);
                end
                if (window_open && cycle == trig_cycle + window) begin
                    $dumpoff;
                    window_open = 0;
                    $display("INFO dumpoff trigger cycle=%0d", cycle);
                end
            end

            if (cycle >= 2 && cycle <= total_cycles) begin
                if (err_flag === 1'b1 && !fail_detected) begin
                    fail_detected = 1;
                    $display("MARK failure_localized cycle=%0d count=%0d", cycle, count);
                end
            end

            if (cycle == total_cycles) begin
                $display("MARK fail_detected=%0d final_count=%0d", fail_detected, count);
                $finish;
            end
        end
    end
endmodule
