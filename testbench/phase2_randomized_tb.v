`timescale 1ns/1ps

module phase2_randomized_tb;

    reg clk;
    reg reset;
    reg start;
    reg data_valid;
    reg signed [31:0] data_in;

    wire ready_o;
    wire ready_i;
    wire done_o;
    wire done_i;
    wire [31:0] digest_o;
    wire [31:0] digest_i;

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(0)
    ) dut_original (
        .clk(clk),
        .reset(reset),
        .start(start),
        .data_valid(data_valid),
        .data_in(data_in),
        .input_ready(ready_o),
        .sum1(),
        .sum2(),
        .max1(),
        .max2(),
        .min1(),
        .min2(),
        .average1(),
        .average2(),
        .done(done_o)
    );

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(1)
    ) dut_iterative (
        .clk(clk),
        .reset(reset),
        .start(start),
        .data_valid(data_valid),
        .data_in(data_in),
        .input_ready(ready_i),
        .sum1(),
        .sum2(),
        .max1(),
        .max2(),
        .min1(),
        .min2(),
        .average1(),
        .average2(),
        .done(done_i)
    );

    integer errors;
    integer transaction;
    integer k;
    reg signed [31:0] map1 [0:48];
    reg signed [31:0] map2 [0:48];
    reg signed [63:0] sum1_exp;
    reg signed [63:0] sum2_exp;
    reg signed [31:0] max1_exp;
    reg signed [31:0] max2_exp;
    reg signed [31:0] min1_exp;
    reg signed [31:0] min2_exp;
    reg signed [31:0] avg1_exp;
    reg signed [31:0] avg2_exp;

    integer cycle_count_o;
    integer cycle_count_i;
    integer filter1_count_o;
    integer filter1_count_i;
    integer filter2_count_o;
    integer filter2_count_i;
    reg active_o;
    reg active_i;
    reg [2:0] prev_state_o;
    reg [2:0] prev_state_i;

    always #5 clk = ~clk;

    function automatic signed [31:0] div49;
        input signed [63:0] numerator;
        reg signed [63:0] magnitude;
        begin
            if (numerator < 0) begin
                magnitude = -numerator;
                div49 = -$signed(magnitude / 49);
            end else begin
                div49 = $signed(numerator / 49);
            end
        end
    endfunction

    task set_random_map;
        input integer seed_kind;
        integer random_seed;
        begin
            random_seed = seed_kind;
            for (k = 0; k < 49; k = k + 1) begin
                case (k % 8)
                    0: begin map1[k] = 32'sd0; map2[k] = 32'sd0; end
                    1: begin map1[k] = 32'sd50; map2[k] = -32'sd50; end
                    2: begin map1[k] = -32'sd49; map2[k] = 32'sd49; end
                    3: begin map1[k] = 32'sh7fffffff; map2[k] = 32'sh80000000; end
                    4: begin map1[k] = 32'sh80000000; map2[k] = 32'sh7fffffff; end
                    default: begin
                        random_seed = random_seed + k + 1;
                        map1[k] = $random(random_seed);
                        random_seed = random_seed + 17;
                        map2[k] = $random(random_seed);
                    end
                endcase
            end
        end
    endtask

    task compute_reference;
        begin
            sum1_exp = 0;
            sum2_exp = 0;
            max1_exp = map1[0];
            max2_exp = map2[0];
            min1_exp = map1[0];
            min2_exp = map2[0];
            for (k = 0; k < 49; k = k + 1) begin
                sum1_exp = sum1_exp + map1[k];
                sum2_exp = sum2_exp + map2[k];
                if (map1[k] > max1_exp) max1_exp = map1[k];
                if (map1[k] < min1_exp) min1_exp = map1[k];
                if (map2[k] > max2_exp) max2_exp = map2[k];
                if (map2[k] < min2_exp) min2_exp = map2[k];
            end
            avg1_exp = div49(sum1_exp);
            avg2_exp = div49(sum2_exp);
        end
    endtask

    task send_map_sample;
        input signed [31:0] value;
        begin
            while (!(ready_o && ready_i))
                @(negedge clk);
            data_in = value;
            data_valid = 1'b1;
            @(negedge clk);
            data_valid = 1'b0;
            data_in = 32'sd0;
        end
    endtask

    task launch_transaction;
        begin
            @(negedge clk);
            start = 1'b1;
            cycle_count_o = 0;
            cycle_count_i = 0;
            filter1_count_o = 0;
            filter1_count_i = 0;
            filter2_count_o = 0;
            filter2_count_i = 0;
            active_o = 1'b1;
            active_i = 1'b1;
            @(negedge clk);
            start = 1'b0;
        end
    endtask

    always @(posedge clk) begin
        if (reset) begin
            prev_state_o <= 3'd0;
            prev_state_i <= 3'd0;
        end else begin
            if (active_o) begin
                cycle_count_o = cycle_count_o + 1;
                if (prev_state_o == 3'd1 && dut_original.state != 3'd1)
                    filter1_count_o = cycle_count_o;
                if (prev_state_o == 3'd3 && dut_original.state != 3'd3)
                    filter2_count_o = cycle_count_o;
            end
            if (active_i) begin
                cycle_count_i = cycle_count_i + 1;
                if (prev_state_i == 3'd4 && dut_iterative.state != 3'd4)
                    filter2_count_i = cycle_count_i;
                if (prev_state_i == 3'd2 && dut_iterative.state != 3'd2)
                    filter1_count_i = cycle_count_i;
            end
            prev_state_o <= dut_original.state;
            prev_state_i <= dut_iterative.state;
            if (active_o && dut_original.done) active_o = 1'b0;
            if (active_i && dut_iterative.done) active_i = 1'b0;
        end
    end

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        data_valid = 0;
        data_in = 0;
        errors = 0;
        transaction = 0;
        active_o = 0;
        active_i = 0;
        prev_state_o = 0;
        prev_state_i = 0;

        repeat (3) @(negedge clk);
        reset = 0;

        set_random_map(1);
        compute_reference();
        launch_transaction();

        for (k = 0; k < 49; k = k + 1)
            send_map_sample(map1[k]);
        for (k = 0; k < 49; k = k + 1)
            send_map_sample(map2[k]);

        wait (done_o && done_i);
        @(negedge clk);

        if (dut_original.sum1 !== dut_iterative.sum1 ||
            dut_original.sum2 !== dut_iterative.sum2 ||
            dut_original.max1 !== dut_iterative.max1 ||
            dut_original.max2 !== dut_iterative.max2 ||
            dut_original.min1 !== dut_iterative.min1 ||
            dut_original.min2 !== dut_iterative.min2 ||
            dut_original.average1 !== dut_iterative.average1 ||
            dut_original.average2 !== dut_iterative.average2) begin
            $display("FAIL: transaction 1 outputs differ");
            errors = errors + 1;
        end

        if (dut_original.sum1 != sum1_exp || dut_iterative.sum1 != sum1_exp ||
            dut_original.sum2 != sum2_exp || dut_iterative.sum2 != sum2_exp ||
            dut_original.max1 != max1_exp || dut_iterative.max1 != max1_exp ||
            dut_original.max2 != max2_exp || dut_iterative.max2 != max2_exp ||
            dut_original.min1 != min1_exp || dut_iterative.min1 != min1_exp ||
            dut_original.min2 != min2_exp || dut_iterative.min2 != min2_exp ||
            dut_original.average1 != avg1_exp || dut_iterative.average1 != avg1_exp ||
            dut_original.average2 != avg2_exp || dut_iterative.average2 != avg2_exp) begin
            $display("FAIL: transaction 1 reference mismatch");
            errors = errors + 1;
        end

        // Hold start while idle to verify that no duplicate transaction starts.
        @(negedge clk);
        start = 1'b1;
        repeat (2) @(negedge clk);
        start = 1'b0;

        // Reset during processing, then retry a transaction.
        launch_transaction();
        for (k = 0; k < 10; k = k + 1)
            send_map_sample(map1[k]);
        @(negedge clk);
        reset = 1'b1;
        repeat (2) @(negedge clk);
        reset = 1'b0;

        set_random_map(9);
        compute_reference();
        launch_transaction();
        for (k = 0; k < 49; k = k + 1)
            send_map_sample(map1[k]);
        for (k = 0; k < 49; k = k + 1)
            send_map_sample(map2[k]);
        wait (done_o && done_i);
        @(negedge clk);

        if (dut_original.sum1 != sum1_exp || dut_iterative.sum1 != sum1_exp ||
            dut_original.sum2 != sum2_exp || dut_iterative.sum2 != sum2_exp ||
            dut_original.max1 != max1_exp || dut_iterative.max1 != max1_exp ||
            dut_original.max2 != max2_exp || dut_iterative.max2 != max2_exp ||
            dut_original.min1 != min1_exp || dut_iterative.min1 != min1_exp ||
            dut_original.min2 != min2_exp || dut_iterative.min2 != min2_exp ||
            dut_original.average1 != avg1_exp || dut_iterative.average1 != avg1_exp ||
            dut_original.average2 != avg2_exp || dut_iterative.average2 != avg2_exp) begin
            $display("FAIL: reset/restart transaction mismatch");
            errors = errors + 1;
        end

        // Repeated randomized transactions.
        for (transaction = 2; transaction <= 10; transaction = transaction + 1) begin
            set_random_map(transaction * 11);
            compute_reference();
            launch_transaction();
            for (k = 0; k < 49; k = k + 1)
                send_map_sample(map1[k]);
            for (k = 0; k < 49; k = k + 1)
                send_map_sample(map2[k]);
            wait (done_o && done_i);
            @(negedge clk);

            if (dut_original.sum1 != dut_iterative.sum1 ||
                dut_original.sum2 != dut_iterative.sum2 ||
                dut_original.max1 != dut_iterative.max1 ||
                dut_original.max2 != dut_iterative.max2 ||
                dut_original.min1 != dut_iterative.min1 ||
                dut_original.min2 != dut_iterative.min2 ||
                dut_original.average1 != dut_iterative.average1 ||
                dut_original.average2 != dut_iterative.average2 ||
                dut_original.sum1 != sum1_exp ||
                dut_original.sum2 != sum2_exp ||
                dut_original.max1 != max1_exp ||
                dut_original.max2 != max2_exp ||
                dut_original.min1 != min1_exp ||
                dut_original.min2 != min2_exp ||
                dut_original.average1 != avg1_exp ||
                dut_original.average2 != avg2_exp) begin
                $display("FAIL: randomized transaction %0d", transaction);
                errors = errors + 1;
            end
        end

        $display("PHASE2 RANDOMIZED TESTS COMPLETE: transactions=11 errors=%0d", errors);
        if (errors != 0)
            $display("PHASE2 TEST FAILED");
        else
            $display("PHASE2 TEST PASSED");
        $finish;
    end

    initial begin
        #500000;
        $display("TIMEOUT: phase2 randomized test");
        $finish;
    end

endmodule
