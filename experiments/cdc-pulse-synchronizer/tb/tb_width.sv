`timescale 1ns/1ps

module tb_width;
    parameter integer B_PERIOD_NS = 40;

    logic clk_a = 1'b0;
    logic clk_b = 1'b0;
    logic rst_n = 1'b0;
    logic pulse_a = 1'b0;

    wire [6:1] level_a;
    wire [6:1] level_b;
    wire [6:1] event_b;
    integer rx_count [1:6];
    integer phase_ns = 1;
    integer h;

    always #5 clk_a = ~clk_a;

    initial begin
        if (!$value$plusargs("PHASE_NS=%d", phase_ns))
            phase_ns = 1;
        #phase_ns;
        forever #(B_PERIOD_NS / 2) clk_b = ~clk_b;
    end

    genvar hold;
    generate
        for (hold = 1; hold <= 6; hold = hold + 1) begin : g_width
            pulse_stretch_sync #(.HOLD_CYCLES(hold)) u_stretch (
                .clk_a   (clk_a),
                .rst_n   (rst_n),
                .pulse_a (pulse_a),
                .clk_b   (clk_b),
                .level_a (level_a[hold]),
                .level_b (level_b[hold]),
                .event_b (event_b[hold])
            );
        end
    endgenerate

    always @(negedge clk_b) begin
        if (rst_n) begin
            for (h = 1; h <= 6; h = h + 1) begin
                if (event_b[h])
                    rx_count[h] = rx_count[h] + 1;
            end
        end
    end

    initial begin
        for (h = 1; h <= 6; h = h + 1)
            rx_count[h] = 0;

        repeat (5) @(negedge clk_a);
        rst_n = 1'b1;
        repeat (4) @(negedge clk_a);

        // One source-synchronous pulse at the same A-domain position in
        // every run; only the B-clock phase changes.
        @(negedge clk_a);
        pulse_a = 1'b1;
        @(negedge clk_a);
        pulse_a = 1'b0;

        repeat (12) @(negedge clk_b);

        for (h = 1; h <= 6; h = h + 1) begin
            $display("WIDTH_RESULT b_period_ns=%0d phase_ns=%0d hold_cycles=%0d hold_ns=%0d rx=%0d",
                     B_PERIOD_NS, phase_ns, h, h * 10, rx_count[h]);
        end
        $finish;
    end
endmodule
