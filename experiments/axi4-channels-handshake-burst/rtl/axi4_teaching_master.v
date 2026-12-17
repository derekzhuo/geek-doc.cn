`timescale 1ns/1ps

// Single-outstanding INCR master for the five-channel handshake experiment.
// It intentionally omits IDs, narrow transfers, reordering and all burst types
// except aligned 32-bit INCR. AW is sent before W in this teaching implementation.
module axi4_teaching_master (
    input  wire        aclk,
    input  wire        aresetn,

    input  wire        start_write,
    input  wire        start_read,
    input  wire [31:0] start_addr,
    input  wire [7:0]  start_len,
    output wire        done,

    output wire [31:0] awaddr,
    output wire [7:0]  awlen,
    output wire [2:0]  awsize,
    output wire [1:0]  awburst,
    output wire        awvalid,
    input  wire        awready,

    output wire [31:0] wdata,
    output wire [3:0]  wstrb,
    output wire        wlast,
    output wire        wvalid,
    input  wire        wready,

    input  wire [1:0]  bresp,
    input  wire        bvalid,
    input  wire        b_ready_i,
    output wire        bready,

    output wire [31:0] araddr,
    output wire [7:0]  arlen,
    output wire [2:0]  arsize,
    output wire [1:0]  arburst,
    output wire        arvalid,
    input  wire        arready,

    input  wire [31:0] rdata,
    input  wire [1:0]  rresp,
    input  wire        rlast,
    input  wire        rvalid,
    input  wire        r_ready_i,
    output wire        rready
);

    localparam [2:0] ST_IDLE = 3'd0;
    localparam [2:0] ST_AW   = 3'd1;
    localparam [2:0] ST_W    = 3'd2;
    localparam [2:0] ST_B    = 3'd3;
    localparam [2:0] ST_AR   = 3'd4;
    localparam [2:0] ST_R    = 3'd5;
    localparam [2:0] ST_DONE = 3'd6;

    reg [2:0]  state;
    reg [31:0] base_addr;
    reg [7:0]  burst_len;
    reg [7:0]  beat_index;

    assign done    = (state == ST_DONE);

    assign awaddr  = base_addr;
    assign awlen   = burst_len;
    assign awsize  = 3'd2;       // 4 bytes per beat
    assign awburst = 2'b01;      // INCR
    assign awvalid = (state == ST_AW);

    assign wdata   = base_addr + {22'd0, beat_index, 2'b00};
    assign wstrb   = 4'hf;
    assign wlast   = (beat_index == burst_len);
    assign wvalid  = (state == ST_W);

    assign bready  = (state == ST_B) && b_ready_i;

    assign araddr  = base_addr;
    assign arlen   = burst_len;
    assign arsize  = 3'd2;
    assign arburst = 2'b01;
    assign arvalid = (state == ST_AR);

    assign rready  = (state == ST_R) && r_ready_i;

    // bresp, rdata, rresp and rlast are consumed by the testbench monitor.
    // Keeping them out of this control FSM makes the handshake boundaries explicit.
    wire unused_inputs = &{1'b0, bresp, rdata, rresp, rlast};

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            state      <= ST_IDLE;
            base_addr  <= 32'd0;
            burst_len  <= 8'd0;
            beat_index <= 8'd0;
        end else begin
            case (state)
                ST_IDLE: begin
                    beat_index <= 8'd0;
                    if (start_write) begin
                        base_addr <= start_addr;
                        burst_len <= start_len;
                        state     <= ST_AW;
                    end else if (start_read) begin
                        base_addr <= start_addr;
                        burst_len <= start_len;
                        state     <= ST_AR;
                    end
                end

                ST_AW: begin
                    if (awvalid && awready) begin
                        beat_index <= 8'd0;
                        state      <= ST_W;
                    end
                end

                ST_W: begin
                    if (wvalid && wready) begin
                        if (beat_index == burst_len) begin
                            state <= ST_B;
                        end else begin
                            beat_index <= beat_index + 8'd1;
                        end
                    end
                end

                ST_B: begin
                    if (bvalid && bready) begin
                        state <= ST_DONE;
                    end
                end

                ST_AR: begin
                    if (arvalid && arready) begin
                        beat_index <= 8'd0;
                        state      <= ST_R;
                    end
                end

                ST_R: begin
                    if (rvalid && rready) begin
                        if (beat_index == burst_len) begin
                            state <= ST_DONE;
                        end else begin
                            beat_index <= beat_index + 8'd1;
                        end
                    end
                end

                ST_DONE: begin
                    state <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
