`timescale 1ns/1ps

module cdc_sync2 (
    input  wire clk,
    input  wire rst_n,
    input  wire d,
    output reg  q
);
    reg meta;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            meta <= 1'b0;
            q    <= 1'b0;
        end else begin
            meta <= d;
            q    <= meta;
        end
    end
endmodule

// Source holds valid and data until the synchronized acknowledgment arrives.
module safe_req_ack_tx (
    input  wire       clk_a,
    input  wire       rst_n,
    input  wire       send,
    input  wire [7:0] send_data,
    output reg        valid_a,
    output reg  [7:0] data_a,
    output reg        done,
    input  wire       ack_b,
    output wire       ack_sync
);
    localparam [1:0] IDLE = 2'd0;
    localparam [1:0] WAIT = 2'd1;
    localparam [1:0] DROP = 2'd2;

    reg [1:0] state;

    cdc_sync2 ack_synchronizer (
        .clk(clk_a),
        .rst_n(rst_n),
        .d(ack_b),
        .q(ack_sync)
    );

    always @(posedge clk_a or negedge rst_n) begin
        if (!rst_n) begin
            state   <= IDLE;
            valid_a <= 1'b0;
            data_a  <= 8'd0;
            done    <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: begin
                    if (send) begin
                        data_a  <= send_data;
                        valid_a <= 1'b1;
                        state   <= WAIT;
                    end
                end

                WAIT: begin
                    if (ack_sync) begin
                        valid_a <= 1'b0;
                        state   <= DROP;
                    end
                end

                DROP: begin
                    // Do not start the next transfer until the four-phase
                    // acknowledgment has returned low in the source domain.
                    if (!ack_sync) begin
                        done  <= 1'b1;
                        state <= IDLE;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule

module safe_req_ack_rx (
    input  wire       clk_b,
    input  wire       rst_n,
    input  wire       valid_a,
    input  wire [7:0] data_a,
    output reg        ack_b,
    output reg        rx_valid,
    output reg  [7:0] rx_data,
    output wire       req_sync
);
    cdc_sync2 req_synchronizer (
        .clk(clk_b),
        .rst_n(rst_n),
        .d(valid_a),
        .q(req_sync)
    );

    always @(posedge clk_b or negedge rst_n) begin
        if (!rst_n) begin
            ack_b    <= 1'b0;
            rx_valid <= 1'b0;
            rx_data  <= 8'd0;
        end else begin
            rx_valid <= 1'b0;

            if (req_sync && !ack_b) begin
                // data_a has been stable since the request was launched and
                // remains held until ack_sync reaches the source domain.
                rx_data  <= data_a;
                rx_valid <= 1'b1;
                ack_b    <= 1'b1;
            end else if (!req_sync) begin
                ack_b <= 1'b0;
            end
        end
    end
endmodule
