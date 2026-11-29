`timescale 1ns/1ps

module tb_cascade_counter;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic load = 1'b0;
    logic en = 1'b0;
    logic [7:0] load_value = 8'h00;
    logic [3:0] low_count;
    logic [3:0] high_count;
    logic high_enable;
    logic terminal_count;

    logic [9:0] stimulus [0:276];
    string stimulus_path;
    string csv_path;
    string phase_name;
    integer csv_fd;
    integer index;
    integer id;
    integer errors = 0;
    integer state_mismatches = 0;
    integer high_flip_mismatches = 0;
    integer period_errors = 0;
    integer period_state_mismatches = 0;
    integer period_enabled_edges = 0;
    integer period_high_flips = 0;
    integer period_low_wraps = 0;

    logic [3:0] ref_low = 4'h0;
    logic [3:0] ref_high = 4'h0;
    logic [7:0] ref_before;
    logic [7:0] actual_before;
    logic [7:0] actual_after;
    logic sampled_high_enable;
    logic sampled_terminal_count;
    logic expected_high_flip;
    logic actual_high_flip;
    logic high_flip_ok;
    logic q_match;
    logic row_ok;

    cascade_counter dut (
        .clk(clk),
        .rst_n(rst_n),
        .load(load),
        .en(en),
        .load_value(load_value),
        .low_count(low_count),
        .high_count(high_count),
        .high_enable(high_enable),
        .terminal_count(terminal_count)
    );

    always #5 clk = ~clk;

    task run_step(input integer vector_index);
        begin
            id = vector_index + 1;
            if (id < 22)
                phase_name = "DIRECTED";
            else
                phase_name = "PERIOD";
            @(negedge clk);
            load = stimulus[vector_index][9];
            en = stimulus[vector_index][8];
            load_value = stimulus[vector_index][7:0];
            #1;

            ref_before = {ref_high, ref_low};
            actual_before = {high_count, low_count};
            sampled_high_enable = high_enable;
            sampled_terminal_count = terminal_count;
            expected_high_flip = !load && en && (ref_low == 4'hf);

            if (load) begin
                ref_low = load_value[3:0];
                ref_high = load_value[7:4];
            end else if (en) begin
                if (ref_low == 4'hf) begin
                    ref_low = 4'h0;
                    ref_high = ref_high + 1'b1;
                end else begin
                    ref_low = ref_low + 1'b1;
                end
            end

            @(posedge clk);
            #1;
            actual_after = {high_count, low_count};
            actual_high_flip = high_count != actual_before[7:4];
            high_flip_ok = load || (actual_high_flip == expected_high_flip);
            q_match = actual_after === {ref_high, ref_low};
            row_ok = q_match && high_flip_ok;

            if (!q_match)
                state_mismatches = state_mismatches + 1;
            if (!high_flip_ok)
                high_flip_mismatches = high_flip_mismatches + 1;
            if (!row_ok)
                errors = errors + 1;

            if (id >= 22) begin
                period_enabled_edges = period_enabled_edges + 1;
                if (actual_high_flip)
                    period_high_flips = period_high_flips + 1;
                if ((actual_before[3:0] == 4'hf) && (actual_after[3:0] == 4'h0))
                    period_low_wraps = period_low_wraps + 1;
                if (!row_ok)
                    period_errors = period_errors + 1;
                if (!q_match)
                    period_state_mismatches = period_state_mismatches + 1;
            end

            $fdisplay(csv_fd,
                "%0d,%s,%0d,%0d,%02h,%02h,%02h,%02h,%0d,%0d,%0d,%0d,%0d,%0d",
                id, phase_name, load, en, load_value,
                actual_before, actual_after, {ref_high, ref_low},
                sampled_high_enable, sampled_terminal_count,
                expected_high_flip, actual_high_flip, q_match, row_ok);

            if ((id < 22) || !row_ok) begin
                $display("TRACE id=%0d phase=%s before=%02h after=%02h expected=%02h high_en=%0d tc=%0d high_flip_exp=%0d high_flip_act=%0d row_ok=%0d",
                    id, phase_name, actual_before,
                    actual_after, {ref_high, ref_low}, sampled_high_enable,
                    sampled_terminal_count, expected_high_flip,
                    actual_high_flip, row_ok);
            end
        end
    endtask

    initial begin
        if (!$value$plusargs("STIMULUS=%s", stimulus_path))
            stimulus_path = "build/stimulus.hex";
        if (!$value$plusargs("CSV=%s", csv_path))
            csv_path = "results/actual.csv";
        $readmemh(stimulus_path, stimulus);
        csv_fd = $fopen(csv_path, "w");
        if (csv_fd == 0)
            $fatal(1, "cannot open CSV output");
        $fdisplay(csv_fd,
            "id,phase,load,en,stimulus,actual_before,actual_after,expected_after,high_en_sample,tc_sample,high_flip_expected,high_flip_actual,q_match,row_ok");

        repeat (2) @(posedge clk);
        #1 rst_n = 1'b1;

        for (index = 0; index < 277; index = index + 1)
            run_step(index);

        $display("PERIOD_CHECK modulus=256 enabled_edges=%0d high_flips=%0d low_wraps=%0d returned=%0d phase_errors=%0d state_mismatches=%0d",
            period_enabled_edges, period_high_flips, period_low_wraps,
            (actual_after == 8'h00) && ({ref_high, ref_low} == 8'h00),
            period_errors, period_state_mismatches);
        $fclose(csv_fd);

        if (errors != 0) begin
            $display("TEST_FAIL checks=277 errors=%0d state_mismatches=%0d high_flip_mismatches=%0d period_errors=%0d period_state_mismatches=%0d",
                errors, state_mismatches, high_flip_mismatches,
                period_errors, period_state_mismatches);
            $fatal(1, "cascade counter mismatch");
        end else begin
            $display("TEST_PASS checks=277 errors=0 state_mismatches=0 high_flip_mismatches=0 period_errors=0 period_state_mismatches=0");
            $finish;
        end
    end
endmodule
