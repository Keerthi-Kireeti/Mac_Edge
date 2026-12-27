
`timescale 1ns/1ps

module tb_full_feature_pipeline;

    reg clk;
    reg reset;
    reg start;
    reg [1:0] mode;

    reg [71:0] filter1_kernel;
    reg [71:0] filter2_kernel;

    wire [6271:0] feature_map1_flat;
    wire [6271:0] feature_map2_flat;

    wire [1567:0] pooled_map1_flat;
    wire [1567:0] pooled_map2_flat;

    wire [7:0] windows_processed;
    wire conv_done;

    wire signed [37:0] sum1;
    wire signed [37:0] sum2;

    wire signed [31:0] max1;
    wire signed [31:0] max2;

    wire signed [31:0] min1;
    wire signed [31:0] min2;

    wire signed [31:0] average1;
    wire signed [31:0] average2;

    reg signed [37:0] ref_sum1;
    reg signed [37:0] ref_sum2;

    reg signed [31:0] ref_max1;
    reg signed [31:0] ref_max2;

    reg signed [31:0] ref_min1;
    reg signed [31:0] ref_min2;

    integer i;
    integer errors = 0;

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Two-filter convolution
    TWO_FILTER_CONV_CONTROLLER conv_inst (
        .clk(clk),
        .reset(reset),
        .start(start),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .feature_map1_flat(feature_map1_flat),
        .feature_map2_flat(feature_map2_flat),
        .windows_processed(windows_processed),
        .done(conv_done)
    );

    // Dual max pooling
    TWO_FILTER_MAXPOOL pool_inst (
        .feature_map1_flat(feature_map1_flat),
        .feature_map2_flat(feature_map2_flat),
        .pooled_map1_flat(pooled_map1_flat),
        .pooled_map2_flat(pooled_map2_flat)
    );

    // Feature extraction
    FEATURE_EXTRACTION feature_inst (
        .pooled_map1_flat(pooled_map1_flat),
        .pooled_map2_flat(pooled_map2_flat),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .average1(average1),
        .average2(average2)
    );

    initial begin

        $dumpfile("simulation/full_feature_pipeline.vcd");
        $dumpvars(0, tb_full_feature_pipeline);

        // Exact mode
        mode = 2'b00;

        // Filter 1: nine weights of 1
        filter1_kernel = {9{8'h01}};

        // Filter 2: nine weights of 2
        filter2_kernel = {9{8'h02}};

        reset = 1;
        start = 0;

        repeat (3) @(posedge clk);
        @(negedge clk);

        reset = 0;

        // Start complete pipeline
        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        // Wait for both convolution passes
        wait (conv_done == 1'b1);
        #10;

        $display("------------------------------------------");
        $display("FULL FEATURE PIPELINE VERIFICATION");
        $display("------------------------------------------");

        // Calculate independent reference features
        ref_sum1 = 0;
        ref_sum2 = 0;

        ref_max1 = $signed(pooled_map1_flat[31:0]);
        ref_max2 = $signed(pooled_map2_flat[31:0]);

        ref_min1 = $signed(pooled_map1_flat[31:0]);
        ref_min2 = $signed(pooled_map2_flat[31:0]);

        for (i = 0; i < 49; i = i + 1) begin

            ref_sum1 = ref_sum1 +
                $signed(pooled_map1_flat[i*32 +: 32]);

            ref_sum2 = ref_sum2 +
                $signed(pooled_map2_flat[i*32 +: 32]);

            if ($signed(pooled_map1_flat[i*32 +: 32]) > ref_max1)
                ref_max1 = $signed(pooled_map1_flat[i*32 +: 32]);

            if ($signed(pooled_map2_flat[i*32 +: 32]) > ref_max2)
                ref_max2 = $signed(pooled_map2_flat[i*32 +: 32]);

            if ($signed(pooled_map1_flat[i*32 +: 32]) < ref_min1)
                ref_min1 = $signed(pooled_map1_flat[i*32 +: 32]);

            if ($signed(pooled_map2_flat[i*32 +: 32]) < ref_min2)
                ref_min2 = $signed(pooled_map2_flat[i*32 +: 32]);

        end

        // Test 1: Convolution completion
        if (windows_processed == 196) begin
            $display("TEST 1 PASSED: Both convolution passes completed");
        end else begin
            $display("TEST 1 FAILED: Window count = %0d",
                     windows_processed);
            errors = errors + 1;
        end

        // Test 2: Filter 1 sum
        if (sum1 == ref_sum1) begin
            $display("TEST 2 PASSED: Filter 1 sum = %0d", $signed(sum1));
        end else begin
            $display("TEST 2 FAILED: Sum1=%0d Reference=%0d",
                     $signed(sum1), $signed(ref_sum1));
            errors = errors + 1;
        end

        // Test 3: Filter 2 sum
        if (sum2 == ref_sum2) begin
            $display("TEST 3 PASSED: Filter 2 sum = %0d", $signed(sum2));
        end else begin
            $display("TEST 3 FAILED: Sum2=%0d Reference=%0d",
                     $signed(sum2), $signed(ref_sum2));
            errors = errors + 1;
        end

        // Test 4: Maximum values
        if ((max1 == ref_max1) && (max2 == ref_max2)) begin
            $display("TEST 4 PASSED: Maximum values verified");
        end else begin
            $display("TEST 4 FAILED: Maximum mismatch");
            errors = errors + 1;
        end

        // Test 5: Minimum values
        if ((min1 == ref_min1) && (min2 == ref_min2)) begin
            $display("TEST 5 PASSED: Minimum values verified");
        end else begin
            $display("TEST 5 FAILED: Minimum mismatch");
            errors = errors + 1;
        end

        // Test 6: Average values
        if ((average1 == ref_sum1 / 49) &&
            (average2 == ref_sum2 / 49)) begin
            $display("TEST 6 PASSED: Average values verified");
        end else begin
            $display("TEST 6 FAILED: Average mismatch");
            errors = errors + 1;
        end

        // Test 7: Filter 2 is twice Filter 1
        if ((sum2 == sum1 * 2) &&
            (max2 == max1 * 2) &&
            (min2 == min1 * 2) &&
            (average2 == average1 * 2)) begin
            $display("TEST 7 PASSED: Feature scaling verified");
        end else begin
            $display("TEST 7 FAILED: Feature scaling mismatch");
            errors = errors + 1;
        end

        // Test 8: Verify every pooled output
        for (i = 0; i < 49; i = i + 1) begin

            if ($signed(pooled_map2_flat[i*32 +: 32]) !=
                ($signed(pooled_map1_flat[i*32 +: 32]) * 2)) begin

                errors = errors + 1;
                $display("ERROR: Pooled output index %0d", i);

            end

        end

        if (errors == 0)
            $display("TEST 8 PASSED: All 49 pooled values verified");
        else
            $display("TEST 8 FAILED: Pooled output mismatch");

        // Display extracted features
        $display("------------------------------------------");
        $display("EXTRACTED FEATURE VALUES");
        $display("------------------------------------------");

        $display("FILTER 1:");
        $display("SUM     = %0d", $signed(sum1));
        $display("MAXIMUM = %0d", $signed(max1));
        $display("MINIMUM = %0d", $signed(min1));
        $display("AVERAGE = %0d", $signed(average1));

        $display("------------------------------------------");

        $display("FILTER 2:");
        $display("SUM     = %0d", $signed(sum2));
        $display("MAXIMUM = %0d", $signed(max2));
        $display("MINIMUM = %0d", $signed(min2));
        $display("AVERAGE = %0d", $signed(average2));

        $display("------------------------------------------");
        $display("TOTAL EXTRACTED FEATURES = 8");
        $display("TOTAL ERRORS = %0d", errors);
        $display("------------------------------------------");

        if (errors == 0)
            $display("FULL FEATURE PIPELINE PASSED");
        else
            $display("FULL FEATURE PIPELINE FAILED");

        $finish;

    end

    // Simulation timeout
    initial begin
        #1000000;
        $display("ERROR: Simulation timeout");
        $finish;
    end

endmodule
