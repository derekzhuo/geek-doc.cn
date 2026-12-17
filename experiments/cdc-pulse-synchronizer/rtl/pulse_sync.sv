`timescale 1ns/1ps

// Ideal digital CDC models: no metastability or timing-delay model.

module sync_2ff (
    input  logic clk_b,
    input  logic rst_n,
    input  logic d,
    output logic q
);
    logic meta_b;

    always @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) begin
            meta_b <= 1'b0;
            q      <= 1'b0;
        end else begin
            meta_b <= d;
            q      <= meta_b;
        end
    end
endmodule

module rising_edge_event (
    input  logic clk_b,
    input  logic rst_n,
    input  logic level_b,
    output logic event_b
);
    logic previous_b;

    always @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) begin
            previous_b <= 1'b0;
            event_b    <= 1'b0;
        end else begin
            previous_b <= level_b;
            event_b    <= level_b & ~previous_b;
        end
    end
endmodule

module both_edge_event (
    input  logic clk_b,
    input  logic rst_n,
    input  logic level_b,
    output logic event_b
);
    logic previous_b;

    always @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) begin
            previous_b <= 1'b0;
            event_b    <= 1'b0;
        end else begin
            previous_b <= level_b;
            event_b    <= level_b ^ previous_b;
        end
    end
endmodule

module raw_pulse_sync (
    input  logic clk_b,
    input  logic rst_n,
    input  logic raw_a,
    output logic level_b,
    output logic event_b
);
    sync_2ff u_sync (
        .clk_b (clk_b),
        .rst_n (rst_n),
        .d     (raw_a),
        .q     (level_b)
    );

    rising_edge_event u_edge (
        .clk_b   (clk_b),
        .rst_n   (rst_n),
        .level_b (level_b),
        .event_b (event_b)
    );
endmodule

module toggle_pulse_sync (
    input  logic clk_a,
    input  logic rst_n,
    input  logic pulse_a,
    input  logic clk_b,
    output logic toggle_a,
    output logic level_b,
    output logic event_b
);
    always @(posedge clk_a or negedge rst_n) begin
        if (!rst_n)
            toggle_a <= 1'b0;
        else if (pulse_a)
            toggle_a <= ~toggle_a;
    end

    sync_2ff u_sync (
        .clk_b (clk_b),
        .rst_n (rst_n),
        .d     (toggle_a),
        .q     (level_b)
    );

    both_edge_event u_edge (
        .clk_b   (clk_b),
        .rst_n   (rst_n),
        .level_b (level_b),
        .event_b (event_b)
    );
endmodule

module pulse_stretch_sync #(
    parameter integer HOLD_CYCLES = 5
) (
    input  logic clk_a,
    input  logic rst_n,
    input  logic pulse_a,
    input  logic clk_b,
    output logic level_a,
    output logic level_b,
    output logic event_b
);
    logic busy_a;
    integer hold_count;

    always @(posedge clk_a or negedge rst_n) begin
        if (!rst_n) begin
            busy_a     <= 1'b0;
            level_a    <= 1'b0;
            hold_count <= 0;
        end else if (!busy_a) begin
            if (pulse_a) begin
                busy_a     <= 1'b1;
                level_a    <= 1'b1;
                hold_count <= 0;
            end
        end else if (hold_count == HOLD_CYCLES - 1) begin
            busy_a  <= 1'b0;
            level_a <= 1'b0;
        end else begin
            hold_count <= hold_count + 1;
        end
    end

    sync_2ff u_sync (
        .clk_b (clk_b),
        .rst_n (rst_n),
        .d     (level_a),
        .q     (level_b)
    );

    rising_edge_event u_edge (
        .clk_b   (clk_b),
        .rst_n   (rst_n),
        .level_b (level_b),
        .event_b (event_b)
    );
endmodule

module req_ack_pulse_sync (
    input  logic clk_a,
    input  logic rst_n,
    input  logic pulse_a,
    input  logic clk_b,
    output logic req_a,
    output logic ack_sync_a,
    output logic busy_a,
    output logic waiting_a,
    output logic accept_a,
    output logic reject_a,
    output logic rx_event_b
);
    typedef enum logic [1:0] {
        IDLE  = 2'd0,
        WAIT  = 2'd1,
        DROP  = 2'd2
    } state_t;

    state_t state_a;
    logic req_meta_b;
    logic req_b;
    logic ack_b;
    logic ack_meta_a;
    logic ack_sync;

    assign busy_a      = (state_a != IDLE);
    assign waiting_a   = (state_a == WAIT);
    assign ack_sync_a  = ack_sync;

    always @(posedge clk_a or negedge rst_n) begin
        if (!rst_n) begin
            state_a   <= IDLE;
            req_a     <= 1'b0;
            accept_a  <= 1'b0;
            reject_a  <= 1'b0;
        end else begin
            accept_a <= 1'b0;
            reject_a <= 1'b0;

            case (state_a)
                IDLE: begin
                    if (pulse_a) begin
                        state_a  <= WAIT;
                        req_a    <= 1'b1;
                        accept_a <= 1'b1;
                    end
                end

                WAIT: begin
                    if (pulse_a)
                        reject_a <= 1'b1;
                    if (ack_sync) begin
                        req_a   <= 1'b0;
                        state_a <= DROP;
                    end
                end

                DROP: begin
                    if (pulse_a)
                        reject_a <= 1'b1;
                    if (!ack_sync)
                        state_a <= IDLE;
                end

                default: begin
                    state_a <= IDLE;
                    req_a   <= 1'b0;
                end
            endcase
        end
    end

    always @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) begin
            req_meta_b <= 1'b0;
            req_b      <= 1'b0;
        end else begin
            req_meta_b <= req_a;
            req_b      <= req_meta_b;
        end
    end

    always @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) begin
            ack_b      <= 1'b0;
            rx_event_b <= 1'b0;
        end else begin
            rx_event_b <= req_b && !ack_b;
            if (req_b && !ack_b)
                ack_b <= 1'b1;
            else if (!req_b)
                ack_b <= 1'b0;
        end
    end

    always @(posedge clk_a or negedge rst_n) begin
        if (!rst_n) begin
            ack_meta_a <= 1'b0;
            ack_sync   <= 1'b0;
        end else begin
            ack_meta_a <= ack_b;
            ack_sync   <= ack_meta_a;
        end
    end
endmodule
