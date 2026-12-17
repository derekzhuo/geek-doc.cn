module width_zero_tb #(
    parameter integer DECODER = 0
);
    localparam integer WIDTH = 0;

    if (DECODER == 0) begin : g_encoder
        bin2gray #(.WIDTH(WIDTH)) dut ();
    end else begin : g_decoder
        gray2bin #(.WIDTH(WIDTH)) dut ();
    end
endmodule
