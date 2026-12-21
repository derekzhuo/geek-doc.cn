module tb_copied_typedef;
    // 故意复制一份“看起来相同”的类型，但把 len 写成 5 位。
    typedef struct packed {
        logic [7:0] data;
        logic [4:0] len;
    } packet_t;

    packet_t    tx_packet;
    logic [7:0] observed_data;
    logic [3:0] observed_len;
    logic       length_ok;

    packet_unpacker dut (
        .packet    (tx_packet),
        .data      (observed_data),
        .len       (observed_len),
        .length_ok (length_ok)
    );

    initial begin
        tx_packet.data = 8'h11;
        tx_packet.len  = 5'd16;
        #1;
        $display("COPY_DRIFT_OBSERVE source_len=%0d dut_len=%0d length_ok=%0b",
                 tx_packet.len, observed_len, length_ok);
        if (length_ok !== 1'b0)
            $fatal(1, "copied typedef drifted: 5'd16 was truncated and accepted");
        $display("COPY_DRIFT_UNEXPECTED_PASS");
        $finish;
    end
endmodule
