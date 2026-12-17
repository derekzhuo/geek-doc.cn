`timescale 1ns/1ps

module tb_piso_stream #(
    parameter int WIDTH      = 8,
    parameter int LSB_FIRST  = 0,
    parameter int FAULT_MODE = 0,
    parameter int NFRAMES    = 24
);

    localparam int MAX_BITS = NFRAMES * WIDTH;
    localparam int MAX_CYCLES = 20000;

    logic clk = 0;
    logic rst_n = 0;
    logic in_valid = 0;
    logic in_ready;
    logic [WIDTH-1:0] in_data = '0;
    logic out_valid;
    logic out_ready = 0;
    logic out_bit;

    logic expected_bits [0:MAX_BITS-1];
    int exp_tail = 0;
    int exp_head = 0;
    int accepted_frames = 0;
    int output_bits = 0;
    int errors = 0;
    int stall_cycles = 0;
    int back_to_back = 0;
    int checks = 0;
    int cycles = 0;

    logic previous_stall = 0;
    logic previous_bit = 0;
    logic previous_valid = 0;
    logic in_fire = 0;

    logic [31:0] rng_state;
    logic [31:0] seed_value;

    always #5 clk = ~clk;

    piso_stream #(
        .WIDTH(WIDTH),
        .LSB_FIRST(LSB_FIRST),
        .FAULT_MODE(FAULT_MODE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_bit(out_bit)
    );

    function automatic logic expected_bit(input logic [WIDTH-1:0] data, input int index);
        if (LSB_FIRST)
            return data[index];
        else
            return data[WIDTH-1-index];
    endfunction

    task automatic fail(input string message);
        errors++;
        if (errors <= 12)
            $display("[FAIL] cycle=%0d %s", cycles, message);
    endtask

    initial begin
        if (!$value$plusargs("SEED=%h", rng_state))
            rng_state = 32'h193a74bd;
        if (rng_state == 0 || (^rng_state) === 1'bx)
            rng_state = 32'h193a74bd;
        seed_value = rng_state;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1;

        while (cycles < MAX_CYCLES) begin
            @(negedge clk);

            rng_state = rng_state ^ (rng_state << 13);
            rng_state = rng_state ^ (rng_state >> 17);
            rng_state = rng_state ^ (rng_state << 5);

            if (in_fire || !in_valid) begin
                if (accepted_frames < NFRAMES && rng_state[2:0] != 0) begin
                    in_valid = 1;
                    in_data = rng_state[WIDTH-1:0] ^ accepted_frames;
                end else begin
                    in_valid = 0;
                end
            end

            rng_state = rng_state ^ (rng_state << 13);
            rng_state = rng_state ^ (rng_state >> 17);
            rng_state = rng_state ^ (rng_state << 5);
            out_ready = (rng_state[3:0] < 11);

            #1;
            in_fire = in_valid && in_ready;

            if (previous_stall) begin
                checks++;
                if (!out_valid || out_bit !== previous_bit)
                    fail("output changed while out_valid && !out_ready");
            end

            if (out_valid && !out_ready) begin
                previous_stall = 1;
                previous_bit = out_bit;
                previous_valid = out_valid;
                stall_cycles++;
            end else begin
                previous_stall = 0;
                previous_bit = out_bit;
                previous_valid = out_valid;
            end

            if (in_fire && out_valid && out_ready && exp_head == exp_tail - 1)
                back_to_back++;

            if (out_valid && out_ready) begin
                checks++;
                if (exp_head >= exp_tail) begin
                    fail("output handshake without an expected bit");
                end else begin
                    if (out_bit !== expected_bits[exp_head]) begin
                        $display("       got=%0b expected=%0b bit_index=%0d",
                            out_bit, expected_bits[exp_head], exp_head);
                        fail("serial bit mismatch");
                    end
                    exp_head++;
                    output_bits++;
                end
            end

            if (in_fire) begin
                for (int bit_index = 0; bit_index < WIDTH; bit_index++) begin
                    expected_bits[exp_tail] = expected_bit(in_data, bit_index);
                    exp_tail++;
                end
                accepted_frames++;
            end

            cycles++;
            @(posedge clk);

            if (accepted_frames == NFRAMES && output_bits == MAX_BITS)
                break;
        end

        repeat (4) begin
            @(negedge clk);
            in_valid = 0;
            out_ready = 1;
            #1;
            if (out_valid) begin
                checks++;
                fail("out_valid remains high after all expected bits were consumed");
            end
            @(posedge clk);
        end

        if (accepted_frames != NFRAMES) begin
            $display("[FAIL] accepted_frames=%0d expected=%0d", accepted_frames, NFRAMES);
            errors++;
        end
        if (output_bits != MAX_BITS) begin
            $display("[FAIL] output_bits=%0d expected=%0d", output_bits, MAX_BITS);
            errors++;
        end
        if (exp_head != exp_tail) begin
            $display("[FAIL] expected queue not drained head=%0d tail=%0d", exp_head, exp_tail);
            errors++;
        end
        if (stall_cycles == 0) begin
            $display("[FAIL] no backpressure cycle was exercised");
            errors++;
        end
        if (back_to_back == 0) begin
            $display("[FAIL] no back-to-back frame acceptance was exercised");
            errors++;
        end

        $display("CONFIG WIDTH=%0d LSB_FIRST=%0d FAULT_MODE=%0d SEED=%08x",
            WIDTH, LSB_FIRST, FAULT_MODE, seed_value);
        $display("SUMMARY frames=%0d output_bits=%0d stall_cycles=%0d back_to_back=%0d checks=%0d errors=%0d cycles=%0d",
            accepted_frames, output_bits, stall_cycles, back_to_back, checks, errors, cycles);

        if (errors == 0) begin
            $display("RESULT PASS");
            $finish;
        end else begin
            $display("RESULT FAIL errors=%0d", errors);
            $fatal(1, "test failed");
        end
    end

endmodule
