// SAT proves mismatch = 0 for every input assignment at the selected WIDTH.
module formal_miter #(
    parameter integer WIDTH = 4
) (
    input logic [WIDTH-1:0] bin,
    input logic [WIDTH-1:0] gray,
    output logic mismatch
);
    wire [WIDTH-1:0] actual_gray;
    wire [WIDTH-1:0] expected_gray;
    wire [WIDTH-1:0] actual_bin;
    wire [WIDTH-1:0] expected_bin;

    // The synthesized gate modules are already specialized for WIDTH.
    bin2gray dut_b2g (.bin(bin), .gray(actual_gray));
    bin2gray_ref #(.WIDTH(WIDTH)) ref_b2g (.bin(bin), .gray(expected_gray));
    gray2bin dut_g2b (.gray(gray), .bin(actual_bin));
    gray2bin_ref #(.WIDTH(WIDTH)) ref_g2b (.gray(gray), .bin(expected_bin));

    assign mismatch = |(actual_gray ^ expected_gray) |
                      |(actual_bin ^ expected_bin);
endmodule
