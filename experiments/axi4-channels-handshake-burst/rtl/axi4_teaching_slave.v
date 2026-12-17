`timescale 1ns/1ps

// Single-outstanding AXI4-Full subset slave: aligned 32-bit INCR bursts.
// AW must complete before W is accepted. This ordering is a documented teaching
// simplification, not a claim that AXI4 requires AW before W.
module axi4_teaching_slave (
    input  wire        aclk,
    input  wire        aresetn,

    input  wire [31:0] awaddr,
    input  wire [7:0]  awlen,
    input  wire [2:0]  awsize,
    input  wire [1:0]  awburst,
    input  wire        awvalid,
    input  wire        aw_ready_i,
    output wire        awready,

    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        wlast,
    input  wire        wvalid,
    input  wire        w_ready_i,
    output wire        wready,

    output wire [1:0]  bresp,
    output wire        bvalid,
    input  wire        bready,

    input  wire [31:0] araddr,
    input  wire [7:0]  arlen,
    input  wire [2:0]  arsize,
    input  wire [1:0]  arburst,
    input  wire        arvalid,
    input  wire        ar_ready_i,
    output wire        arready,

    output wire [31:0] rdata,
    output wire [1:0]  rresp,
    output wire        rlast,
    output wire        rvalid,
    input  wire        rready
);

    localparam [1:0] W_IDLE = 2'd0;
    localparam [1:0] W_DATA = 2'd1;
    localparam [1:0] W_RESP = 2'd2;

    localparam [1:0] R_IDLE = 2'd0;
    localparam [1:0] R_DATA = 2'd1;

    reg [1:0]  wstate;
    reg [1:0]  rstate;
    reg [31:0] write_addr;
    reg [31:0] read_addr;
    reg [7:0]  write_len;
    reg [7:0]  read_len;
    reg [7:0]  write_beat;
    reg [7:0]  read_beat;

    // 16 KiB of word-addressable storage. Address bits [13:2] select a word.
    reg [31:0] mem [0:4095];

    assign awready = (wstate == W_IDLE) && aw_ready_i;
    assign wready  = (wstate == W_DATA) && w_ready_i;
    assign bvalid  = (wstate == W_RESP);
    assign bresp   = 2'b00;

    assign arready = (rstate == R_IDLE) && ar_ready_i;
    assign rvalid  = (rstate == R_DATA);
    assign rresp   = 2'b00;
    assign rlast   = (read_beat == read_len);
    assign rdata   = mem[read_addr[13:2] + read_beat];

    wire unused_write_controls = &{1'b0, awsize, awburst, wstrb};
    wire unused_read_controls  = &{1'b0, arsize, arburst};

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            wstate     <= W_IDLE;
            rstate     <= R_IDLE;
            write_addr <= 32'd0;
            read_addr  <= 32'd0;
            write_len  <= 8'd0;
            read_len   <= 8'd0;
            write_beat <= 8'd0;
            read_beat  <= 8'd0;
        end else begin
            case (wstate)
                W_IDLE: begin
                    if (awvalid && awready) begin
                        write_addr <= awaddr;
                        write_len  <= awlen;
                        write_beat <= 8'd0;
                        wstate     <= W_DATA;
                    end
                end

                W_DATA: begin
                    if (wvalid && wready) begin
                        mem[write_addr[13:2] + write_beat] <= wdata;
                        if (write_beat == write_len) begin
                            wstate <= W_RESP;
                        end else begin
                            write_beat <= write_beat + 8'd1;
                        end
                    end
                end

                W_RESP: begin
                    if (bvalid && bready) begin
                        wstate <= W_IDLE;
                    end
                end

                default: begin
                    wstate <= W_IDLE;
                end
            endcase

            case (rstate)
                R_IDLE: begin
                    if (arvalid && arready) begin
                        read_addr <= araddr;
                        read_len  <= arlen;
                        read_beat <= 8'd0;
                        rstate    <= R_DATA;
                    end
                end

                R_DATA: begin
                    if (rvalid && rready) begin
                        if (read_beat == read_len) begin
                            rstate <= R_IDLE;
                        end else begin
                            read_beat <= read_beat + 8'd1;
                        end
                    end
                end

                default: begin
                    rstate <= R_IDLE;
                end
            endcase
        end
    end

endmodule
