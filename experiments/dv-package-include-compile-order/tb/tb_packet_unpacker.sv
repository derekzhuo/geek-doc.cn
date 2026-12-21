module tb_packet_unpacker;
    import common_pkg::data_word_t;
    import types_pkg::packet_t;

    packet_t          tx_packet;
    data_word_t       observed_data;
    logic [3:0]       observed_len;
    logic             length_ok;
    integer           checks = 0;

    packet_unpacker dut (
        .packet    (tx_packet),
        .data      (observed_data),
        .len       (observed_len),
        .length_ok (length_ok)
    );

    task automatic check_packet(
        input data_word_t expected_data,
        input logic [3:0] expected_len,
        input logic expected_ok
    );
        begin
            #1;
            if (observed_data !== expected_data)
                $fatal(1, "data mismatch expected=%02x actual=%02x",
                       expected_data, observed_data);
            if (observed_len !== expected_len)
                $fatal(1, "len mismatch expected=%0d actual=%0d",
                       expected_len, observed_len);
            if (length_ok !== expected_ok)
                $fatal(1, "length_ok mismatch expected=%0b actual=%0b len=%0d",
                       expected_ok, length_ok, observed_len);
            checks = checks + 3;
        end
    endtask

    initial begin
        tx_packet.data = 8'ha6;
        tx_packet.len  = 4'd3;
        check_packet(8'ha6, 4'd3, 1'b1);

        tx_packet.data = 8'h5c;
        tx_packet.len  = 4'd13;
        check_packet(8'h5c, 4'd13, 1'b0);

        $display("PACKET_REGRESSION_PASS checks=%0d data_width=%0d max_len=%0d",
                 checks, common_pkg::DATA_W, types_pkg::MAX_LEN);
        $finish;
    end
endmodule
