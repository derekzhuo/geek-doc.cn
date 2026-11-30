module dynamic_array (
    input  logic       clk,
    input  logic       we,
    input  logic [1:0] addr,
    input  logic [7:0] wdata,
    output logic [7:0] rdata
);
    logic [7:0] mem [];

    initial begin
        mem = new[4];
        for (int i = 0; i < 4; i++)
            mem[i] = 8'h00;
    end

    // Dynamic storage is a simulation model; blocking writes also avoid
    // simulator-specific restrictions on nonblocking dynamic-array writes.
    always @(posedge clk) begin
        if (we)
            mem[addr] = wdata;
    end

    always_comb begin
        rdata = mem[addr];
    end
endmodule
