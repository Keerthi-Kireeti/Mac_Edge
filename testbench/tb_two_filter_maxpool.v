
`timescale 1ns/1ps

module tb_two_filter_maxpool;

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

    integer errors = 0;
    integer i;

    // Clock: 10 ns period
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Two-filter convolution controller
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

    // Two independent max-pooling maps
    TWO_FILTER_MAXPOOL pool_inst (

        .feature_map1_flat(feature_map1_flat),
        .feature_map2_flat(feature_map2_flat),

        .pooled_map1_flat(pooled_map1_flat),
        .pooled_map2_flat(pooled_map2_flat)

    );

    initial begin

        $dumpfile("simulation/two_filter_maxpool.vcd");
        $dumpvars(0, tb_two_filter_maxpool);

        // Exact arithmetic mode
        mode = 2'b00;

        // Filter 1: all weights = 1
        filter1_kernel = {9{8'h01}};

        // Filter 2: all weights = 2
        filter2_kernel = {9{8'h02}};

        reset = 1;
        start = 0;

        repeat (3) @(posedge clk);
        @(negedge clk);

        reset = 0;

        // Start two-filter convolution
        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        // Wait for both feature maps
        wait (conv_done == 1'b1);

        // Allow pooling outputs to settle
        #10;

        $display("------------------------------------------");
        $display("TWO-FILTER CONVOLUTION + MAXPOOL TEST");
        $display("------------------------------------------");

        // Test 1: Convolution completion
        if (windows_processed == 196) begin
            $display("TEST 1 PASSED: 196 windows per filter");
        end else begin
            $display("TEST 1 FAILED: Window count = %0d",
                     windows_processed);
            errors = errors + 1;
        end

        // Test 2: First pooled output, Filter 1
        if ($signed(pooled_map1_flat[31:0]) == 0) begin
            $display("TEST 2 PASSED: Filter 1 first pooled value = 0");
        end else begin
            $display("TEST 2 FAILED: Filter 1 first value = %0d",
                     $signed(pooled_map1_flat[31:0]));
            errors = errors + 1;
        end

        // Test 3: First pooled output, Filter 2
        if ($signed(pooled_map2_flat[31:0]) == 0) begin
            $display("TEST 3 PASSED: Filter 2 first pooled value = 0");
        end else begin
            $display("TEST 3 FAILED: Filter 2 first value = %0d",
                     $signed(pooled_map2_flat[31:0]));
            errors = errors + 1;
        end

        // Test 4: Middle pooled output, index 24
        if ($signed(pooled_map1_flat[24*32 +: 32]) == 72) begin
            $display("TEST 4 PASSED: Filter 1 middle pooled value = 72");
        end else begin
            $display("TEST 4 FAILED: Filter 1 middle value = %0d",
                     $signed(pooled_map1_flat[24*32 +: 32]));
            errors = errors + 1;
        end

        // Test 5: Middle pooled output, Filter 2
        if ($signed(pooled_map2_flat[24*32 +: 32]) == 144) begin
            $display("TEST 5 PASSED: Filter 2 middle pooled value = 144");
        end else begin
            $display("TEST 5 FAILED: Filter 2 middle value = %0d",
                     $signed(pooled_map2_flat[24*32 +: 32]));
            errors = errors + 1;
        end

        // Test 6: Last pooled output, Filter 1
        if ($signed(pooled_map1_flat[48*32 +: 32]) == 990) begin
            $display("TEST 6 PASSED: Filter 1 last pooled value = 990");
        end else begin
            $display("TEST 6 FAILED: Filter 1 last value = %0d",
                     $signed(pooled_map1_flat[48*32 +: 32]));
            errors = errors + 1;
        end

        // Test 7: Last pooled output, Filter 2
        if ($signed(pooled_map2_flat[48*32 +: 32]) == 1980) begin
            $display("TEST 7 PASSED: Filter 2 last pooled value = 1980");
        end else begin
            $display("TEST 7 FAILED: Filter 2 last value = %0d",
                     $signed(pooled_map2_flat[48*32 +: 32]));
            errors = errors + 1;
        end

        // Test 8: Check all 49 pooled values
        for (i = 0; i < 49; i = i + 1) begin

            if ($signed(pooled_map2_flat[i*32 +: 32]) !=
                ($signed(pooled_map1_flat[i*32 +: 32]) * 2)) begin

                errors = errors + 1;

                $display("POOLING SCALING ERROR at index %0d", i);

            end

        end

        if (errors == 0)
            $display("TEST 8 PASSED: All 49 pooled outputs scale correctly");
        else
            $display("TEST 8 FAILED: Pooling scaling errors detected");

        $display("------------------------------------------");
        $display("INPUT IMAGE = 16 x 16");
        $display("CONV FEATURE MAPS = 14 x 14 EACH");
        $display("POOLED FEATURE MAPS = 7 x 7 EACH");
        $display("TOTAL FILTERS = 2");
        $display("TOTAL POOLED VALUES = 98");
        $display("TOTAL ERRORS = %0d", errors);
        $display("------------------------------------------");

        if (errors == 0)
            $display("TWO-FILTER MAXPOOL INTEGRATION PASSED");
        else
            $display("TWO-FILTER MAXPOOL INTEGRATION FAILED");

        $finish;

    end

    // Timeout protection
    initial begin
        #1000000;
        $display("ERROR: Simulation timeout");
        $finish;
    end

endmodule
