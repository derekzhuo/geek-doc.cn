module fixed_unpacked_array (
    input  logic       clk,
    input  logic       we,
    input  logic [1:0] addr,
    input  logic [7:0] wdata,
    output logic [7:0] rdata
);
    logic [7:0] mem [0:3];

    always_ff @(posedge clk) begin
        if (we)
            mem[addr] <= wdata;
    end

    always_comb begin
        rdata = mem[addr];
`ifdef MUTATE_READ
        rdata = rdata ^ 8'h01;
`endif
    end
endmodule
