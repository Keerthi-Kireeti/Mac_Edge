
`timescale 1ns/1ps

module tb_seq_feature_pipeline;

    reg clk;
    reg reset;
    reg conv_start;
    reg feature_start;

    reg [1:0] mode;

    reg [71:0] filter1_kernel;
    reg [71:0] filter2_kernel;

    wire [6271:0] feature_map1_flat;
    wire [6271:0] feature_map2_flat;

    wire [1567:0] pooled_map1_flat;
    wire [1567:0] pooled_map2_flat;

    wire [7:0] windows_processed;
    wire conv_done;

    // Sequential outputs
    wire signed [37:0] seq_sum1;
    wire signed [37:0] seq_sum2;

    wire signed [31:0] seq_max1;
    wire signed [31:0] seq_max2;

    wire signed [31:0] seq_min1;
    wire signed [31:0] seq_min2;

    wire signed [31:0] seq_average1;
    wire signed [31:0] seq_average2;

    wire seq_done;

    // Combinational reference outputs
    wire signed [37:0] ref_sum1;
    wire signed [37:0] ref_sum2;

    wire signed [31:0] ref_max1;
    wire signed [31:0] ref_max2;

    wire signed [31:0] ref_min1;
    wire signed [31:0] ref_min2;

    wire signed [31:0] ref_average1;
    wire signed [31:0] ref_average2;

    integer errors = 0;

    // Clock: 10 ns period
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Two-filter convolution
    TWO_FILTER_CONV_CONTROLLER conv_inst (

        .clk(clk),
        .reset(reset),
        .start(conv_start),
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

    // Existing combinational reference
    FEATURE_EXTRACTION reference_inst (

        .pooled_map1_flat(pooled_map1_flat),
        .pooled_map2_flat(pooled_map2_flat),

        .sum1(ref_sum1),
        .sum2(ref_sum2),

        .max1(ref_max1),
        .max2(ref_max2),

        .min1(ref_min1),
        .min2(ref_min2),

        .average1(ref_average1),
        .average2(ref_average2)

    );

    // New sequential feature extraction
    FEATURE_EXTRACTION_SEQ sequential_inst (

        .clk(clk),
        .reset(reset),
        .start(feature_start),

        .pooled_map1_flat(pooled_map1_flat),
        .pooled_map2_flat(pooled_map2_flat),

        .sum1(seq_sum1),
        .sum2(seq_sum2),

        .max1(seq_max1),
        .max2(seq_max2),

        .min1(seq_min1),
        .min2(seq_min2),

        .average1(seq_average1),
        .average2(seq_average2),

        .done(seq_done)

    );

    initial begin

        $dumpfile("simulation/seq_feature_pipeline.vcd");
        $dumpvars(0, tb_seq_feature_pipeline);

        // Configuration
        mode = 2'b00;

        filter1_kernel = {9{8'h01}};
        filter2_kernel = {9{8'h02}};

        reset = 1;
        conv_start = 0;
        feature_start = 0;

        repeat (3) @(posedge clk);
        @(negedge clk);

        reset = 0;

        // Start convolution pipeline
        @(negedge clk);
        conv_start = 1;

        @(negedge clk);
        conv_start = 0;

        wait (conv_done == 1'b1);
        #10;

        $display("------------------------------------------");
        $display("SEQUENTIAL FEATURE EXTRACTION TEST");
        $display("------------------------------------------");

        // Start sequential feature extraction
        @(negedge clk);
        feature_start = 1;

        @(negedge clk);
        feature_start = 0;

        wait (seq_done == 1'b1);
        #1;

        // Test 1: Completion
        if (seq_done) begin
            $display("TEST 1 PASSED: Sequential extraction completed");
        end else begin
            $display("TEST 1 FAILED");
            errors = errors + 1;
        end

        // Test 2: Compare sums
        if ((seq_sum1 == ref_sum1) &&
            (seq_sum2 == ref_sum2)) begin
            $display("TEST 2 PASSED: Both sums match reference");
        end else begin
            $display("TEST 2 FAILED: Sum mismatch");
            errors = errors + 1;
        end

        // Test 3: Compare maximum values
        if ((seq_max1 == ref_max1) &&
            (seq_max2 == ref_max2)) begin
            $display("TEST 3 PASSED: Maximum values match");
        end else begin
            $display("TEST 3 FAILED: Maximum mismatch");
            errors = errors + 1;
        end

        // Test 4: Compare minimum values
        if ((seq_min1 == ref_min1) &&
            (seq_min2 == ref_min2)) begin
            $display("TEST 4 PASSED: Minimum values match");
        end else begin
            $display("TEST 4 FAILED: Minimum mismatch");
            errors = errors + 1;
        end

        // Test 5: Compare averages
        if ((seq_average1 == ref_average1) &&
            (seq_average2 == ref_average2)) begin
            $display("TEST 5 PASSED: Averages match");
        end else begin
            $display("TEST 5 FAILED: Average mismatch");
            errors = errors + 1;
        end

        // Test 6: Known reference values
        if ((seq_sum1 == 14112) &&
            (seq_sum2 == 28224) &&
            (seq_max1 == 990) &&
            (seq_max2 == 1980) &&
            (seq_min1 == 0) &&
            (seq_min2 == 0) &&
            (seq_average1 == 288) &&
            (seq_average2 == 576)) begin

            $display("TEST 6 PASSED: Actual pipeline values verified");

        end else begin

            $display("TEST 6 FAILED: Actual pipeline values mismatch");
            errors = errors + 1;

        end

        // Test 7: Scaling relationship
        if ((seq_sum2 == seq_sum1 * 2) &&
            (seq_max2 == seq_max1 * 2) &&
            (seq_average2 == seq_average1 * 2)) begin

            $display("TEST 7 PASSED: Feature scaling verified");

        end else begin

            $display("TEST 7 FAILED: Scaling mismatch");
            errors = errors + 1;

        end

        $display("------------------------------------------");
        $display("SEQUENTIAL FEATURE RESULTS");
        $display("------------------------------------------");

        $display("FILTER 1: SUM=%0d MAX=%0d MIN=%0d AVG=%0d",
                 $signed(seq_sum1),
                 $signed(seq_max1),
                 $signed(seq_min1),
                 $signed(seq_average1));

        $display("FILTER 2: SUM=%0d MAX=%0d MIN=%0d AVG=%0d",
                 $signed(seq_sum2),
                 $signed(seq_max2),
                 $signed(seq_min2),
                 $signed(seq_average2));

        $display("------------------------------------------");
        $display("TOTAL ERRORS = %0d", errors);
        $display("------------------------------------------");

        if (errors == 0)
            $display("SEQUENTIAL FEATURE EXTRACTION PASSED");
        else
            $display("SEQUENTIAL FEATURE EXTRACTION FAILED");

        $finish;

    end

    // Timeout protection
    initial begin
        #1000000;
        $display("ERROR: Simulation timeout");
        $finish;
    end

endmodule
