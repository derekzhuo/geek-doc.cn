module tb_include_guarded;
`include "legacy_types_guarded.svh"
`include "legacy_types_guarded.svh"
    initial begin
        legacy_packet_t p;
        p.data = 8'h5a;
        p.len = 4'h3;
        if (p.data !== 8'h5a || p.len !== 4'h3)
            $fatal(1, "guarded include smoke test failed");
        $display("GUARDED_INCLUDE_PASS data=%02x len=%0d", p.data, p.len);
        $finish;
    end
endmodule
