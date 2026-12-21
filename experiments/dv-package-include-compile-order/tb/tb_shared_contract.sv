module tb_shared_contract;
    import common_pkg::DATA_W;
    import types_pkg::MAX_LEN;
    import types_pkg::packet_t;

    packet_t packet;
    integer failures = 0;

    initial begin
        if (DATA_W !== 8) begin
            $display("CONTRACT_FAIL DATA_W=%0d", DATA_W);
            failures = failures + 1;
        end
        if ($bits(packet_t) !== 12) begin
            $display("CONTRACT_FAIL packet_bits=%0d", $bits(packet_t));
            failures = failures + 1;
        end
        if (MAX_LEN !== 4'd12) begin
            $display("CONTRACT_FAIL MAX_LEN=%0d", MAX_LEN);
            failures = failures + 1;
        end

        packet.data = 8'hf0;
        packet.len  = 4'h4;
        if (packet !== 12'hf04) begin
            $display("CONTRACT_FAIL packed_value=%03x", packet);
            failures = failures + 1;
        end

        if (failures != 0)
            $fatal(1, "shared package contract failures=%0d", failures);

        $display("SHARED_CONTRACT_PASS data_width=%0d packet_bits=%0d max_len=%0d packed=%03x",
                 DATA_W, $bits(packet_t), MAX_LEN, packet);
        $finish;
    end
endmodule
