// 8-bit loadable counter with explicit same-cycle priority: rst_n < load < en.
module loadable_counter #(
    parameter WIDTH = 8
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             load,
    input  wire             en,
    input  wire [WIDTH-1:0] din,
    output reg  [WIDTH-1:0] cnt,
    output wire             tc
);
    always @(posedge clk) begin
        if (!rst_n)      cnt <= {WIDTH{1'b0}};
        else if (load)   cnt <= din;
        else if (en)     cnt <= cnt + {{WIDTH-1{1'b0}}, 1'b1};
    end
    assign tc = (cnt == {WIDTH{1'b1}});
endmodule
