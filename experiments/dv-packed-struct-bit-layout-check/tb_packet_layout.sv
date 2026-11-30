module tb_packet_layout;
    import packet_pkg::*;

    control_packet_t packet;
    logic [31:0] serialized;
    integer failures;

    // Independent protocol expectations, written as fixed bit positions.
    localparam logic [31:0] EXPECTED_SERIAL = 32'hA5DAAABC;
    localparam logic [7:0]  EXPECTED_TAG = EXPECTED_SERIAL[31:24];
    localparam logic [3:0]  EXPECTED_CHANNEL = EXPECTED_SERIAL[23:20];
    localparam logic        EXPECTED_VALID = EXPECTED_SERIAL[19];
    localparam logic [6:0]  EXPECTED_SEQUENCE = EXPECTED_SERIAL[18:12];
    localparam logic [11:0] EXPECTED_RESERVED = EXPECTED_SERIAL[11:0];

    task automatic check_field(
        input string name,
        input logic [31:0] actual,
        input logic [31:0] expected,
        input integer width
    );
        logic [31:0] mask;
        begin
            mask = (32'h1 << width) - 1;
            if ((actual & mask) !== (expected & mask)) begin
                $display("LAYOUT_FAIL field=%s expected=0x%0h actual=0x%0h width=%0d",
                         name, expected & mask, actual & mask, width);
                failures = failures + 1;
            end else begin
                $display("FIELD_PASS field=%s value=0x%0h bits=%0d",
                         name, actual & mask, width);
            end
        end
    endtask

    initial begin
        failures = 0;
        packet.tag = 8'hA5;
        packet.channel = 4'hD;
        packet.valid = 1'b1;
        packet.seq = 7'h2A;
        packet.reserved = 12'hABC;

        // Assignment to a vector is the serialization operation under test.
        serialized = packet;
        #1;

        $display("SERIALIZED expected=0x%08h actual=0x%08h", EXPECTED_SERIAL, serialized);
        if ($bits(packet) !== 32) begin
            $display("LAYOUT_FAIL field=total_width expected=32 actual=%0d", $bits(packet));
            failures = failures + 1;
        end else begin
            $display("WIDTH_PASS total=32");
        end
        if (serialized !== EXPECTED_SERIAL) begin
            $display("LAYOUT_FAIL field=serialized expected=0x%08h actual=0x%08h",
                     EXPECTED_SERIAL, serialized);
            failures = failures + 1;
        end

        check_field("tag", serialized[31:24], EXPECTED_TAG, 8);
        check_field("channel", serialized[23:20], EXPECTED_CHANNEL, 4);
        check_field("valid", serialized[19], EXPECTED_VALID, 1);
        check_field("seq", serialized[18:12], EXPECTED_SEQUENCE, 7);
        check_field("reserved", serialized[11:0], EXPECTED_RESERVED, 12);

        if (failures != 0) begin
            $display("LAYOUT_RESULT FAIL mismatches=%0d", failures);
            $fatal(1, "packed layout does not match independent protocol expectation");
        end
        $display("LAYOUT_RESULT PASS total_width=32 fields=5");
        $finish;
    end
endmodule
