`timescale 1ns/1ps

module tb_lfsr4;
    localparam integer MAX_STEPS = 16;
    localparam integer REF_WORDS = 16 * (MAX_STEPS + 1);

    reg        clk = 1'b0;
    reg        rst_n = 1'b1;
    reg  [3:0] init_state = 4'b0000;
    reg        alt_nonprimitive = 1'b0;
    wire [3:0] q;

    reg [3:0]  history [0:MAX_STEPS];
    reg [3:0]  ref_states [0:REF_WORDS-1];
    reg [63:0] ref_meta [0:15];
    string scope;
    string seeds_csv_path;
    string rings_csv_path;
    integer seeds_fd;
    integer rings_fd;
    integer errors = 0;
    integer state_checks = 0;
    integer seed_checks = 0;
    integer config_count = 0;

    lfsr4 dut (
        .clk(clk),
        .rst_n(rst_n),
        .init_state(init_state),
        .alt_nonprimitive(alt_nonprimitive),
        .q(q)
    );

    always #5 clk = ~clk;

    function automatic integer popcount16(input reg [15:0] mask);
        integer bit_index;
        begin
            popcount16 = 0;
            for (bit_index = 0; bit_index < 16; bit_index = bit_index + 1)
                popcount16 = popcount16 + mask[bit_index];
        end
    endfunction

    task automatic compare_meta(
        input string config_name,
        input integer seed,
        input string field_name,
        input integer expected,
        input integer actual,
        input integer is_mask
    );
        begin
            seed_checks = seed_checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                if (is_mask != 0)
                    $display("MISMATCH config=%s seed=%0d field=%s expected=%04h actual=%04h",
                             config_name, seed, field_name, expected[15:0], actual[15:0]);
                else
                    $display("MISMATCH config=%s seed=%0d field=%s expected=%0d actual=%0d",
                             config_name, seed, field_name, expected, actual);
            end
        end
    endtask

    task automatic run_config(input integer config_id);
        string config_name;
        integer seed;
        integer step;
        integer old_step;
        integer index;
        integer first_repeat;
        integer transient_length;
        integer period;
        integer ring_id;
        integer members;
        integer max_period;
        integer nonzero_rings;
        integer total_rings;
        integer errors_before;
        reg [15:0] visited_mask;
        reg [15:0] cycle_mask;
        reg [15:0] ring_seen;
        reg [63:0] meta;
        string path_text;
        begin
            if (config_id == 0) begin
                config_name = "primitive";
                alt_nonprimitive = 1'b0;
                $readmemh("build/primitive-states.memh", ref_states);
                $readmemh("build/primitive-meta.memh", ref_meta);
            end else begin
                config_name = "nonprimitive";
                alt_nonprimitive = 1'b1;
                $readmemh("build/nonprimitive-states.memh", ref_states);
                $readmemh("build/nonprimitive-meta.memh", ref_meta);
            end
            config_count = config_count + 1;
            ring_seen = 16'h0000;
            max_period = 0;
            nonzero_rings = 0;
            total_rings = 0;
            errors_before = errors;

            for (seed = 0; seed < 16; seed = seed + 1) begin
                init_state = seed;
                rst_n = 1'b0;
                first_repeat = -1;
                transient_length = -1;
                visited_mask = 16'h0000;
                cycle_mask = 16'h0000;
                ring_id = -1;
                #2;

                history[0] = q;
                state_checks = state_checks + 1;
                $display("STATE config=%s seed=%0d step=0 value=%0d", config_name, seed, q);
                if (q !== ref_states[seed * (MAX_STEPS + 1)]) begin
                    errors = errors + 1;
                    $display("MISMATCH config=%s seed=%0d step=0 field=state expected=%0d actual=%0d",
                             config_name, seed, ref_states[seed * (MAX_STEPS + 1)], q);
                end
                @(negedge clk);
                rst_n = 1'b1;

                for (step = 1; step <= MAX_STEPS; step = step + 1) begin
                    @(posedge clk);
                    #1;
                    history[step] = q;
                    state_checks = state_checks + 1;
                    $display("STATE config=%s seed=%0d step=%0d value=%0d", config_name, seed, step, q);
                    if (q !== ref_states[seed * (MAX_STEPS + 1) + step]) begin
                        errors = errors + 1;
                        $display("MISMATCH config=%s seed=%0d step=%0d field=state expected=%0d actual=%0d",
                                 config_name, seed, step,
                                 ref_states[seed * (MAX_STEPS + 1) + step], q);
                    end
                    for (old_step = 0; old_step < step; old_step = old_step + 1) begin
                        if ((first_repeat < 0) && (history[old_step] == q)) begin
                            first_repeat = step;
                            transient_length = old_step;
                        end
                    end
                    if (first_repeat >= 0)
                        step = MAX_STEPS + 1;
                end

                if (first_repeat < 0)
                    $fatal(1, "no repeated state within 16 steps");
                for (index = 0; index < first_repeat; index = index + 1)
                    visited_mask[history[index]] = 1'b1;
                ring_id = 15;
                path_text = "";
                for (index = 0; index < first_repeat; index = index + 1) begin
                    if (index >= transient_length) begin
                        cycle_mask[history[index]] = 1'b1;
                        if (history[index] < ring_id)
                            ring_id = history[index];
                    end
                    if (index == 0)
                        path_text = $sformatf("%01h", history[index]);
                    else
                        path_text = $sformatf("%s;%01h", path_text, history[index]);
                end
                period = first_repeat - transient_length;
                meta = ref_meta[seed];
                compare_meta(config_name, seed, "first_repeat", meta[7:0], first_repeat, 0);
                compare_meta(config_name, seed, "transient", meta[15:8], transient_length, 0);
                compare_meta(config_name, seed, "period", meta[23:16], period, 0);
                compare_meta(config_name, seed, "ring_id", meta[31:24], ring_id, 0);
                compare_meta(config_name, seed, "cycle_mask", meta[47:32], cycle_mask, 1);
                compare_meta(config_name, seed, "visited_mask", meta[63:48], visited_mask, 1);

                $display("SEED config=%s seed=%0d first_repeat=%0d transient=%0d period=%0d ring_id=%0d cycle_mask=%04h visited_mask=%04h path=%s",
                         config_name, seed, first_repeat, transient_length, period,
                         ring_id, cycle_mask, visited_mask, path_text);
                $fdisplay(seeds_fd, "%s,%0d,%0d,%0d,%0d,%0d,%04h,%04h,%s",
                          config_name, seed, first_repeat, transient_length, period,
                          ring_id, cycle_mask, visited_mask, path_text);

                if (!ring_seen[ring_id]) begin
                    ring_seen[ring_id] = 1'b1;
                    members = popcount16(cycle_mask);
                    total_rings = total_rings + 1;
                    if (ring_id != 0)
                        nonzero_rings = nonzero_rings + 1;
                    $display("RING config=%s id=%0d period=%0d members=%0d mask=%04h",
                             config_name, ring_id, period, members, cycle_mask);
                    $fdisplay(rings_fd, "%s,%0d,%0d,%0d,%04h",
                              config_name, ring_id, period, members, cycle_mask);
                end
                if ((seed != 0) && (period > max_period))
                    max_period = period;
            end
            $display("CONFIG_SUMMARY config=%s seeds=16 nonzero_rings=%0d rings=%0d max_period=%0d errors=%0d",
                     config_name, nonzero_rings, total_rings, max_period, errors - errors_before);
        end
    endtask

    initial begin
        if (!$value$plusargs("SCOPE=%s", scope))
            $fatal(1, "SCOPE=all or SCOPE=primitive is required");
        if (!$value$plusargs("CSV=%s", seeds_csv_path))
            $fatal(1, "CSV output path is required");
        if (!$value$plusargs("RINGS=%s", rings_csv_path))
            $fatal(1, "RINGS output path is required");
        seeds_fd = $fopen(seeds_csv_path, "w");
        rings_fd = $fopen(rings_csv_path, "w");
        if ((seeds_fd == 0) || (rings_fd == 0))
            $fatal(1, "cannot open CSV output");
        $fdisplay(seeds_fd, "config,seed,first_repeat,transient,period,ring_id,cycle_mask,visited_mask,path");
        $fdisplay(rings_fd, "config,ring_id,period,members,cycle_mask");

        if (scope == "all") begin
            $display("CONFIG scope=all configs=2 seeds_per_config=16 width=4 max_steps=16");
            run_config(0);
            run_config(1);
        end else if (scope == "primitive") begin
            $display("CONFIG scope=primitive configs=1 seeds_per_config=16 width=4 max_steps=16");
            run_config(0);
        end else begin
            $fatal(1, "unknown SCOPE=%s", scope);
        end
        $fclose(seeds_fd);
        $fclose(rings_fd);

        if (errors != 0) begin
            $display("TEST_FAIL scope=%s configs=%0d seeds=%0d state_checks=%0d seed_checks=%0d errors=%0d",
                     scope, config_count, config_count * 16, state_checks, seed_checks, errors);
            $fatal(1, "polynomial reference mismatch");
        end
        $display("TEST_PASS scope=%s configs=%0d seeds=%0d state_checks=%0d seed_checks=%0d errors=0",
                 scope, config_count, config_count * 16, state_checks, seed_checks);
        $finish;
    end
endmodule
