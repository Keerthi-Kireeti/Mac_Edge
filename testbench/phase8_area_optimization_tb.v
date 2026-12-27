`timescale 1ns/1ps

module phase8_area_optimization_tb;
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

    reg ref_start;
    wire [6271:0] ref_feature1;
    wire [6271:0] ref_feature2;
    wire [1567:0] ref_pooled1;
    wire [1567:0] ref_pooled2;
    wire ref_done;
    wire signed [37:0] ref_sum1;
    wire signed [37:0] ref_sum2;
    wire signed [31:0] ref_max1;
    wire signed [31:0] ref_max2;
    wire signed [31:0] ref_min1;
    wire signed [31:0] ref_min2;
    wire signed [31:0] ref_average1;
    wire signed [31:0] ref_average2;
    wire [31:0] ref_digest;

    integer i;
    integer errors;

    always #5 clk = ~clk;

    AREA_OPTIMIZED_TOP dut (
        .clk(clk), .reset(reset), .start(start),
        .input_data(input_data), .input_valid(input_valid),
        .input_ready(input_ready), .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .output_valid(output_valid), .done(done),
        .result_digest(result_digest)
    );

    TWO_FILTER_CONV_CONTROLLER ref_conv (
        .clk(clk), .reset(reset), .start(ref_start), .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .feature_map1_flat(ref_feature1),
        .feature_map2_flat(ref_feature2),
        .windows_processed(),
        .done(ref_done)
    );

    TWO_FILTER_MAXPOOL ref_pool (
        .feature_map1_flat(ref_feature1),
        .feature_map2_flat(ref_feature2),
        .pooled_map1_flat(ref_pooled1),
        .pooled_map2_flat(ref_pooled2)
    );

    FEATURE_EXTRACTION ref_feature (
        .pooled_map1_flat(ref_pooled1),
        .pooled_map2_flat(ref_pooled2),
        .sum1(ref_sum1), .sum2(ref_sum2),
        .max1(ref_max1), .max2(ref_max2),
        .min1(ref_min1), .min2(ref_min2),
        .average1(ref_average1), .average2(ref_average2)
    );

    assign ref_digest =
        ref_sum1[31:0] ^ ref_sum2[31:0] ^
        {26'b0, ref_sum1[37:32]} ^ {26'b0, ref_sum2[37:32]} ^
        ref_max1 ^ ref_max2 ^ ref_min1 ^ ref_min2 ^
        ref_average1 ^ ref_average2;

    always @(posedge clk) begin
        if (dut.pool_valid)
            $display("TRACE poolvalid phase=%b p1=%0d p2=%0d pool1=%0d pool2=%0d",
                     dut.pool1_phase, dut.pool1_count, dut.pool2_count,
                     dut.pool1_data, dut.pool2_data);
    end

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        ref_start = 0;
        input_data = 0;
        input_valid = 0;
        mode = 2'b00;
        filter1_kernel = {9{8'h01}};
        filter2_kernel = {9{8'h02}};
        errors = 0;

        $dumpfile("simulation/phase8_area_activity.vcd");
        $dumpvars(0, phase8_area_optimization_tb);

        repeat (3) @(negedge clk);
        reset = 0;

        start = 1;
        ref_start = 1;
        @(negedge clk);
        start = 0;
        ref_start = 0;

        for (i = 0; i < 256; i = i + 1) begin
            while (!input_ready)
                @(negedge clk);
            input_data = i - 128;
            input_valid = 1;
            @(negedge clk);
            input_valid = 0;
        end

        wait (done && ref_done);
        repeat (3) @(negedge clk);

        if (result_digest !== ref_digest) begin
            $display("FAIL: area digest %h != reference %h",
                     result_digest, ref_digest);
            errors = errors + 1;
        end

        if (dut.feature_inst.sum1 !== ref_sum1 ||
            dut.feature_inst.sum2 !== ref_sum2 ||
            dut.feature_inst.max1 !== ref_max1 ||
            dut.feature_inst.max2 !== ref_max2 ||
            dut.feature_inst.min1 !== ref_min1 ||
            dut.feature_inst.min2 !== ref_min2 ||
            dut.feature_inst.average1 !== ref_average1 ||
            dut.feature_inst.average2 !== ref_average2) begin
            $display("FAIL: area optimized internal feature mismatch");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PHASE8 AREA OPTIMIZATION TEST PASSED");
        else
            $display("PHASE8 AREA OPTIMIZATION FAILED: errors=%0d",
                     errors);
        $finish;
    end

    initial begin
        #1000000;
        $display("TIMEOUT: phase8 area line_ready=%b pool_valid=%b pool1_phase=%b p1=%0d p2=%0d feature_done=%b",
                 dut.line_ready,
                 dut.pool_valid,
                 dut.pool1_phase,
                 dut.pool1_count,
                 dut.pool2_count,
                 dut.feature_done);
        $display("DEBUG feature_state=%0d divider_count=%0d feature_ready=%b feature_valid=%b",
                 dut.feature_inst.state,
                 dut.feature_inst.divide_count,
                 dut.feature_ready,
                 dut.feature_valid);
        $finish;
    end
endmodule
