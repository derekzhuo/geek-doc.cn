// testbench 顶层：同一个一级流水 sink，三种事务对象管理策略，
// 由 plusarg +MODE=NEW|POOL|RING 切换；事务流由固定种子 RNG 确定，
// 三种模式必须产出相同的事务级与管脚级双校验和。
`include "tb_pkg.sv"

module tb_top;
    import tb_pkg::*;

    logic clk /* verilator public */;
    logic rst_n;
    int   done /* verilator public */ = 0;

    localparam int ID_W   = 32;
    localparam int ADDR_W = 32;
    localparam int LEN_W  = 16;

    logic              in_valid;
    logic [ID_W-1:0]   in_id;
    logic [ADDR_W-1:0] in_addr;
    logic [LEN_W-1:0]  in_len;
    logic              in_op;
    logic              out_valid;
    logic [ID_W-1:0]   out_id;
    logic [ADDR_W-1:0] out_addr;
    logic [LEN_W-1:0]  out_len;
    logic              out_op;

    sink #(.ID_W(ID_W), .ADDR_W(ADDR_W), .LEN_W(LEN_W)) u_sink (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .in_id(in_id), .in_addr(in_addr),
        .in_len(in_len), .in_op(in_op),
        .out_valid(out_valid), .out_id(out_id), .out_addr(out_addr),
        .out_len(out_len), .out_op(out_op)
    );

    string  mode   = "NEW";
    int     txns   = 2000000;
    int     pool_k = 16;
    int     inject = -1;

    Rng        rng;
    NewDriver  drv_new;
    PoolDriver drv_pool;
    RingDriver drv_ring;

    // 在途事务队列：句柄与槽位并行入队，监测到对应输出后归还
    Transaction in_flight_tx[$];
    int         in_flight_slot[$];

    int         issued    = 0;
    int         monitored = 0;
    int         phase     = 0;   // 0 复位 / 1 驱动 / 2 排空 / 3 收尾
    int         drain_cnt = 0;
    bit [63:0]  sb_checksum;     // 事务全字段校验和（含 payload）
    bit [63:0]  pin_checksum;    // DUT 输出管脚校验和

    initial begin
        void'($value$plusargs("MODE=%s", mode));
        void'($value$plusargs("TXNS=%d", txns));
        void'($value$plusargs("POOL=%d", pool_k));
        void'($value$plusargs("INJECT=%d", inject));

        rng      = new(32'h12345678);
        drv_new  = new();
        drv_pool = new(pool_k);
        drv_ring = new(pool_k);
        sb_checksum  = FNV_OFFSET;
        pin_checksum = FNV_OFFSET;
    end

    always @(negedge clk) begin
        // 复位阶段
        if (phase == 0) begin
            rst_n    <= 1'b0;
            in_valid <= 1'b0;
            in_id    <= '0;
            in_addr  <= '0;
            in_len   <= '0;
            in_op    <= 1'b0;
            phase    <= 1;
        end else if (phase == 1) begin
            rst_n <= 1'b1;
            if (issued < txns) begin
                Transaction tx;
                int slot = -1;
                if (mode == "NEW")
                    tx = drv_new.get(rng, issued);
                else if (mode == "POOL")
                    tx = drv_pool.get(rng, issued, slot);
                else
                    tx = drv_ring.get(rng, issued, slot);

                // 阴性对照：在固定 id 上翻转一个 payload 比特，三种模式应同步变化
                if (issued == inject)
                    tx.m_payload[0] ^= 32'h00000001;

                in_valid <= 1'b1;
                in_id    <= tx.m_id;
                in_addr  <= tx.m_addr;
                in_len   <= tx.m_len;
                in_op    <= tx.m_op;
                in_flight_tx.push_back(tx);
                in_flight_slot.push_back(slot);
                issued++;
            end else begin
                in_valid <= 1'b0;
                phase    <= 2;
            end
        end

        // 监测一级流水输出：折叠管脚校验和，并对在途对象做全字段对账后归还
        if (phase == 2 || (phase == 1 && issued > 0)) begin
            if (out_valid) begin
                Transaction tx;
                int slot;
                bit [63:0] h_before;
                pin_checksum = fnv_word(pin_checksum, out_id);
                pin_checksum = fnv_word(pin_checksum, out_addr);
                pin_checksum = fnv_word(pin_checksum, {15'h0, out_op, out_len});

                tx   = in_flight_tx.pop_front();
                slot = in_flight_slot.pop_front();
                // 管脚字段与事务对象必须一致，否则直接报错
                if (out_id != tx.m_id || out_addr != tx.m_addr ||
                    out_len != tx.m_len || out_op != tx.m_op)
                    $error("pin/transaction mismatch at monitored=%0d id=%0d", monitored, tx.m_id);
                h_before    = sb_checksum;
                sb_checksum = tx.fold(sb_checksum);
                if (h_before == sb_checksum) $error("checksum did not evolve");
                monitored++;

                if (mode == "NEW")
                    drv_new.put(tx);
                else if (mode == "POOL")
                    drv_pool.put(slot);
                else
                    drv_ring.put(slot);
            end
        end

        if (phase == 2) begin
            drain_cnt++;
            if (monitored == txns) begin
                phase <= 3;
            end else if (drain_cnt > 16) begin
                $error("drain timeout: monitored=%0d txns=%0d", monitored, txns);
                phase <= 3;
            end
        end

        if (phase == 3) begin
            if (monitored != txns)
                $error("lost transactions: monitored=%0d txns=%0d", monitored, txns);
            $display("RESULT mode=%0s txns=%0d pool_k=%0d inject=%0d ctor=%0d reinit=%0d issues=%0d gets=%0d puts=%0d wraps=%0d monitored=%0d sb_checksum=0x%016h pin_checksum=0x%016h",
                     mode, txns, pool_k, inject,
                     Transaction::s_ctor, Transaction::s_reinit,
                     drv_new.m_issues + drv_ring.m_issues,
                     drv_pool.m_gets, drv_pool.m_puts, drv_ring.m_wraps,
                     monitored, sb_checksum, pin_checksum);
            done = 1;
            $finish;
        end
    end

endmodule
