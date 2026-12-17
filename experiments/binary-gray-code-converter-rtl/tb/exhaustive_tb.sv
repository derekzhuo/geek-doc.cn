module exhaustive_tb #(
    parameter integer WIDTH = 1,
    parameter integer VECTOR_COUNT = 2
);
    localparam integer PACKED_WIDTH = 2 * WIDTH;

    logic [WIDTH-1:0] bin_in;
    logic [WIDTH-1:0] gray_in;
    wire [WIDTH-1:0] gray_out;
    wire [WIDTH-1:0] bin_out;

    logic [PACKED_WIDTH-1:0] vectors [0:VECTOR_COUNT-1];
    logic [WIDTH-1:0] expected_bin;
    logic [WIDTH-1:0] expected_gray;

    integer i;
    integer errors;
    integer checks;
    logic [1023:0] mem_file;

    bin2gray #(.WIDTH(WIDTH)) dut_b2g (
        .bin(bin_in),
        .gray(gray_out)
    );

    gray2bin #(.WIDTH(WIDTH)) dut_g2b (
        .gray(gray_in),
        .bin(bin_out)
    );

    initial begin
        if (WIDTH < 1) begin
            $fatal(1, "TB WIDTH must be at least 1");
        end
        if (!$value$plusargs("VECTORS=%s", mem_file)) begin
            $fatal(1, "Missing +VECTORS=<memh>");
        end

        $readmemh(mem_file, vectors);
        bin_in = {WIDTH{1'b0}};
        gray_in = {WIDTH{1'b0}};
        errors = 0;
        checks = 0;

        for (i = 0; i < VECTOR_COUNT; i = i + 1) begin
            expected_bin = vectors[i][PACKED_WIDTH-1:WIDTH];
            expected_gray = vectors[i][WIDTH-1:0];

            bin_in = expected_bin;
            #1;
            checks = checks + 1;
            if (gray_out !== expected_gray) begin
                errors = errors + 1;
                $display("B2G mismatch width=%0d index=%0d bin=%h actual=%h expected=%h",
                         WIDTH, i, expected_bin, gray_out, expected_gray);
            end

            gray_in = expected_gray;
            #1;
            checks = checks + 1;
            if (bin_out !== expected_bin) begin
                errors = errors + 1;
                $display("G2B mismatch width=%0d index=%0d gray=%h actual=%h expected=%h",
                         WIDTH, i, expected_gray, bin_out, expected_bin);
            end

            gray_in = gray_out;
            #1;
            checks = checks + 1;
            if (bin_out !== expected_bin) begin
                errors = errors + 1;
                $display("ROUNDTRIP mismatch width=%0d index=%0d bin=%h gray=%h restored=%h",
                         WIDTH, i, expected_bin, gray_out, bin_out);
            end
        end

        if (errors != 0) begin
            $display("FAIL WIDTH=%0d vectors=%0d checks=%0d errors=%0d",
                     WIDTH, VECTOR_COUNT, checks, errors);
            $fatal(1, "functional comparison failed");
        end

        $display("PASS WIDTH=%0d vectors=%0d checks=%0d direction_checks=%0d roundtrip_checks=%0d errors=0",
                 WIDTH, VECTOR_COUNT, checks, 2*VECTOR_COUNT, VECTOR_COUNT);
        $finish;
    end
endmodule
