`timescale 1ns/1ps

module tb_full_edge_ai_stream;

    reg clk;
    reg reset;
    reg start;
    reg [1:0] mode;
    reg [71:0] filter1_kernel;
    reg [71:0] filter2_kernel;

    wire [7:0] windows_processed;
    wire conv_done;
    wire feature_done;
    wire done;
    wire input_ready;
    wire [6271:0] feature_map1_flat;
    wire [6271:0] feature_map2_flat;
    wire [1567:0] pooled_map1_flat;
    wire [1567:0] pooled_map2_flat;
    wire signed [37:0] sum1;
    wire signed [37:0] sum2;
    wire signed [31:0] max1;
    wire signed [31:0] max2;
    wire signed [31:0] min1;
    wire signed [31:0] min2;
    wire signed [31:0] average1;
    wire signed [31:0] average2;

    wire [6271:0] ref_feature_map1_flat;
    wire [6271:0] ref_feature_map2_flat;
    wire [1567:0] ref_pooled_map1_flat;
    wire [1567:0] ref_pooled_map2_flat;
    wire ref_conv_done;
    wire signed [37:0] ref_sum1;
    wire signed [37:0] ref_sum2;
    wire signed [31:0] ref_max1;
    wire signed [31:0] ref_max2;
    wire signed [31:0] ref_min1;
    wire signed [31:0] ref_min2;
    wire signed [31:0] ref_average1;
    wire signed [31:0] ref_average2;
    wire [7:0] ref_windows_processed;

    integer i;
    integer errors;
    integer stream_cycles;

    always #5 clk = ~clk;

    FULL_EDGE_AI_STREAM_TOP dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .windows_processed(windows_processed),
        .conv_done(conv_done),
        .feature_done(feature_done),
        .done(done),
        .input_ready(input_ready),
        .feature_map1_flat(feature_map1_flat),
        .feature_map2_flat(feature_map2_flat),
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

    TWO_FILTER_CONV_CONTROLLER ref_conv (
        .clk(clk),
        .reset(reset),
        .start(start),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .feature_map1_flat(ref_feature_map1_flat),
        .feature_map2_flat(ref_feature_map2_flat),
        .windows_processed(ref_windows_processed),
        .done(ref_conv_done)
    );

    TWO_FILTER_MAXPOOL ref_pool (
        .feature_map1_flat(ref_feature_map1_flat),
        .feature_map2_flat(ref_feature_map2_flat),
        .pooled_map1_flat(ref_pooled_map1_flat),
        .pooled_map2_flat(ref_pooled_map2_flat)
    );

    FEATURE_EXTRACTION ref_feature (
        .pooled_map1_flat(ref_pooled_map1_flat),
        .pooled_map2_flat(ref_pooled_map2_flat),
        .sum1(ref_sum1),
        .sum2(ref_sum2),
        .max1(ref_max1),
        .max2(ref_max2),
        .min1(ref_min1),
        .min2(ref_min2),
        .average1(ref_average1),
        .average2(ref_average2)
    );

    always @(posedge clk) begin
        if (reset)
            stream_cycles <= 0;
        else if (start || dut.state != 3'd0)
            stream_cycles <= stream_cycles + 1;
    end

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        mode = 2'b00;
        filter1_kernel = {9{8'h01}};
        filter2_kernel = {9{8'h02}};
        errors = 0;
        stream_cycles = 0;

        $dumpfile("simulation/phase4_integrated_pipeline.vcd");
        $dumpvars(0, tb_full_edge_ai_stream);

        repeat (3) @(negedge clk);
        reset = 0;
        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;

        wait (done && ref_conv_done);
        @(negedge clk);

        if (windows_processed != 8'd196 ||
            ref_windows_processed != 8'd196) begin
            $display("FAIL: convolution window count");
            errors = errors + 1;
        end

        for (i = 0; i < 49; i = i + 1) begin
            if (pooled_map1_flat[i*32 +: 32] !==
                ref_pooled_map1_flat[i*32 +: 32]) begin
                $display("FAIL: pooled filter1 index %0d", i);
                errors = errors + 1;
            end
            if (pooled_map2_flat[i*32 +: 32] !==
                ref_pooled_map2_flat[i*32 +: 32]) begin
                $display("FAIL: pooled filter2 index %0d", i);
                errors = errors + 1;
            end
        end

        if (feature_map1_flat !== ref_feature_map1_flat ||
            feature_map2_flat !== ref_feature_map2_flat) begin
            $display("FAIL: convolution feature maps differ");
            errors = errors + 1;
        end

        if (sum1 !== ref_sum1 || sum2 !== ref_sum2 ||
            max1 !== ref_max1 || max2 !== ref_max2 ||
            min1 !== ref_min1 || min2 !== ref_min2 ||
            average1 !== ref_average1 ||
            average2 !== ref_average2) begin
            $display("FAIL: extracted eight-feature values differ");
            errors = errors + 1;
        end

        $display("FILTER1 ref_sum=%0d stream_sum=%0d",
                 ref_sum1, sum1);
        $display("FILTER2 ref_sum=%0d stream_sum=%0d",
                 ref_sum2, sum2);
        $display("STREAM_CYCLES=%0d", stream_cycles);
        $display("FEATURE_DONE=%b CONV_DONE=%b",
                 feature_done, conv_done);

        if (errors == 0)
            $display("FULL EDGE AI STREAM PIPELINE TEST PASSED");
        else
            $display("FULL EDGE AI STREAM PIPELINE FAILED: errors=%0d", errors);
        $finish;
    end

    initial begin
        #500000;
        $display("TIMEOUT: full edge AI streaming pipeline");
        $finish;
    end

endmodule
