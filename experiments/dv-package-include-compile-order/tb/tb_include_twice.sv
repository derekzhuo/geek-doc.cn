module tb_include_twice;
`include "legacy_types_unguarded.svh"
`include "legacy_types_unguarded.svh"
    initial begin
        legacy_packet_t p;
        p.data = 8'h5a;
        p.len = 4'h3;
        if (p.data !== 8'h5a || p.len !== 4'h3)
            $fatal(1, "include smoke test failed");
        $display("INCLUDE_SMOKE_PASS data=%02x len=%0d", p.data, p.len);
        $finish;
    end
endmodule
