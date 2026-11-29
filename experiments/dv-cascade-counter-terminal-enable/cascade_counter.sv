`timescale 1ns/1ps

module cascade_counter (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       load,
    input  logic       en,
    input  logic [7:0] load_value,
    output logic [3:0] low_count,
    output logic [3:0] high_count,
    output logic       high_enable,
    output logic       terminal_count
);
    logic low_terminal;

    always_comb begin
        low_terminal = en && (low_count == 4'hf);
`ifdef BUG_EARLY_TERMINAL
        // 故障：把下一拍才到达的末态当成当前末态。
        high_enable = en && (low_count == 4'he);
`else
        high_enable = low_terminal;
`endif
        terminal_count = low_terminal && (high_count == 4'hf);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            low_count  <= 4'h0;
            high_count <= 4'h0;
        end else if (load) begin
            low_count  <= load_value[3:0];
            high_count <= load_value[7:4];
        end else begin
            if (en)
                low_count <= low_count + 1'b1;
            if (high_enable)
                high_count <= high_count + 1'b1;
        end
    end
endmodule
