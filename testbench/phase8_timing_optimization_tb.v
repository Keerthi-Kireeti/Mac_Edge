`timescale 1ns/1ps

module phase8_timing_optimization_tb;
    reg clk;
    reg reset;
    reg start;
    reg signed [7:0] input_data;
    reg input_valid;
    wire input_ready;
    reg [1:0] mode;
    reg [71:0] filter1_kernel;
    reg [71:0] filter2_kernel;
    wire output_valid;
    wire done;
    wire [31:0] result_digest;

    integer i;
    integer errors;

    always #5 clk = ~clk;

    TIMING_OPTIMIZED_TOP dut (
        .clk(clk), .reset(reset), .start(start),
        .input_data(input_data), .input_valid(input_valid),
        .input_ready(input_ready), .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .output_valid(output_valid), .done(done),
        .result_digest(result_digest)
    );

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        input_data = 0;
        input_valid = 0;
        mode = 2'b00;
        filter1_kernel = {9{8'h01}};
        filter2_kernel = {9{8'h02}};
        errors = 0;

        repeat (3) @(negedge clk);
        reset = 0;
        start = 1;
        @(negedge clk);
        start = 0;

        for (i = 0; i < 256; i = i + 1) begin
            while (!input_ready)
                @(negedge clk);
            input_data = i - 128;
            input_valid = 1;
            @(negedge clk);
            input_valid = 0;
        end

        wait (done);
        if (result_digest == 32'b0)
            errors = errors + 1;

        if (errors == 0)
            $display("PHASE8 TIMING OPTIMIZATION TEST PASSED");
        else
            $display("PHASE8 TIMING OPTIMIZATION FAILED");
        $finish;
    end

    initial begin
        #1000000;
        $display("TIMEOUT: timing optimization test");
        $finish;
    end
endmodule
