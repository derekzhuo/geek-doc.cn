`timescale 1ns/1ps

module tb_axi4_channels;

    reg aclk;
    reg aresetn;

    reg        start_write;
    reg        start_read;
    reg [31:0] start_addr;
    reg [7:0]  start_len;
    wire       done;

    wire [31:0] awaddr;
    wire [7:0]  awlen;
    wire [2:0]  awsize;
    wire [1:0]  awburst;
    wire        awvalid;
    wire        awready;
    reg         aw_ready_ctrl;

    wire [31:0] wdata;
    wire [3:0]  wstrb;
    wire        wlast;
    wire        wvalid;
    wire        wready;
    reg         w_ready_ctrl;

    wire [1:0] bresp;
    wire       bvalid;
    reg        b_ready_i;
    wire       bready;

    wire [31:0] araddr;
    wire [7:0]  arlen;
    wire [2:0]  arsize;
    wire [1:0]  arburst;
    wire        arvalid;
    wire        arready;
    reg         ar_ready_ctrl;

    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rlast;
    wire        rvalid;
    reg         r_ready_i;
    wire        rready;

    integer checks = 0;
    integer errors = 0;

    integer aw_xfers = 0;
    integer w_xfers  = 0;
    integer b_xfers  = 0;
    integer ar_xfers = 0;
    integer r_xfers  = 0;

    integer w_bursts = 0;
    integer r_bursts = 0;

    reg        aw_active = 0;
    reg        ar_active = 0;
    reg        wlast_seen = 0;
    reg [31:0] expected_aw_addr = 0;
    reg [7:0]  expected_aw_len = 0;
    reg [31:0] expected_ar_addr = 0;
    reg [7:0]  expected_ar_len = 0;
    integer    w_beat = 0;
    integer    r_beat = 0;

    // Values sampled at the preceding rising edge for stability checks.
    reg        awvalid_d = 0;
    reg        awready_d = 0;
    reg [31:0] awaddr_d = 0;
    reg [7:0]  awlen_d = 0;
    reg [2:0]  awsize_d = 0;
    reg [1:0]  awburst_d = 0;

    reg        wvalid_d = 0;
    reg        wready_d = 0;
    reg [31:0] wdata_d = 0;
    reg [3:0]  wstrb_d = 0;
    reg        wlast_d = 0;

    reg        bvalid_d = 0;
    reg        bready_d = 0;
    reg [1:0]  bresp_d = 0;

    reg        arvalid_d = 0;
    reg        arready_d = 0;
    reg [31:0] araddr_d = 0;
    reg [7:0]  arlen_d = 0;
    reg [2:0]  arsize_d = 0;
    reg [1:0]  arburst_d = 0;

    reg        rvalid_d = 0;
    reg        rready_d = 0;
    reg [31:0] rdata_d = 0;
    reg [1:0]  rresp_d = 0;
    reg        rlast_d = 0;

    axi4_teaching_master dut_master (
        .aclk(aclk), .aresetn(aresetn),
        .start_write(start_write), .start_read(start_read),
        .start_addr(start_addr), .start_len(start_len), .done(done),
        .awaddr(awaddr), .awlen(awlen), .awsize(awsize),
        .awburst(awburst), .awvalid(awvalid), .awready(awready),
        .wdata(wdata), .wstrb(wstrb), .wlast(wlast),
        .wvalid(wvalid), .wready(wready),
        .bresp(bresp), .bvalid(bvalid), .b_ready_i(b_ready_i), .bready(bready),
        .araddr(araddr), .arlen(arlen), .arsize(arsize),
        .arburst(arburst), .arvalid(arvalid), .arready(arready),
        .rdata(rdata), .rresp(rresp), .rlast(rlast),
        .rvalid(rvalid), .r_ready_i(r_ready_i), .rready(rready)
    );

    axi4_teaching_slave dut_slave (
        .aclk(aclk), .aresetn(aresetn),
        .awaddr(awaddr), .awlen(awlen), .awsize(awsize),
        .awburst(awburst), .awvalid(awvalid), .aw_ready_i(aw_ready_ctrl), .awready(awready),
        .wdata(wdata), .wstrb(wstrb), .wlast(wlast),
        .wvalid(wvalid), .w_ready_i(w_ready_ctrl), .wready(wready),
        .bresp(bresp), .bvalid(bvalid), .bready(bready),
        .araddr(araddr), .arlen(arlen), .arsize(arsize),
        .arburst(arburst), .arvalid(arvalid), .ar_ready_i(ar_ready_ctrl), .arready(arready),
        .rdata(rdata), .rresp(rresp), .rlast(rlast),
        .rvalid(rvalid), .rready(rready)
    );

    always #5 aclk = ~aclk;

    task check;
        input condition;
        input [8*110-1:0] label;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("ASSERT_FAIL t=%0t %0s", $time, label);
            end
        end
    endtask

    function [31:0] expected_beat_addr;
        input [31:0] base;
        input integer beat;
        begin
            expected_beat_addr = base + (beat * 4);
        end
    endfunction

    // Protocol monitor: checks stability while backpressured and checks every
    // transferred beat. A cycle without VALID&&READY never increments a counter.
    always @(posedge aclk) begin
        if (aresetn) begin
            if (awvalid_d && !awready_d) begin
                check(awvalid && awaddr === awaddr_d && awlen === awlen_d &&
                      awsize === awsize_d && awburst === awburst_d,
                      "AW changed while waiting for AWREADY");
            end
            if (wvalid_d && !wready_d) begin
                check(wvalid && wdata === wdata_d && wstrb === wstrb_d &&
                      wlast === wlast_d,
                      "W changed while waiting for WREADY");
            end
            if (bvalid_d && !bready_d) begin
                check(bvalid && bresp === bresp_d,
                      "B changed while waiting for BREADY");
            end
            if (arvalid_d && !arready_d) begin
                check(arvalid && araddr === araddr_d && arlen === arlen_d &&
                      arsize === arsize_d && arburst === arburst_d,
                      "AR changed while waiting for ARREADY");
            end
            if (rvalid_d && !rready_d) begin
                check(rvalid && rdata === rdata_d && rresp === rresp_d &&
                      rlast === rlast_d,
                      "R changed while waiting for RREADY");
            end

            if (awvalid && awready) begin
                check(!aw_active, "AW accepted before previous write burst finished");
                aw_xfers = aw_xfers + 1;
                aw_active = 1;
                wlast_seen = 0;
                expected_aw_addr = awaddr;
                expected_aw_len = awlen;
                w_beat = 0;
                $display("AW_HANDSHAKE  addr=0x%08x len=%0d beats=%0d",
                         awaddr, awlen, awlen + 1);
            end

            if (wvalid && wready) begin
                check(aw_active, "W beat arrived without an active AW transaction");
                check(wdata === expected_beat_addr(expected_aw_addr, w_beat),
                      "INCR WDATA does not match base plus beat index");
                check(wlast === (w_beat == expected_aw_len),
                      "WLAST is not asserted on exactly the final programmed beat");
                w_xfers = w_xfers + 1;
                if (wlast) begin
                    check(w_beat == expected_aw_len,
                          "WLAST arrived at the wrong beat index");
                    check(!wlast_seen, "duplicate WLAST before B response");
                    wlast_seen = 1;
                    aw_active = 0;
                    w_bursts = w_bursts + 1;
                end
                $display("W_HANDSHAKE   beat=%0d data=0x%08x last=%0d",
                         w_beat, wdata, wlast);
                w_beat = w_beat + 1;
            end

            if (bvalid && bready) begin
                check(wlast_seen, "B response completed without WLAST");
                check(bresp == 2'b00, "unexpected BRESP");
                b_xfers = b_xfers + 1;
                wlast_seen = 0;
                $display("B_HANDSHAKE   resp=%0d", bresp);
            end

            if (arvalid && arready) begin
                check(!ar_active, "AR accepted before previous read burst finished");
                ar_xfers = ar_xfers + 1;
                ar_active = 1;
                expected_ar_addr = araddr;
                expected_ar_len = arlen;
                r_beat = 0;
                $display("AR_HANDSHAKE  addr=0x%08x len=%0d beats=%0d",
                         araddr, arlen, arlen + 1);
            end

            if (rvalid && rready) begin
                check(ar_active, "R beat arrived without an active AR transaction");
                check(rdata === expected_beat_addr(expected_ar_addr, r_beat),
                      "INCR RDATA does not match the written address sequence");
                check(rlast === (r_beat == expected_ar_len),
                      "RLAST is not asserted on exactly the final programmed beat");
                check(rresp == 2'b00, "unexpected RRESP");
                r_xfers = r_xfers + 1;
                if (rlast) begin
                    check(r_beat == expected_ar_len,
                          "RLAST arrived at the wrong beat index");
                    ar_active = 0;
                    r_bursts = r_bursts + 1;
                end
                $display("R_HANDSHAKE   beat=%0d data=0x%08x last=%0d",
                         r_beat, rdata, rlast);
                r_beat = r_beat + 1;
            end
        end

        awvalid_d <= awvalid; awready_d <= awready;
        awaddr_d <= awaddr; awlen_d <= awlen;
        awsize_d <= awsize; awburst_d <= awburst;
        wvalid_d <= wvalid; wready_d <= wready;
        wdata_d <= wdata; wstrb_d <= wstrb; wlast_d <= wlast;
        bvalid_d <= bvalid; bready_d <= bready; bresp_d <= bresp;
        arvalid_d <= arvalid; arready_d <= arready;
        araddr_d <= araddr; arlen_d <= arlen;
        arsize_d <= arsize; arburst_d <= arburst;
        rvalid_d <= rvalid; rready_d <= rready;
        rdata_d <= rdata; rresp_d <= rresp; rlast_d <= rlast;
    end

    task do_write;
        input [31:0] addr;
        input [7:0]  len;
        input [8*24-1:0] tag;
        integer i;
        integer before_aw;
        integer before_w;
        integer before_b;
        begin
            before_aw = aw_xfers;
            before_w  = w_xfers;
            before_b  = b_xfers;
            aw_ready_ctrl = 0;
            w_ready_ctrl = 0;
            b_ready_i = 0;

            @(negedge aclk);
            start_addr = addr;
            start_len = len;
            start_write = 1;
            start_read = 0;
            @(negedge aclk);
            start_write = 0;

            while (!awvalid) @(negedge aclk);
            repeat (2) @(negedge aclk);
            aw_ready_ctrl = 1;
            while (aw_xfers == before_aw) @(negedge aclk);
            aw_ready_ctrl = 0;

            for (i = 0; i <= len; i = i + 1) begin
                while (!(wvalid && w_xfers == before_w + i)) @(negedge aclk);
                if (i == 0)
                    repeat (2) @(negedge aclk);
                else
                    repeat (1) @(negedge aclk);
                w_ready_ctrl = 1;
                while (w_xfers == before_w + i) @(negedge aclk);
                w_ready_ctrl = 0;
            end

            while (!bvalid) @(negedge aclk);
            repeat (2) @(negedge aclk);
            b_ready_i = 1;
            while (b_xfers == before_b) @(negedge aclk);
            b_ready_i = 0;

            while (done !== 1'b1) @(negedge aclk);
            @(negedge aclk);
            $display("WRITE_DONE    %0s addr=0x%08x len=%0d w_total=%0d b_total=%0d",
                     tag, addr, len, w_xfers, b_xfers);
        end
    endtask

    task do_read;
        input [31:0] addr;
        input [7:0]  len;
        input [8*24-1:0] tag;
        integer i;
        integer before_ar;
        integer before_r;
        begin
            before_ar = ar_xfers;
            before_r  = r_xfers;
            ar_ready_ctrl = 0;
            r_ready_i = 0;

            @(negedge aclk);
            start_addr = addr;
            start_len = len;
            start_write = 0;
            start_read = 1;
            @(negedge aclk);
            start_read = 0;

            while (!arvalid) @(negedge aclk);
            repeat (2) @(negedge aclk);
            ar_ready_ctrl = 1;
            while (ar_xfers == before_ar) @(negedge aclk);
            ar_ready_ctrl = 0;

            for (i = 0; i <= len; i = i + 1) begin
                while (!(rvalid && r_xfers == before_r + i)) @(negedge aclk);
                if (i == 0)
                    repeat (2) @(negedge aclk);
                else
                    repeat (1) @(negedge aclk);
                r_ready_i = 1;
                while (r_xfers == before_r + i) @(negedge aclk);
                r_ready_i = 0;
            end

            while (done !== 1'b1) @(negedge aclk);
            @(negedge aclk);
            $display("READ_DONE     %0s addr=0x%08x len=%0d r_total=%0d",
                     tag, addr, len, r_xfers);
        end
    endtask

    integer beats_to_boundary;
    integer first_len;
    reg [31:0] split_addr;
    reg [31:0] second_addr;

    initial begin
        aclk = 0;
        aresetn = 0;
        start_write = 0;
        start_read = 0;
        start_addr = 0;
        start_len = 0;
        aw_ready_ctrl = 0;
        w_ready_ctrl = 0;
        b_ready_i = 0;
        ar_ready_ctrl = 0;
        r_ready_i = 0;

        $dumpfile("build/waves.vcd");
        $dumpvars(0, tb_axi4_channels);

        repeat (5) @(negedge aclk);
        aresetn = 1;
        repeat (2) @(negedge aclk);

        $display("TEST_START    aligned INCR, SIZE=2 (4 bytes/beat)");
        $display("BACKPRESSURE  AW/AR/W/R wait before each handshake; B waits too");

        do_write(32'h0000_1000, 8'd3, "main-write");
        do_read (32'h0000_1000, 8'd3, "main-read");

        split_addr = 32'h0000_0ff8;
        beats_to_boundary = (32'd4096 - (split_addr & 32'h0000_0fff)) >> 2;
        first_len = beats_to_boundary - 1;
        second_addr = (split_addr + (beats_to_boundary * 4)) & 32'hffff_f000;

        $display("BOUNDARY      start=0x%08x beats=4 bytes_to_4k=%0d first_chunk=%0d first_len=%0d second=0x%08x",
                 split_addr, 32'd4096 - (split_addr & 32'h0fff),
                 beats_to_boundary, first_len, second_addr);
        check(beats_to_boundary == 2, "0xff8 should have two aligned beats before 4 KiB");
        check(first_len == 1, "first split burst should use LEN=1 for two beats");
        check(second_addr == 32'h0000_1000, "second split burst should start at 0x1000");

        // A four-beat burst at 0xff8 would occupy 0xff8, 0xffc, 0x1000 and
        // 0x1004, crossing 0x1000. Issue two legal two-beat bursts instead.
        do_write(split_addr, first_len[7:0], "split-low");
        do_write(second_addr, 8'd1, "split-high");
        do_read (split_addr, first_len[7:0], "split-low");
        do_read (second_addr, 8'd1, "split-high");

        check(aw_xfers == 3, "three AW transactions expected");
        check(w_xfers == 8, "3 bursts with 4+2+2 W beats should give 8 transfers");
        check(b_xfers == 3, "one B response per write burst expected");
        check(ar_xfers == 3, "three AR transactions expected");
        check(r_xfers == 8, "3 bursts with 4+2+2 R beats should give 8 transfers");
        check(w_bursts == 3, "three WLAST boundaries expected");
        check(r_bursts == 3, "three RLAST boundaries expected");

        $display("TXN_COUNTS    AW=%0d W=%0d B=%0d AR=%0d R=%0d WLAST=%0d RLAST=%0d",
                 aw_xfers, w_xfers, b_xfers, ar_xfers, r_xfers,
                 w_bursts, r_bursts);
        if (errors == 0) begin
            $display("TB_RESULT: PASS checks=%0d errors=%0d", checks, errors);
        end else begin
            $display("TB_RESULT: FAIL checks=%0d errors=%0d", checks, errors);
            $fatal(1);
        end
        $finish;
    end

    initial begin
        #200000;
        $display("TB_RESULT: FAIL timeout");
        $fatal(1);
    end

endmodule
