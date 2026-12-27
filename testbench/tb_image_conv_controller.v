
`timescale 1ns/1ps

module tb_image_conv_controller;

    reg clk = 0;
    reg reset = 0;
    reg start = 0;

    reg [1:0] mode;

    reg [71:0] weight_kernel;

    wire done;
    wire [7:0] windows_processed;

    integer errors = 0;

    IMAGE_CONV_CONTROLLER dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .mode(mode),
        .weight_kernel(weight_kernel),

        .done(done),
        .windows_processed(windows_processed)
    );

    always #5 clk = ~clk;

    initial begin

        $dumpfile("simulation/image_convolution.vcd");
        $dumpvars(0, tb_image_conv_controller);

        // Reset system
        reset = 1;
        #20;

        @(negedge clk);
        reset = 0;

        // All nine kernel weights = 1
        weight_kernel = {9{8'd1}};

        // Exact multiplication mode
        mode = 2'b00;

        // Start complete image processing
        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        // Wait until all 196 windows finish
        wait(done == 1);
        #1;

        $display("-----------------------------------");

        $display("WINDOWS PROCESSED = %0d",
                 windows_processed);

        $display("FIRST FEATURE MAP VALUE = %0d",
                 dut.feature_map[0]);

        $display("LAST FEATURE MAP VALUE = %0d",
                 dut.feature_map[195]);

        if (windows_processed != 196) begin
            $display("WINDOW COUNT FAILED");
            errors = errors + 1;
        end

        if (dut.feature_map[0] != 0) begin
            $display("FIRST FEATURE VALUE FAILED");
            errors = errors + 1;
        end

        if (dut.feature_map[195] != 990) begin
            $display("LAST FEATURE VALUE FAILED");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("FULL IMAGE CONVOLUTION PASSED");
        else
            $display("FULL IMAGE CONVOLUTION FAILED");

        $display("TOTAL ERRORS = %0d", errors);

        $display("-----------------------------------");

        #20;
        $finish;

    end

endmodule
