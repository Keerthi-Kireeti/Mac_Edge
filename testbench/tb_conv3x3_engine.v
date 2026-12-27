
`timescale 1ns/1ps

module tb_conv3x3_engine;

    reg clk = 0;
    reg reset = 0;
    reg start = 0;

    reg [71:0] pixel_window;
    reg [71:0] weight_kernel;

    reg [1:0] mode;

    wire signed [31:0] conv_result;
    wire done;

    CONV3X3_ENGINE dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .pixel_window(pixel_window),
        .weight_kernel(weight_kernel),
        .mode(mode),
        .conv_result(conv_result),
        .done(done)
    );

    always #5 clk = ~clk;

    initial begin

        $dumpfile("simulation/conv3x3.vcd");
        $dumpvars(0, tb_conv3x3_engine);

        // Reset
        reset = 1;
        #20;
        reset = 0;

        // Pixels: 1,2,3,4,5,6,7,8,9
        pixel_window = {
            8'd9, 8'd8, 8'd7,
            8'd6, 8'd5, 8'd4,
            8'd3, 8'd2, 8'd1
        };

        // All filter weights = 1
        weight_kernel = {9{8'd1}};

        // Test 1: Exact mode
        mode = 2'b00;

        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        wait(done == 1);
        #1;

        if (conv_result == 45)
            $display("TEST 1 PASSED: Exact convolution = %0d",
                     conv_result);
        else
            $display("TEST 1 FAILED: Result = %0d",
                     conv_result);

        // Test 2: Approximate mode 01
        mode = 2'b01;

        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        wait(done == 1);
        #1;

        if (conv_result == 40)
            $display("TEST 2 PASSED: Approximate convolution = %0d",
                     conv_result);
        else
            $display("TEST 2 FAILED: Result = %0d",
                     conv_result);

        $display("CONVOLUTION ENGINE VERIFICATION COMPLETED");

        #20;
        $finish;

    end

endmodule
