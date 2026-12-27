
`timescale 1ns/1ps

module tb_two_filter_conv;

    reg clk;
    reg reset;
    reg start;
    reg [1:0] mode;

    reg [71:0] filter1_kernel;
    reg [71:0] filter2_kernel;

    wire [6271:0] feature_map1_flat;
    wire [6271:0] feature_map2_flat;

    wire [7:0] windows_processed;
    wire done;

    integer errors = 0;
    integer i;

    // 10 ns clock period
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Two-filter convolution controller
    TWO_FILTER_CONV_CONTROLLER dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .feature_map1_flat(feature_map1_flat),
        .feature_map2_flat(feature_map2_flat),
        .windows_processed(windows_processed),
        .done(done)
    );

    initial begin

        $dumpfile("simulation/two_filter_conv.vcd");
        $dumpvars(0, tb_two_filter_conv);

        // Exact mode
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

        // Start both-filter processing
        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        // Wait for both filters
        wait (done == 1'b1);

        #10;

        $display("--------------------------------------");
        $display("TWO-FILTER CONVOLUTION VERIFICATION");
        $display("--------------------------------------");

        // Test 1: Both filters complete
        if (windows_processed == 196) begin
            $display("TEST 1 PASSED: Filter 2 processed 196 windows");
        end else begin
            $display("TEST 1 FAILED: Window count = %0d",
                     windows_processed);
            errors = errors + 1;
        end

        // Test 2: First filter first output
        if ($signed(feature_map1_flat[31:0]) == 0) begin
            $display("TEST 2 PASSED: Filter 1 first value = 0");
        end else begin
            $display("TEST 2 FAILED");
            errors = errors + 1;
        end

        // Test 3: First filter last output
        if ($signed(feature_map1_flat[195*32 +: 32]) == 990) begin
            $display("TEST 3 PASSED: Filter 1 last value = 990");
        end else begin
            $display("TEST 3 FAILED: Value = %0d",
                $signed(feature_map1_flat[195*32 +: 32]));
            errors = errors + 1;
        end

        // Test 4: Second filter last output
        if ($signed(feature_map2_flat[195*32 +: 32]) == 1980) begin
            $display("TEST 4 PASSED: Filter 2 last value = 1980");
        end else begin
            $display("TEST 4 FAILED: Value = %0d",
                $signed(feature_map2_flat[195*32 +: 32]));
            errors = errors + 1;
        end

        // Test 5: Second filter middle output
        if ($signed(feature_map2_flat[105*32 +: 32]) == 144) begin
            $display("TEST 5 PASSED: Filter 2 middle value = 144");
        end else begin
            $display("TEST 5 FAILED: Value = %0d",
                $signed(feature_map2_flat[105*32 +: 32]));
            errors = errors + 1;
        end

        // Test 6: Verify all 196 outputs scale by 2
        for (i = 0; i < 196; i = i + 1) begin

            if ($signed(feature_map2_flat[i*32 +: 32]) !=
                ($signed(feature_map1_flat[i*32 +: 32]) * 2)) begin

                errors = errors + 1;

                $display("SCALING ERROR at feature index %0d", i);
            end
        end

        if (errors == 0)
            $display("TEST 6 PASSED: All 196 outputs scale correctly");
        else
            $display("TEST 6 FAILED: Scaling errors detected");

        $display("--------------------------------------");
        $display("FEATURE MAP 1 = 14 x 14");
        $display("FEATURE MAP 2 = 14 x 14");
        $display("TOTAL FILTERS = 2");
        $display("TOTAL ERRORS = %0d", errors);
        $display("--------------------------------------");

        if (errors == 0)
            $display("TWO-FILTER CONVOLUTION PASSED");
        else
            $display("TWO-FILTER CONVOLUTION FAILED");

        $finish;
    end

    // Timeout protection
    initial begin
        #1000000;
        $display("ERROR: Simulation timeout");
        $finish;
    end

endmodule
