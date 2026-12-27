`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_onehot_multiway_decoder.v
// 自校验测试平台：
//   1) 读入 scripts/gen_vectors.py 独立生成的向量（48 条），对拍 3→8 与 4→16
//      两个参数的 onehot_decoder 实例（全地址枚举 × en∈{0,1}，覆盖已映射、
//      未映射默认分支、使能关闭）；
//   2) 对 onehot0_check 做 8 位全空间穷举（256 个模式），期望由 TB 独立数 1 的个数；
//   3) 对 priority_encoder 做 8 位请求全空间穷举（256 个模式），期望由 TB 独立
//      扫描最低位 1；
//   4) 对非互斥优先级链对照 priority_chain_nonmutex 跑 8 个地址，统计多热地址数、
//      最大同时点亮的位数，并用 onehot0 检查器与 priority_encoder 分别演示
//      「判错」和「静默吞掉高位」两种后果。
// 所有期望值在 TB 内由独立算法给出，不复制 RTL 的表达式。
// -----------------------------------------------------------------------------
module tb_onehot_multiway_decoder;

    // ---------------- DUT: 3→8 与 4→16 译码器 ----------------
    reg         en3;
    reg  [2:0]  addr3;
    wire [7:0]  sel3;
    wire        hit3, miss3, onehot0_3;

    reg         en4;
    reg  [3:0]  addr4;
    wire [15:0] sel4;
    wire        hit4, miss4, onehot0_4;

    onehot_decoder #(.N(3), .MAPPED(8'b1011_0111)) dut3 (
        .en(en3), .addr(addr3), .sel(sel3),
        .hit(hit3), .miss(miss3), .onehot0(onehot0_3)
    );

    onehot_decoder #(.N(4), .MAPPED(16'hF0FF)) dut4 (
        .en(en4), .addr(addr4), .sel(sel4),
        .hit(hit4), .miss(miss4), .onehot0(onehot0_4)
    );

    // ---------------- onehot0 检查器（8 位穷举） ----------------
    reg  [7:0] chk_vec;
    wire       chk_oh;
    onehot0_check #(.W(8)) u_chk (.vec(chk_vec), .onehot0(chk_oh));

    // ---------------- 固定优先级编码器（8 位请求穷举） ----------------
    reg  [7:0] enc_req;
    wire [2:0] enc_idx;
    wire [7:0] enc_grant;
    wire       enc_valid;
    priority_encoder #(.N(3)) u_enc (
        .req(enc_req), .idx(enc_idx), .grant(enc_grant), .valid(enc_valid)
    );

    // ---------------- 非互斥优先级链对照 + 下游观察 ----------------
    reg        bad_en;
    reg  [2:0] bad_addr;
    wire [7:0] bad_sel;
    wire       bad_oh;
    wire [2:0] bad_idx;
    wire [7:0] bad_grant;
    wire       bad_valid;

    priority_chain_nonmutex #(.N(3)) u_bad (
        .en(bad_en), .addr(bad_addr), .sel(bad_sel)
    );
    onehot0_check #(.W(8)) u_bad_chk (.vec(bad_sel), .onehot0(bad_oh));
    priority_encoder #(.N(3)) u_bad_enc (
        .req(bad_sel), .idx(bad_idx), .grant(bad_grant), .valid(bad_valid)
    );

    // ---------------- 记分与统计 ----------------
    integer fd;
    integer rc;
    integer checks, fails, printed_err;
    integer vec_n3, vec_n4;
    integer disabled_n, disabled_zero_ok, mapped_n, unmapped_n;
    integer vec_onehot0_ok;
    integer chk_onehot0_n, chk_multihot_n;
    integer enc_valid_n, enc_grant_onehot0_n;
    integer multi_hot_addrs, max_pop, flagged, silent_wrong;

    integer kind, en_v, addr_v, hit_v, miss_v, oh_v;
    integer v, i, cnt, idx_exp, found;
    reg [15:0] sel_v;
    reg [8*128-1:0] line;
    reg [8*256-1:0] vecfile;

    initial begin
        en3 = 1'b0; addr3 = 3'd0;
        en4 = 1'b0; addr4 = 4'd0;
        chk_vec = 8'h00;
        enc_req = 8'h00;
        bad_en = 1'b0; bad_addr = 3'd0;

        checks = 0; fails = 0; printed_err = 0;
        vec_n3 = 0; vec_n4 = 0;
        disabled_n = 0; disabled_zero_ok = 0; mapped_n = 0; unmapped_n = 0;
        vec_onehot0_ok = 0;
        chk_onehot0_n = 0; chk_multihot_n = 0;
        enc_valid_n = 0; enc_grant_onehot0_n = 0;
        multi_hot_addrs = 0; max_pop = 0; flagged = 0; silent_wrong = 0;

        if (!$value$plusargs("VEC=%s", vecfile))
            vecfile = "vectors/onehot_decoder_vectors.txt";

        fd = $fopen(vecfile, "r");
        if (fd == 0) begin
            $display("FATAL cannot open vector file %0s", vecfile);
            $display("RESULT=FAIL checks=0 fails=1");
            $finish;
        end
        $display("TB_BEGIN vector_file=%0s", vecfile);

        // ================= 1) 向量对拍：3→8 与 4→16 =================
        while (!$feof(fd)) begin
            line = {8*128{1'b0}};
            if ($fgets(line, fd) != 0) begin
                rc = $sscanf(line, "%d %d %d %h %d %d %d",
                             kind, en_v, addr_v, sel_v, hit_v, miss_v, oh_v);
                if (rc == 7) begin
                    if (kind == 3) begin
                        en3 = (en_v != 0) ? 1'b1 : 1'b0;
                        addr3 = addr_v;
                        #1;
                        checks = checks + 1;
                        vec_n3 = vec_n3 + 1;
                        if ({sel3, hit3, miss3, onehot0_3} !==
                            {sel_v[7:0], hit_v[0], miss_v[0], oh_v[0]}) begin
                            fails = fails + 1;
                            if (printed_err < 12) begin
                                printed_err = printed_err + 1;
                                $display("MISMATCH kind=3 en=%0d addr=%0d got sel=%02h hit=%0d miss=%0d oh0=%0d exp sel=%02h hit=%0d miss=%0d oh0=%0d",
                                         en_v, addr_v, sel3, hit3, miss3, onehot0_3,
                                         sel_v[7:0], hit_v[0], miss_v[0], oh_v[0]);
                            end
                        end
                        if (en_v == 0 && sel3 == 8'h00) disabled_zero_ok = disabled_zero_ok + 1;
                    end else begin
                        en4 = (en_v != 0) ? 1'b1 : 1'b0;
                        addr4 = addr_v;
                        #1;
                        checks = checks + 1;
                        vec_n4 = vec_n4 + 1;
                        if ({sel4, hit4, miss4, onehot0_4} !==
                            {sel_v, hit_v[0], miss_v[0], oh_v[0]}) begin
                            fails = fails + 1;
                            if (printed_err < 12) begin
                                printed_err = printed_err + 1;
                                $display("MISMATCH kind=4 en=%0d addr=%0d got sel=%04h hit=%0d miss=%0d oh0=%0d exp sel=%04h hit=%0d miss=%0d oh0=%0d",
                                         en_v, addr_v, sel4, hit4, miss4, onehot0_4,
                                         sel_v, hit_v[0], miss_v[0], oh_v[0]);
                            end
                        end
                        if (en_v == 0 && sel4 == 16'h0000) disabled_zero_ok = disabled_zero_ok + 1;
                    end
                    if (en_v == 0) disabled_n = disabled_n + 1;
                    else if (hit_v[0]) mapped_n = mapped_n + 1;
                    else if (miss_v[0]) unmapped_n = unmapped_n + 1;
                    if (oh_v[0]) vec_onehot0_ok = vec_onehot0_ok + 1;
                end
            end
        end
        $fclose(fd);
        $display("PHASE vectors: vec_n3=%0d vec_n4=%0d disabled=%0d disabled_zero=%0d mapped=%0d unmapped=%0d onehot0_ok=%0d",
                 vec_n3, vec_n4, disabled_n, disabled_zero_ok, mapped_n, unmapped_n, vec_onehot0_ok);

        // ================= 2) onehot0_check 8 位全空间穷举 =================
        for (v = 0; v < 256; v = v + 1) begin
            chk_vec = v;
            #1;
            checks = checks + 1;
            cnt = 0;
            for (i = 0; i < 8; i = i + 1)
                if (chk_vec[i]) cnt = cnt + 1;
            if (chk_oh !== (cnt <= 1)) begin
                fails = fails + 1;
                if (printed_err < 12) begin
                    printed_err = printed_err + 1;
                    $display("MISMATCH checker vec=%02h got onehot0=%0d exp=%0d", chk_vec, chk_oh, (cnt <= 1));
                end
            end
            if (chk_oh) chk_onehot0_n = chk_onehot0_n + 1;
            else        chk_multihot_n = chk_multihot_n + 1;
        end
        $display("PHASE onehot0_check_exhaustive: patterns=256 onehot0=%0d multi_hot=%0d",
                 chk_onehot0_n, chk_multihot_n);

        // ================= 3) priority_encoder 8 位请求穷举 =================
        for (v = 0; v < 256; v = v + 1) begin
            enc_req = v;
            #1;
            checks = checks + 1;
            idx_exp = 0;
            found = 0;
            for (i = 0; i < 8; i = i + 1) begin
                if (!found && enc_req[i]) begin
                    idx_exp = i;
                    found = 1;
                end
            end
            if (enc_idx !== idx_exp ||
                enc_valid !== (found != 0) ||
                enc_grant !== (found ? (8'b0000_0001 << idx_exp) : 8'h00)) begin
                fails = fails + 1;
                if (printed_err < 12) begin
                    printed_err = printed_err + 1;
                    $display("MISMATCH encoder req=%02h got idx=%0d grant=%02h valid=%0d exp idx=%0d grant=%02h valid=%0d",
                             enc_req, enc_idx, enc_grant, enc_valid,
                             idx_exp, (found ? (8'b0000_0001 << idx_exp) : 8'h00), (found != 0));
                end
            end
            if (enc_valid) enc_valid_n = enc_valid_n + 1;
            // grant 恒为 0 或恰好一位为 1
            if ((enc_grant & (enc_grant - 8'h01)) == 8'h00) enc_grant_onehot0_n = enc_grant_onehot0_n + 1;
        end
        $display("PHASE priority_encoder_exhaustive: patterns=256 valid=%0d invalid=%0d grant_onehot0=%0d",
                 enc_valid_n, 256 - enc_valid_n, enc_grant_onehot0_n);

        // ================= 4) 非互斥优先级链：多热错误对照 =================
        // 使能关闭时对照模块也应全 0
        bad_en = 1'b0; bad_addr = 3'd3; #1;
        checks = checks + 1;
        if (bad_sel !== 8'h00) begin fails = fails + 1; $display("MISMATCH contrast en=0 sel=%02h", bad_sel); end

        bad_en = 1'b1;
        for (v = 0; v < 8; v = v + 1) begin
            bad_addr = v;
            #1;
            cnt = 0;
            for (i = 0; i < 8; i = i + 1)
                if (bad_sel[i]) cnt = cnt + 1;
            if (cnt > 1) multi_hot_addrs = multi_hot_addrs + 1;
            if (cnt > max_pop) max_pop = cnt;
            if (!bad_oh) flagged = flagged + 1;
            if (bad_idx !== v) silent_wrong = silent_wrong + 1;
            checks = checks + 2;
            // 期望：addr=0 恰好一位（popcount=1），addr>=1 全部多热（popcount>=2）
            if ((cnt > 1) !== (v >= 1)) fails = fails + 1;
            // 期望：把多热结果送进低索引优先编码器，addr>=1 时索引静默错成 0
            if ((bad_idx !== v) !== (v >= 1)) fails = fails + 1;
            $display("CONTRAST addr=%0d sel=%02h popcount=%0d onehot0=%0d enc_idx=%0d exp_idx=%0d",
                     v, bad_sel, cnt, bad_oh, bad_idx, v);
        end
        $display("PHASE contrast_nonmutex: addrs=8 multi_hot_addrs=%0d max_popcount=%0d flagged_multi_hot=%0d silent_wrong_index=%0d",
                 multi_hot_addrs, max_pop, flagged, silent_wrong);

        // ================= 汇总断言 =================
        if (disabled_zero_ok !== disabled_n) fails = fails + 1;
        if (multi_hot_addrs !== 7 || max_pop !== 8 || flagged !== 7 || silent_wrong !== 7) fails = fails + 1;
        if (chk_onehot0_n !== 9 || chk_multihot_n !== 247) fails = fails + 1;
        if (enc_valid_n !== 255 || enc_grant_onehot0_n !== 256) fails = fails + 1;

        if ((checks == 0) || (fails != 0)) begin
            $display("TB_DONE checks=%0d fails=%0d vec_n3=%0d vec_n4=%0d disabled=%0d mapped=%0d unmapped=%0d multi_hot_addrs=%0d silent_wrong_index=%0d",
                     checks, fails, vec_n3, vec_n4, disabled_n, mapped_n, unmapped_n,
                     multi_hot_addrs, silent_wrong);
            $display("RESULT=FAIL checks=%0d fails=%0d", checks, fails);
        end else begin
            $display("TB_DONE checks=%0d fails=%0d vec_n3=%0d vec_n4=%0d disabled=%0d mapped=%0d unmapped=%0d multi_hot_addrs=%0d silent_wrong_index=%0d",
                     checks, fails, vec_n3, vec_n4, disabled_n, mapped_n, unmapped_n,
                     multi_hot_addrs, silent_wrong);
            $display("RESULT=PASS checks=%0d fails=0 vec_n3=%0d vec_n4=%0d disabled=%0d mapped=%0d unmapped=%0d multi_hot_addrs=%0d silent_wrong_index=%0d",
                     checks, vec_n3, vec_n4, disabled_n, mapped_n, unmapped_n,
                     multi_hot_addrs, silent_wrong);
        end
        $finish;
    end
endmodule
