`timescale 1ns/1ps

module divided_clock_pulse (
    input  logic clk,
    input  logic rst_n,
    output logic pulse
);
    logic [1:0] div_phase;
    logic       div_clk;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_phase <= 2'd0;
            div_clk   <= 1'b0;
        end else begin
            div_phase <= div_phase + 2'd1;
            if (div_phase == 2'd1)
                div_clk <= 1'b1;
            else if (div_phase == 2'd3)
                div_clk <= 1'b0;
        end
    end

    always_ff @(posedge div_clk or negedge rst_n) begin
        if (!rst_n)
            pulse <= 1'b0;
        else
            pulse <= ~pulse;
    end
endmodule

module ce_pulse (
    input  logic clk,
    input  logic rst_n,
    output logic pulse
);
    logic [1:0] phase;

`ifdef BUG_CE_PHASE_ZERO
    localparam logic [1:0] CE_PHASE = 2'd0;
`else
    localparam logic [1:0] CE_PHASE = 2'd1;
`endif

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase <= 2'd0;
            pulse <= 1'b0;
        end else begin
            phase <= phase + 2'd1;
            if (phase == CE_PHASE)
                pulse <= ~pulse;
        end
    end
endmodule
