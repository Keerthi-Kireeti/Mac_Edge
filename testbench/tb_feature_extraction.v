
`timescale 1ns/1ps

module tb_feature_extraction;

    reg [1567:0] pooled_map1_flat;
    reg [1567:0] pooled_map2_flat;

    wire signed [37:0] sum1;
    wire signed [37:0] sum2;

    wire signed [31:0] max1;
    wire signed [31:0] max2;

    wire signed [31:0] min1;
    wire signed [31:0] min2;

    wire signed [31:0] average1;
    wire signed [31:0] average2;

    integer i;
    integer errors = 0;

    FEATURE_EXTRACTION dut (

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

        $dumpfile("simulation/feature_extraction.vcd");
        $dumpvars(0, tb_feature_extraction);

        // --------------------------------
        // TEST SET 1: Positive and negative
        // --------------------------------

        for (i = 0; i < 49; i = i + 1) begin

            pooled_map1_flat[i*32 +: 32] = i + 1;

            pooled_map2_flat[i*32 +: 32] = -(i + 1);

        end

        #10;

        // Filter 1 sum
        if ($signed(sum1) == 1225)
            $display("TEST 1 PASSED: Filter 1 sum = 1225");
        else begin
            $display("TEST 1 FAILED: Sum = %0d", $signed(sum1));
            errors = errors + 1;
        end

        // Filter 2 sum
        if ($signed(sum2) == -1225)
            $display("TEST 2 PASSED: Filter 2 sum = -1225");
        else begin
            $display("TEST 2 FAILED: Sum = %0d", $signed(sum2));
            errors = errors + 1;
        end

        // Filter 1 max and min
        if (($signed(max1) == 49) &&
            ($signed(min1) == 1))
            $display("TEST 3 PASSED: Filter 1 max/min");
        else begin
            $display("TEST 3 FAILED: Max=%0d Min=%0d",
                     $signed(max1), $signed(min1));
            errors = errors + 1;
        end

        // Filter 2 max and min
        if (($signed(max2) == -1) &&
            ($signed(min2) == -49))
            $display("TEST 4 PASSED: Filter 2 max/min");
        else begin
            $display("TEST 4 FAILED: Max=%0d Min=%0d",
                     $signed(max2), $signed(min2));
            errors = errors + 1;
        end

        // Averages
        if (($signed(average1) == 25) &&
            ($signed(average2) == -25))
            $display("TEST 5 PASSED: Signed averages");
        else begin
            $display("TEST 5 FAILED: Avg1=%0d Avg2=%0d",
                     $signed(average1), $signed(average2));
            errors = errors + 1;
        end

        // --------------------------------
        // TEST SET 2: Mixed signed values
        // --------------------------------

        for (i = 0; i < 49; i = i + 1) begin

            pooled_map1_flat[i*32 +: 32] = 10;

            pooled_map2_flat[i*32 +: 32] = -5;

        end

        pooled_map1_flat[48*32 +: 32] = -10;

        pooled_map2_flat[0*32 +: 32] = 20;

        #10;

        // Mixed sum
        if (($signed(sum1) == 470) &&
            ($signed(sum2) == -220))
            $display("TEST 6 PASSED: Mixed signed sums");
        else begin
            $display("TEST 6 FAILED: Sum1=%0d Sum2=%0d",
                     $signed(sum1), $signed(sum2));
            errors = errors + 1;
        end

        // Mixed maximum
        if (($signed(max1) == 10) &&
            ($signed(max2) == 20))
            $display("TEST 7 PASSED: Mixed maximum values");
        else begin
            $display("TEST 7 FAILED: Max1=%0d Max2=%0d",
                     $signed(max1), $signed(max2));
            errors = errors + 1;
        end

        // Mixed minimum
        if (($signed(min1) == -10) &&
            ($signed(min2) == -5))
            $display("TEST 8 PASSED: Mixed minimum values");
        else begin
            $display("TEST 8 FAILED: Min1=%0d Min2=%0d",
                     $signed(min1), $signed(min2));
            errors = errors + 1;
        end

        // Mixed averages: integer division
        if (($signed(average1) == 9) &&
            ($signed(average2) == -4))
            $display("TEST 9 PASSED: Mixed integer averages");
        else begin
            $display("TEST 9 FAILED: Avg1=%0d Avg2=%0d",
                     $signed(average1), $signed(average2));
            errors = errors + 1;
        end

        $display("--------------------------------------");
        $display("FEATURE EXTRACTION VERIFICATION");
        $display("INPUT VALUES PER FILTER = 49");
        $display("FEATURES PER FILTER = 4");
        $display("TOTAL EXTRACTED FEATURES = 8");
        $display("TOTAL ERRORS = %0d", errors);
        $display("--------------------------------------");

        if (errors == 0)
            $display("FEATURE EXTRACTION PASSED");
        else
            $display("FEATURE EXTRACTION FAILED");

        $finish;

    end

endmodule
