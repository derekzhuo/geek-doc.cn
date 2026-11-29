module select_audit (
    input  wire       req,
    input  wire [3:0] data_i,
    output logic [3:0] data_o,
    output logic       valid_o
);
    always_comb begin
        valid_o = req;
        if (req)
            data_o = ~data_i;
    end
endmodule
