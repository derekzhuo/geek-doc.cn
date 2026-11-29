`timescale 1ns/1ps

module regfile_contracts #(
    parameter ADDR_WIDTH = 3,
    parameter DATA_WIDTH = 8,
    parameter DEPTH = 8
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  we,
    input  logic [ADDR_WIDTH-1:0] waddr,
    input  logic [DATA_WIDTH-1:0] wdata,
    input  logic [ADDR_WIDTH-1:0] raddr,
    output logic [DATA_WIDTH-1:0] wf_rdata,
    output logic [DATA_WIDTH-1:0] ro_rdata,
    output wire  [DATA_WIDTH-1:0] tr_rdata
);
    logic [DATA_WIDTH-1:0] wf_mem [0:DEPTH-1];
    logic [DATA_WIDTH-1:0] ro_mem [0:DEPTH-1];
    logic [DATA_WIDTH-1:0] tr_mem [0:DEPTH-1];
    integer i;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wf_rdata <= '0;
            ro_rdata <= '0;
            for (i = 0; i < DEPTH; i = i + 1) begin
                wf_mem[i] <= 8'hA0 + i;
                ro_mem[i] <= 8'hA0 + i;
                tr_mem[i] <= 8'hA0 + i;
            end
        end else begin
            if (we) begin
                wf_mem[waddr] <= wdata;
                ro_mem[waddr] <= wdata;
                tr_mem[waddr] <= wdata;
            end
`ifdef BUG_MISSING_WRITE_FIRST_BYPASS
            wf_rdata <= wf_mem[raddr];
`else
            if (we && (waddr == raddr))
                wf_rdata <= wdata;
            else
                wf_rdata <= wf_mem[raddr];
`endif
            ro_rdata <= ro_mem[raddr];
        end
    end

    assign tr_rdata = (we && (waddr == raddr)) ? wdata : tr_mem[raddr];
endmodule
