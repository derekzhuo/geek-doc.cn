`timescale 1ns/1ps
module tb_mem_single_port;
    reg        clk;
    reg        we;
    reg  [1:0] waddr;
    reg  [7:0] wdata;
    reg  [1:0] raddr;
    wire [7:0] rdata;
    integer checks;

    mem_single_port dut (
        .clk(clk), .we(we), .waddr(waddr), .wdata(wdata), .raddr(raddr), .rdata(rdata)
    );

    task tick;
        begin
            #5 clk = 1'b1;
            #1 clk = 1'b0;
        end
    endtask

    task read_expect;
        input [1:0] address;
        input [7:0] value;
        begin
            raddr = address;
            #1;
            checks = checks + 1;
            if (rdata !== value) begin
                $display("FAIL addr=%h got=%h expected=%h", address, rdata, value);
                $fatal(1, "mem_single_port mismatch");
            end
        end
    endtask

    initial begin
        clk = 0;
        we = 0;
        waddr = 0;
        wdata = 0;
        raddr = 0;
        checks = 0;
        we = 1; waddr = 0; wdata = 8'ha5; tick();
        read_expect(0, 8'ha5);
        waddr = 1; wdata = 8'h3c; tick();
        read_expect(1, 8'h3c);
        waddr = 2; wdata = 8'h7e; tick();
        read_expect(2, 8'h7e);
        waddr = 3; wdata = 8'h81; tick();
        read_expect(3, 8'h81);
        waddr = 0; wdata = 8'h5a; tick();
        read_expect(0, 8'h5a);
        we = 0; waddr = 1; wdata = 8'hff; tick();
        read_expect(1, 8'h3c);
        read_expect(2, 8'h7e);
        read_expect(3, 8'h81);
        if (checks != 8) $fatal(1, "mem_single_port checks=%0d", checks);
        $display("PASS mem_single_port 8/8 directed reads");
        $finish;
    end
endmodule
