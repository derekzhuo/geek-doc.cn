// Counter with and without a reset, for the --x-initial comparison.
// USE_RESET=0 leaves the registers uninitialized on purpose so the three
// --x-initial modes decide their power-up value; USE_RESET=1 adds an explicit
// reset so every mode converges to the same known state.
module unreset_counter #(
    parameter int WIDTH = 8,
    parameter bit USE_RESET = 0
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             en,
    output logic [WIDTH-1:0] count,
    output logic             rolled
);

    logic [WIDTH-1:0] count_r;
    logic             rolled_r;

    always_ff @(posedge clk) begin
        if (USE_RESET && !rst_n) begin
            count_r  <= '0;
            rolled_r <= 1'b0;
        end else if (en) begin
            count_r  <= count_r + 1'b1;
            rolled_r <= (count_r == {WIDTH{1'b1}});
        end
    end

    assign count  = count_r;
    assign rolled = rolled_r;

endmodule
