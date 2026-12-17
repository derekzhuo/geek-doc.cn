`timescale 1ns/1ps

module tb_handshake;
    localparam integer B_PERIOD_NS = 40;

    logic clk_a = 1'b0;
    logic clk_b = 1'b0;
    logic rst_n = 1'b0;
    logic pulse_a = 1'b0;

    wire req_a;
    wire ack_sync_a;
    wire busy_a;
    wire waiting_a;
    wire accept_a;
    wire reject_a;
    wire rx_event_b;

    integer accepted = 0;
    integer rejected = 0;
    integer received = 0;
    integer hold_checks = 0;
    integer hold_violations = 0;
    integer rx_previous = 0;
    integer rx_width_errors = 0;

    always #5 clk_a = ~clk_a;

    initial begin
        #3;
        forever #20 clk_b = ~clk_b;
    end

    req_ack_pulse_sync u_dut (
        .clk_a       (clk_a),
        .rst_n       (rst_n),
        .pulse_a     (pulse_a),
        .clk_b       (clk_b),
        .req_a       (req_a),
        .ack_sync_a  (ack_sync_a),
        .busy_a      (busy_a),
        .waiting_a   (waiting_a),
        .accept_a    (accept_a),
        .reject_a    (reject_a),
        .rx_event_b  (rx_event_b)
    );

    always @(negedge clk_a) begin
        if (rst_n) begin
            if (accept_a)
                accepted = accepted + 1;
            if (reject_a)
                rejected = rejected + 1;
            if (waiting_a && !ack_sync_a) begin
                hold_checks = hold_checks + 1;
                if (!req_a)
                    hold_violations = hold_violations + 1;
            end
        end
    end

    always @(negedge clk_b) begin
        if (rst_n) begin
            if (rx_event_b) begin
                received = received + 1;
                if (rx_previous)
                    rx_width_errors = rx_width_errors + 1;
            end
            rx_previous = rx_event_b;
        end
    end

    task pulse_once;
        begin
            @(negedge clk_a);
            pulse_a = 1'b1;
            @(negedge clk_a);
            pulse_a = 1'b0;
        end
    endtask

    task wait_idle;
        begin
            while (busy_a)
                @(negedge clk_a);
        end
    endtask

    initial begin
        repeat (5) @(negedge clk_a);
        rst_n = 1'b1;
        repeat (4) @(negedge clk_a);

        // First pulse opens a transaction. The second arrives before the
        // synchronized acknowledgement and must be rejected, not queued.
        pulse_once;
        if (!busy_a || ack_sync_a) begin
            $display("HANDSHAKE_SEQUENCE_ERROR first request not pending");
            $finish(1);
        end
        pulse_once;

        wait_idle;
        pulse_once;
        wait_idle;
        pulse_once;
        wait_idle;

        repeat (12) @(negedge clk_b);
        $display("HANDSHAKE_SUMMARY sent_attempts=4 accepted=%0d rejected=%0d rx=%0d hold_checks=%0d hold_violations=%0d rx_width_errors=%0d",
                 accepted, rejected, received, hold_checks,
                 hold_violations, rx_width_errors);

        if (accepted != 3 || rejected != 1 || received != 3 ||
            hold_violations != 0 || rx_width_errors != 0 ||
            hold_checks == 0)
            $finish(1);

        $finish;
    end
endmodule
