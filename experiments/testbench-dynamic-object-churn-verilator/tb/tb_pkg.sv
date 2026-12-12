// testbench 事务包：真实 SystemVerilog class、new 与对象复用策略。
// 三种 driver 处理同一条确定性事务流，差异只在 Transaction 对象从哪里来、
// 用完后如何归还；字段生成与对账逻辑对三种策略完全共享。
package tb_pkg;

    localparam int PAYLOAD_WORDS = 8;

    // FNV-1a 64 位校验和参数
    localparam bit [63:0] FNV_OFFSET = 64'hcbf29ce484222325;
    localparam bit [63:0] FNV_PRIME  = 64'h00000100000001b3;

    function automatic bit [63:0] fnv_word(bit [63:0] h, bit [31:0] word);
        /* verilator lint_off WIDTHEXPAND */
        for (int b = 0; b < 4; b++) begin
            h ^= word[8*b +: 8];   // 字节零扩展到 64 位是 FNV-1a 定义的一部分
            h *= FNV_PRIME;
        end
        /* verilator lint_on WIDTHEXPAND */
        return h;
    endfunction

    // 固定种子 xorshift32，三种 driver 共用同一个实例，保证事务流逐笔相同
    class Rng;
        int m_state;
        function new(int seed);
            m_state = seed;
        endfunction
        function int next();
            int x = m_state;
            x ^= (x << 13);
            x ^= (x >>> 17);
            x ^= (x << 5);
            m_state = x;
            return x;
        endfunction
    endclass

    class Transaction;
        // 全类共享的构造与复用计数，用来对分配压力记账
        static int s_ctor   = 0;
        static int s_reinit = 0;

        int           m_id;
        bit [31:0]    m_addr;
        bit [15:0]    m_len;
        bit           m_op;
        bit [31:0]    m_payload[];
        bit [31:0]    m_crc;

        // 静态工厂：跨类构造只能经工厂发起，裸 new 只构造当前类
        static function Transaction make_blank(int id);
            Transaction t = new(id, null);
            return t;
        endfunction

        static function Transaction make(int id, Rng r);
            Transaction t = new(id, r);
            return t;
        endfunction

        // r 为 null 时只申请 payload 存储、不消费确定性 RNG 流，
        // 供池化与固定槽位路径在构造期预分配对象
        function new(int id, Rng r = null);
            int lv;
            s_ctor++;
            m_id  = id;
            m_payload = new[PAYLOAD_WORDS];
            if (r != null) this.configure(id, r);
        endfunction

        // 复用路径只重写字段，不再申请 payload 数组
        function void configure(int id, Rng r);
            int lv;
            s_reinit++;
            m_id   = id;
            m_addr = r.next();
            lv     = r.next();
            m_len  = lv[15:0] + 16'd1;
            lv     = r.next();
            m_op   = lv[0];
            m_crc  = 32'h811c9dc5;
            for (int i = 0; i < PAYLOAD_WORDS; i++) begin
                m_payload[i] = r.next();
                m_crc ^= m_payload[i] + (32'(i) * 32'h9e3779b9);
            end
        endfunction

        function bit [63:0] fold(bit [63:0] h);
            h = fnv_word(h, m_id);
            h = fnv_word(h, m_addr);
            h = fnv_word(h, {15'h0, m_op, m_len});
            h = fnv_word(h, m_crc);
            for (int i = 0; i < PAYLOAD_WORDS; i++)
                h = fnv_word(h, m_payload[i]);
            return h;
        endfunction
    endclass

    // 策略一：每包 new，用完丢弃句柄，交给仿真器管理动态对象
    class NewDriver;
        int m_issues = 0;

        function Transaction get(Rng r, int id);
            m_issues++;
            return Transaction::make(id, r);
        endfunction

        function void put(Transaction tx);
            tx = null;
        endfunction
    endclass

    // 策略二：池化复用，构造期一次性 new 出 K 个对象，free list 管理空槽
    class PoolDriver;
        Transaction m_pool[];
        int         m_free_q[$];
        int         m_gets = 0;
        int         m_puts = 0;

        function new(int capacity);
            m_pool = new[capacity];
            for (int i = 0; i < capacity; i++) begin
                m_pool[i] = Transaction::make_blank(i);
                m_free_q.push_back(i);
            end
        endfunction

        function Transaction get(Rng r, int id, output int slot);
            slot = m_free_q.pop_front();
            m_pool[slot].configure(id, r);
            m_gets++;
            return m_pool[slot];
        endfunction

        function void put(int slot);
            m_free_q.push_back(slot);
            m_puts++;
        endfunction
    endclass

    // 策略三：固定槽位 ring，K 个对象按轮转下标原地覆盖，无 free list
    class RingDriver;
        Transaction m_pool[];
        int         m_next   = 0;
        int         m_wraps  = 0;
        int         m_issues = 0;

        function new(int capacity);
            m_pool = new[capacity];
            for (int i = 0; i < capacity; i++)
                m_pool[i] = Transaction::make_blank(i);
        endfunction

        function Transaction get(Rng r, int id, output int slot);
            slot = m_next;
            m_pool[slot].configure(id, r);
            m_next++;
            m_issues++;
            if (m_next == m_pool.size()) begin
                m_next = 0;
                m_wraps++;
            end
            return m_pool[slot];
        endfunction

        function void put(int slot);
            // 固定槽位无需归还，下一轮转直接覆盖
        endfunction
    endclass

endpackage
