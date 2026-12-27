
`timescale 1ns/1ps

module tb_conv_maxpool_integration;

    reg clk;
    reg reset;
    reg start;
    reg [1:0] mode;
    reg [71:0] weight_kernel;

    wire conv_done;
    wire [7:0] windows_processed;

    wire [6271:0] feature_map_flat;
    wire [1567:0] pooled_map_flat;

    integer errors = 0;

    // Clock generation: 10 ns period
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Full image convolution controller
    IMAGE_CONV_CONTROLLER conv_controller (
        .clk(clk),
        .reset(reset),
        .start(start),
        .mode(mode),
        .weight_kernel(weight_kernel),
        .done(conv_done),
        .windows_processed(windows_processed),
        .feature_map_flat(feature_map_flat)
    );

    // Integrated 7x7 max pooling
    MAXPOOL2X2_MAP pooling_map (
        .feature_map_flat(feature_map_flat),
        .pooled_map_flat(pooled_map_flat)
    );

    initial begin

        $dumpfile("simulation/conv_maxpool_integration.vcd");
        $dumpvars(0, tb_conv_maxpool_integration);

        // Initial configuration
        reset = 1;
        start = 0;
        mode = 2'b00;

        // Nine weights, each equal to 1
        weight_kernel = {9{8'h01}};

        repeat (3) @(posedge clk);
        @(negedge clk);
        reset = 0;

        // Start full image convolution
        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        // Wait for all 196 windows
        wait (conv_done == 1'b1);

        // Allow combinational pooling to settle
        #10;

        $display("--------------------------------------");
        $display("CONVOLUTION + MAXPOOL INTEGRATION");
        $display("--------------------------------------");

        // Check total windows
        if (windows_processed == 196) begin
            $display("TEST 1 PASSED: 196 windows processed");
        end else begin
            $display("TEST 1 FAILED: Windows = %0d",
                     windows_processed);
            errors = errors + 1;
        end

        // First pooled output
        if ($signed(pooled_map_flat[31:0]) == 0) begin
            $display("TEST 2 PASSED: First pooled value = 0");
        end else begin
            $display("TEST 2 FAILED: First pooled value = %0d",
                     $signed(pooled_map_flat[31:0]));
            errors = errors + 1;
        end

        // Middle pooled output: row 3, column 3
        if ($signed(pooled_map_flat[24*32 +: 32]) == 72) begin
            $display("TEST 3 PASSED: Middle pooled value = 72");
        end else begin
            $display("TEST 3 FAILED: Middle pooled value = %0d",
                     $signed(pooled_map_flat[24*32 +: 32]));
            errors = errors + 1;
        end

        // Last pooled output
        if ($signed(pooled_map_flat[48*32 +: 32]) == 990) begin
            $display("TEST 4 PASSED: Last pooled value = 990");
        end else begin
            $display("TEST 4 FAILED: Last pooled value = %0d",
                     $signed(pooled_map_flat[48*32 +: 32]));
            errors = errors + 1;
        end

        $display("--------------------------------------");
        $display("INPUT FEATURE MAP  = 14 x 14");
        $display("OUTPUT FEATURE MAP = 7 x 7");
        $display("TOTAL POOLING BLOCKS = 49");
        $display("TOTAL ERRORS = %0d", errors);
        $display("--------------------------------------");

        if (errors == 0)
            $display("CONVOLUTION + MAXPOOL INTEGRATION PASSED");
        else
            $display("INTEGRATION TEST FAILED");

        $finish;
    end

    // Simulation timeout protection
    initial begin
        #1000000;
        $display("ERROR: Simulation timeout");
        $finish;
    end

endmodule
