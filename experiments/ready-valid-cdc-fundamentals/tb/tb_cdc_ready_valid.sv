`timescale 1ns/1ps

module tb_cdc_ready_valid;
    reg clk_a = 1'b0;
    reg clk_b = 1'b1; // Opposite initial level gives a deterministic phase.
    reg rst_n = 1'b0;

    always #5 clk_a = ~clk_a;  // 10 ns period.
    always #6.5 clk_b = ~clk_b; // 13 ns period, coprime with 10 ns.

    // Unsafe path: one source-cycle valid pulse, no holding or feedback.
    reg        raw_valid = 1'b0;
    reg  [7:0] raw_data  = 8'd0;

    // Safe path: level request, two-flop synchronization, held data and ack.
    reg        safe_send = 1'b0;
    reg  [7:0] safe_send_data = 8'd0;
    wire       safe_valid;
    wire [7:0] safe_data;
    wire       safe_done;
    wire       safe_ack_sync;
    wire       safe_ack_b;
    wire       safe_rx_valid;
    wire [7:0] safe_rx_data;
    wire       safe_req_sync;

    integer unsafe_direct_count = 0;
    integer unsafe_sync_count = 0;
    integer unsafe_errors = 0;
    integer safe_rx_count = 0;
    integer safe_done_count = 0;
    integer safe_errors = 0;
    integer safe_duplicates = 0;
    integer safe_hold_checks = 0;

    reg [3:0] unsafe_mask = 4'b0000;
    reg [3:0] safe_seen = 4'b0000;

    reg        previous_wait = 1'b0;
    reg  [7:0] previous_data = 8'd0;

    reg [7:0] unsafe_expected [0:2];
    reg [7:0] safe_expected [0:3];

    wire unsafe_valid_sync;

    cdc_sync2 unsafe_sync (
        .clk(clk_b),
        .rst_n(rst_n),
        .d(raw_valid),
        .q(unsafe_valid_sync)
    );

    reg unsafe_sync_previous = 1'b0;

    safe_req_ack_tx dut_safe_tx (
        .clk_a(clk_a),
        .rst_n(rst_n),
        .send(safe_send),
        .send_data(safe_send_data),
        .valid_a(safe_valid),
        .data_a(safe_data),
        .done(safe_done),
        .ack_b(safe_ack_b),
        .ack_sync(safe_ack_sync)
    );

    safe_req_ack_rx dut_safe_rx (
        .clk_b(clk_b),
        .rst_n(rst_n),
        .valid_a(safe_valid),
        .data_a(safe_data),
        .ack_b(safe_ack_b),
        .rx_valid(safe_rx_valid),
        .rx_data(safe_rx_data),
        .req_sync(safe_req_sync)
    );

    initial begin
        unsafe_expected[0] = 8'ha1;
        unsafe_expected[1] = 8'ha2;
        unsafe_expected[2] = 8'ha3;
        safe_expected[0]   = 8'ha1;
        safe_expected[1]   = 8'ha2;
        safe_expected[2]   = 8'ha3;
        safe_expected[3]   = 8'ha4;

        $dumpfile("build/waves.vcd");
        $dumpvars(0, tb_cdc_ready_valid);

        // Create an explicit falling edge so asynchronous reset runs at time 0.
        rst_n = 1'b1;
        #1 rst_n = 1'b0;
        #2 rst_n = 1'b1;

        wait (rst_n === 1'b1);

        fork
            begin : unsafe_sequence
                @(negedge clk_a);
                narrow_send(8'ha1); // High 10-20 ns, sampled at 13 ns.
                repeat (8) @(negedge clk_a);
                narrow_send(8'ha2); // High 100-110 ns, sampled at 104 ns.
                repeat (8) @(negedge clk_a);
                narrow_send(8'ha3); // High 190-200 ns, sampled at 195 ns.
                repeat (10) @(negedge clk_a);
                narrow_send(8'ha4); // High 300-310 ns, between 299 and 312 ns.
            end

            begin : safe_sequence
                safe_send_item(8'ha1);
                safe_send_item(8'ha2);
                safe_send_item(8'ha3);
                safe_send_item(8'ha4);
            end
        join

        // Let the final synchronized edge event and acknowledgment settle.
        repeat (20) @(posedge clk_b);

        $display("UNSAFE_SUMMARY sent=4 direct_rx=%0d sync_events=%0d lost=%0d mask=%04b errors=%0d",
                 unsafe_direct_count, unsafe_sync_count,
                 4 - unsafe_direct_count, unsafe_mask, unsafe_errors);
        $display("SAFE_SUMMARY sent=4 source_done=%0d rx=%0d data_errors=%0d duplicates=%0d hold_checks=%0d",
                 safe_done_count, safe_rx_count, safe_errors,
                 safe_duplicates, safe_hold_checks);

        if (unsafe_direct_count != 3 ||
            unsafe_sync_count != 3 ||
            unsafe_mask != 4'b0111 ||
            unsafe_errors != 0) begin
            $display("TEST_RESULT: FAIL unsafe counterexample did not match the deterministic schedule");
            $fatal(1);
        end

        if (safe_done_count != 4 ||
            safe_rx_count != 4 ||
            safe_errors != 0 ||
            safe_duplicates != 0) begin
            $display("TEST_RESULT: FAIL safe transfer lost, duplicated or corrupted an item");
            $fatal(1);
        end

        $display("TEST_RESULT: PASS one narrow pulse lost; four held transfers all received exactly once");
        $finish;
    end

    initial begin
        #10000;
        $display("TEST_RESULT: FAIL timeout");
        $fatal(1);
    end

    task automatic narrow_send(input [7:0] value);
        begin
            // The caller aligns entry to an A-domain falling edge.
            raw_data  = value;
            raw_valid = 1'b1;
            @(negedge clk_a);
            raw_valid = 1'b0;
        end
    endtask

    task automatic safe_send_item(input [7:0] value);
        begin
            @(negedge clk_a);
            safe_send_data = value;
            safe_send      = 1'b1;
            @(negedge clk_a);
            safe_send      = 1'b0;
            wait (safe_done === 1'b1);
            @(negedge clk_a);
        end
    endtask

    // Direct receiver: each B clock samples the unqualified source pulse.
    always @(posedge clk_b) begin
        if (rst_n) begin
            if (raw_valid) begin
                $display("UNSAFE_DIRECT_RX t=%0t data=0x%02x index=%0d",
                         $time, raw_data, unsafe_direct_count);

                if (unsafe_direct_count < 3) begin
                    if (raw_data !== unsafe_expected[unsafe_direct_count]) begin
                        unsafe_errors = unsafe_errors + 1;
                    end
                end else begin
                    unsafe_errors = unsafe_errors + 1;
                end

                case (raw_data)
                    8'ha1: unsafe_mask[0] = 1'b1;
                    8'ha2: unsafe_mask[1] = 1'b1;
                    8'ha3: unsafe_mask[2] = 1'b1;
                    8'ha4: unsafe_mask[3] = 1'b1;
                    default: unsafe_errors = unsafe_errors + 1;
                endcase

                unsafe_direct_count = unsafe_direct_count + 1;
            end

            if (unsafe_valid_sync && !unsafe_sync_previous) begin
                unsafe_sync_count = unsafe_sync_count + 1;
            end
            unsafe_sync_previous <= unsafe_valid_sync;
        end else begin
            unsafe_sync_previous <= 1'b0;
        end
    end

    // Independent scoreboard for the safe channel.
    always @(posedge clk_b) begin
        if (rst_n && safe_rx_valid) begin
            $display("SAFE_RX t=%0t data=0x%02x index=%0d",
                     $time, safe_rx_data, safe_rx_count);

            if (safe_rx_count < 4) begin
                if (safe_rx_data !== safe_expected[safe_rx_count]) begin
                    safe_errors = safe_errors + 1;
                end
            end else begin
                safe_errors = safe_errors + 1;
            end

            case (safe_rx_data)
                8'ha1: begin
                    if (safe_seen[0]) safe_duplicates = safe_duplicates + 1;
                    safe_seen[0] = 1'b1;
                end
                8'ha2: begin
                    if (safe_seen[1]) safe_duplicates = safe_duplicates + 1;
                    safe_seen[1] = 1'b1;
                end
                8'ha3: begin
                    if (safe_seen[2]) safe_duplicates = safe_duplicates + 1;
                    safe_seen[2] = 1'b1;
                end
                8'ha4: begin
                    if (safe_seen[3]) safe_duplicates = safe_duplicates + 1;
                    safe_seen[3] = 1'b1;
                end
                default: safe_errors = safe_errors + 1;
            endcase

            safe_rx_count = safe_rx_count + 1;
        end
    end

    always @(posedge clk_a) begin
        if (rst_n) begin
            if (safe_done) begin
                safe_done_count = safe_done_count + 1;
            end

            if (previous_wait) begin
                if (!safe_valid || safe_data !== previous_data) begin
                    safe_errors = safe_errors + 1;
                    $display("SAFE_HOLD_VIOLATION t=%0t", $time);
                end
                safe_hold_checks = safe_hold_checks + 1;
            end

            previous_wait = safe_valid && !safe_ack_sync;
            previous_data = safe_data;
        end else begin
            previous_wait = 1'b0;
            previous_data = 8'd0;
        end
    end
endmodule
