`timescale 1ns/1ps
module tb_activity #(
    parameter bit USE_GATED = 1'b0
);
    localparam int CYCLES = 32;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic en = 1'b0;
    logic [3:0] d = 4'b0000;
    logic [3:0] q;
    logic [3:0] inv;
    string variant;
    string csv_path;

    integer unsigned clk_toggles = 0;
    integer unsigned gclk_toggles = 0;
    integer unsigned d_toggles [0:3];
    integer unsigned q_toggles [0:3];
    integer unsigned inv_toggles [0:3];
    integer unsigned expected_d [0:3];
    integer unsigned expected_q [0:3];
    logic [3:0] ref_d = 4'b0000;
    logic [3:0] ref_q = 4'b0000;
    integer unsigned expected_gclk = 0;
    integer unsigned active_cycles = 0;
    integer unsigned behavior_errors = 0;
    integer unsigned count_errors = 0;
    integer fd;
    integer i;

    import "DPI-C" function void sim_exit(input int code);

    activity_dut #(.GATED(USE_GATED)) dut (
        .clk(clk), .rst_n(rst_n), .en(en), .d(d), .q(q), .inv(inv)
    );

    always #5 clk = ~clk;

    always @(clk) if ($time > 0) clk_toggles = clk_toggles + 1;
    always @(dut.gclk) if ($time > 0) gclk_toggles = gclk_toggles + 1;
    always @(d[0]) if ($time > 0) d_toggles[0] = d_toggles[0] + 1;
    always @(d[1]) if ($time > 0) d_toggles[1] = d_toggles[1] + 1;
    always @(d[2]) if ($time > 0) d_toggles[2] = d_toggles[2] + 1;
    always @(d[3]) if ($time > 0) d_toggles[3] = d_toggles[3] + 1;
    always @(q[0]) if ($time > 0) q_toggles[0] = q_toggles[0] + 1;
    always @(q[1]) if ($time > 0) q_toggles[1] = q_toggles[1] + 1;
    always @(q[2]) if ($time > 0) q_toggles[2] = q_toggles[2] + 1;
    always @(q[3]) if ($time > 0) q_toggles[3] = q_toggles[3] + 1;
    always @(inv[0]) if ($time > 0) inv_toggles[0] = inv_toggles[0] + 1;
    always @(inv[1]) if ($time > 0) inv_toggles[1] = inv_toggles[1] + 1;
    always @(inv[2]) if ($time > 0) inv_toggles[2] = inv_toggles[2] + 1;
    always @(inv[3]) if ($time > 0) inv_toggles[3] = inv_toggles[3] + 1;

    task automatic drive_input(input logic [3:0] new_d, input logic new_en);
        logic [3:0] changed;
        begin
            changed = ref_d ^ new_d;
            for (int b = 0; b < 4; b = b + 1)
                if (changed[b]) expected_d[b] = expected_d[b] + 1;
            ref_d = new_d;
            d = new_d;
            en = new_en;
        end
    endtask

    task automatic advance_reference;
        logic [3:0] changed;
        begin
            if (en) begin
                changed = ref_q ^ d;
                for (int b = 0; b < 4; b = b + 1)
                    if (changed[b]) expected_q[b] = expected_q[b] + 1;
                ref_q = d;
                active_cycles = active_cycles + 1;
            end
        end
    endtask

    task automatic check_behavior(input string phase, input int cycle);
        begin
            if ((q !== ref_q) || (inv !== ~ref_q)) begin
                behavior_errors = behavior_errors + 1;
                $display("BEHAVIOR_FAIL variant=%s cycle=%0d phase=%s expected_q=%b actual_q=%b expected_inv=%b actual_inv=%b",
                         variant, cycle, phase, ref_q, q, ~ref_q, inv);
            end else begin
                $display("BEHAVIOR_PASS variant=%s cycle=%0d phase=%s q=%b", variant, cycle, phase, q);
            end
        end
    endtask

    task automatic check_count(input string node, input integer unsigned actual,
                               input integer unsigned expected);
        begin
            if (actual != expected) begin
                count_errors = count_errors + 1;
                $display("COUNT_FAIL variant=%s node=%s expected=%0d actual=%0d", variant, node, expected, actual);
            end else begin
                $display("COUNT_PASS variant=%s node=%s expected=%0d actual=%0d", variant, node, expected, actual);
            end
        end
    endtask

    task automatic write_row(input string node, input string category,
                             input integer unsigned value);
        begin
            $fdisplay(fd, "%s,%s,%s,%0d", variant, node, category, value);
        end
    endtask

    initial begin
        variant = USE_GATED ? "gated" : "ce";
        for (i = 0; i < 4; i = i + 1) begin
            d_toggles[i] = 0;
            q_toggles[i] = 0;
            inv_toggles[i] = 0;
            expected_d[i] = 0;
            expected_q[i] = 0;
        end
        if (!$value$plusargs("CSV=%s", csv_path)) begin
            $fatal(1, "missing +CSV=<path>");
        end

        #2 rst_n = 1'b1;
        for (int cycle = 0; cycle < CYCLES; cycle = cycle + 1) begin
            if (cycle > 0) @(negedge clk);
            drive_input(((cycle * 7) ^ (cycle >> 1) ^ 3) & 15, (cycle % 4) != 0);
            @(posedge clk);
            advance_reference();
            #1 check_behavior("sample", cycle);
            if ((cycle == 4) || (cycle == 8) || (cycle == 12)) begin
                #1 en = 1'b1;
                #1 check_behavior("post_enable", cycle);
            end
        end

        @(negedge clk);
        #1;
        expected_gclk = USE_GATED ? (active_cycles * 2) : (CYCLES * 2);
        check_count("clk", clk_toggles, CYCLES * 2);
        check_count("gclk", gclk_toggles, expected_gclk);
        for (i = 0; i < 4; i = i + 1) begin
            check_count($sformatf("d%0d", i), d_toggles[i], expected_d[i]);
            check_count($sformatf("q%0d", i), q_toggles[i], expected_q[i]);
            check_count($sformatf("inv%0d", i), inv_toggles[i], expected_q[i]);
        end

        fd = $fopen(csv_path, "w");
        if (fd == 0) $fatal(1, "cannot open CSV %s", csv_path);
        $fdisplay(fd, "variant,node,category,toggles");
        write_row("clk", "clock", clk_toggles);
        write_row("gclk", "clock", gclk_toggles);
        for (i = 0; i < 4; i = i + 1) write_row($sformatf("d%0d", i), "input", d_toggles[i]);
        for (i = 0; i < 4; i = i + 1) write_row($sformatf("q%0d", i), "state", q_toggles[i]);
        for (i = 0; i < 4; i = i + 1) write_row($sformatf("inv%0d", i), "internal", inv_toggles[i]);
        $fclose(fd);

        if ((behavior_errors == 0) && (count_errors == 0)) begin
            $display("TEST_PASS variant=%s cycles=%0d active_cycles=%0d behavior_errors=0 count_errors=0",
                     variant, CYCLES, active_cycles);
            $finish;
        end else begin
            $display("TEST_FAIL variant=%s cycles=%0d active_cycles=%0d behavior_errors=%0d count_errors=%0d",
                     variant, CYCLES, active_cycles, behavior_errors, count_errors);
            sim_exit(1);
        end
    end
endmodule
