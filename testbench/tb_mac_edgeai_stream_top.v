`timescale 1ns/1ps

module tb_mac_edgeai_stream_top;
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
    wire signed [37:0] sum1;
    wire signed [37:0] sum2;
    wire signed [31:0] max1;
    wire signed [31:0] max2;
    wire signed [31:0] min1;
    wire signed [31:0] min2;
    wire signed [31:0] average1;
    wire signed [31:0] average2;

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

    integer i;
    integer errors;
    integer prev_conv_count;

    always #5 clk = ~clk;

    MAC_EDGEAI_STREAM_TOP dut (
        .clk(clk), .reset(reset), .start(start),
        .input_data(input_data), .input_valid(input_valid),
        .input_ready(input_ready), .mode(mode),
        .filter1_kernel(filter1_kernel), .filter2_kernel(filter2_kernel),
        .output_valid(output_valid), .done(done),
        .sum1(sum1), .sum2(sum2), .max1(max1), .max2(max2),
        .min1(min1), .min2(min2), .average1(average1),
        .average2(average2)
    );

    TWO_FILTER_CONV_CONTROLLER ref_conv (
        .clk(clk), .reset(reset), .start(start), .mode(mode),
        .filter1_kernel(filter1_kernel), .filter2_kernel(filter2_kernel),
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

    always @(posedge clk) begin
        if (dut.conv_windows_processed != prev_conv_count) begin
            prev_conv_count = dut.conv_windows_processed;
            if ((dut.conv_windows_processed % 10) == 0)
                $display("TRACE conv=%0d line_pending=%b line_done=%b pool_input_ready=%b conv_state=%0d",
                         dut.conv_windows_processed,
                         dut.line_inst.window_pending,
                         dut.line_inst.done,
                         dut.pool_input_ready,
                         dut.conv_inst.state);
        end
    end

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
        prev_conv_count = 0;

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

        wait (done && ref_done);
        repeat (3) @(negedge clk);

        for (i = 0; i < 49; i = i + 1) begin
            if (0) begin
                $display("placeholder");
            end
        end

        if (sum1 !== ref_sum1 || sum2 !== ref_sum2 ||
            max1 !== ref_max1 || max2 !== ref_max2 ||
            min1 !== ref_min1 || min2 !== ref_min2 ||
            average1 !== ref_average1 ||
            average2 !== ref_average2)
            errors = errors + 1;

        $display("STREAM ref sums: %0d %0d  dut: %0d %0d",
                 ref_sum1, ref_sum2, sum1, sum2);
        $display("STREAM ref extrema: %0d/%0d %0d/%0d",
                 ref_max1, ref_min1, ref_max2, ref_min2);
        $display("STREAM ref averages: %0d %0d  dut: %0d %0d",
                 ref_average1, ref_average2,
                 average1, average2);

        if (errors == 0)
            $display("MAC EDGEAI STREAM TOP TEST PASSED");
        else
            $display("MAC EDGEAI STREAM TOP FAILED: errors=%0d", errors);
        $finish;
    end

    initial begin
        #10000000;
        $display("TIMEOUT: MAC EdgeAI streaming top line=%0d conv=%0d pool_done=%b p1=%0d p2=%0d feature_ready=%b",
                 dut.line_windows_processed,
                 dut.conv_windows_processed,
                 dut.pool_done,
                 dut.pooled1_count,
                 dut.pooled2_count,
                 dut.feature_input_ready);
        $display("DEBUG conv_state=%0d line_pending=%b pool_ready1=%b pool_ready2=%b pool_input_ready=%b",
                 dut.conv_inst.state,
                 dut.line_inst.window_pending,
                 dut.pooled1_ready,
                 dut.pooled2_ready,
                 dut.pool_input_ready);
        $finish;
    end
endmodule
