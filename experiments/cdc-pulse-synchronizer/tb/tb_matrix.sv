`timescale 1ns/1ps

module tb_matrix;
    parameter integer B_PERIOD_NS = 20;

    logic clk_a = 1'b0;
    logic clk_b = 1'b0;
    logic rst_n = 1'b0;
    logic pulse_a = 1'b0;

    wire raw_level_b;
    wire raw_event_b;
    wire toggle_a;
    wire toggle_level_b;
    wire toggle_event_b;

    integer gap_cycles = 2;
    integer n_pulses = 8;
    integer current_index = 0;
    integer direct_rx = 0;
    integer raw_sync_rx = 0;
    integer toggle_rx = 0;
    integer raw_width_errors = 0;
    integer toggle_width_errors = 0;
    integer raw_event_previous = 0;
    integer toggle_event_previous = 0;

    initial $timeformat(-9, 0, " ns", 10);

    always #5 clk_a = ~clk_a;

    initial begin
        #3;
        forever #(B_PERIOD_NS / 2) clk_b = ~clk_b;
    end

    raw_pulse_sync u_raw (
        .clk_b     (clk_b),
        .rst_n     (rst_n),
        .raw_a     (pulse_a),
        .level_b   (raw_level_b),
        .event_b   (raw_event_b)
    );

    toggle_pulse_sync u_toggle (
        .clk_a     (clk_a),
        .rst_n     (rst_n),
        .pulse_a   (pulse_a),
        .clk_b     (clk_b),
        .toggle_a  (toggle_a),
        .level_b   (toggle_level_b),
        .event_b   (toggle_event_b)
    );

    // B is slower than the 10 ns source pulse, so one high pulse can only
    // be sampled once. The index identifies the source pulse at that edge.
    always @(posedge clk_b) begin
        if (rst_n && pulse_a) begin
            direct_rx = direct_rx + 1;
            $display("DIRECT_RX b_period=%0d gap_ns=%0d index=%0d time=%0t",
                     B_PERIOD_NS, gap_cycles * 10, current_index, $time);
        end
    end

    always @(posedge clk_a) begin
        if (rst_n && pulse_a)
            $display("SRC_EVENT b_period=%0d gap_ns=%0d index=%0d time=%0t",
                     B_PERIOD_NS, gap_cycles * 10, current_index, $time);
    end

    always @(negedge clk_b) begin
        if (rst_n) begin
            if (raw_event_b) begin
                raw_sync_rx = raw_sync_rx + 1;
                if (raw_event_previous)
                    raw_width_errors = raw_width_errors + 1;
            end
            if (toggle_event_b) begin
                toggle_rx = toggle_rx + 1;
                if (toggle_event_previous)
                    toggle_width_errors = toggle_width_errors + 1;
            end
            raw_event_previous = raw_event_b;
            toggle_event_previous = toggle_event_b;
        end
    end

    task send_burst;
        integer i;
        integer j;
        begin
            @(negedge clk_a);
            for (i = 1; i <= n_pulses; i = i + 1) begin
                current_index = i;
                pulse_a = 1'b1;
                @(negedge clk_a);
                pulse_a = 1'b0;
                if (i < n_pulses) begin
                    for (j = 1; j < gap_cycles; j = j + 1)
                        @(negedge clk_a);
                end
            end
        end
    endtask

    initial begin
        if (!$value$plusargs("GAP_A_CYCLES=%d", gap_cycles))
            gap_cycles = 2;
        if (!$value$plusargs("N_PULSES=%d", n_pulses))
            n_pulses = 8;

        repeat (5) @(negedge clk_a);
        rst_n = 1'b1;
        repeat (4) @(negedge clk_a);

        send_burst;
        repeat (16) @(negedge clk_b);

        $display("MATRIX_SUMMARY b_period_ns=%0d gap_ns=%0d sent=%0d direct=%0d raw_sync=%0d toggle=%0d raw_width_errors=%0d toggle_width_errors=%0d",
                 B_PERIOD_NS, gap_cycles * 10, n_pulses, direct_rx,
                 raw_sync_rx, toggle_rx, raw_width_errors,
                 toggle_width_errors);
        $finish;
    end
endmodule
