module mem_excl (
    input  wire       clk,
    input  wire       sel,
    input  wire       we,
    input  wire [1:0] addr,
    input  wire [7:0] d_a,
    input  wire [7:0] d_b,
    output wire [7:0] q
);
    reg [7:0] mem [0:3];

    always @(posedge clk)
        if (we && !sel)
            mem[addr] <= d_a;

    always @(posedge clk)
        if (we && sel)
            mem[addr] <= d_b;

    assign q = mem[addr];
endmodule
