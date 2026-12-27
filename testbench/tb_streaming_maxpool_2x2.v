`timescale 1ns/1ps

module tb_streaming_maxpool_2x2;
    reg clk;
    reg reset;
    reg conv_valid;
    reg signed [31:0] conv1_data;
    reg signed [31:0] conv2_data;
    wire input_ready;
    reg pooled1_ready;
    reg pooled2_ready;
    wire pooled1_valid;
    wire pooled2_valid;
    wire signed [31:0] pooled1_data;
    wire signed [31:0] pooled2_data;
    wire done;

    reg [6271:0] conv_map1;
    reg [6271:0] conv_map2;
    reg [1567:0] ref_map1;
    reg [1567:0] ref_map2;

    integer i;
    integer j;
    integer errors;
    integer count1;
    integer count2;

    always #5 clk = ~clk;

    STREAMING_MAXPOOL_2X2 dut (
        .clk(clk), .reset(reset),
        .conv1_valid(conv_valid), .conv1_data(conv1_data),
        .conv2_valid(conv_valid), .conv2_data(conv2_data),
        .input_ready(input_ready),
        .pooled1_ready(pooled1_ready), .pooled2_ready(pooled2_ready),
        .pooled1_valid(pooled1_valid), .pooled2_valid(pooled2_valid),
        .pooled1_data(pooled1_data), .pooled2_data(pooled2_data),
        .done(done)
    );

    MAXPOOL2X2_MAP ref1 (
        .feature_map_flat(conv_map1),
        .pooled_map_flat(ref_map1)
    );

    MAXPOOL2X2_MAP ref2 (
        .feature_map_flat(conv_map2),
        .pooled_map_flat(ref_map2)
    );

    always @(posedge clk) begin
        if (pooled1_valid) begin
            if (pooled1_data !== ref_map1[count1*32 +: 32]) begin
                $display("FAIL: pooled1 index %0d dut=%0d ref=%0d",
                         count1, pooled1_data,
                         ref_map1[count1*32 +: 32]);
                errors = errors + 1;
            end
            count1 = count1 + 1;
        end
        if (pooled2_valid) begin
            if (pooled2_data !== ref_map2[count2*32 +: 32]) begin
                $display("FAIL: pooled2 index %0d dut=%0d ref=%0d",
                         count2, pooled2_data,
                         ref_map2[count2*32 +: 32]);
                errors = errors + 1;
            end
            count2 = count2 + 1;
        end
    end

    initial begin
        clk = 0;
        reset = 1;
        conv_valid = 0;
        conv1_data = 0;
        conv2_data = 0;
        pooled1_ready = 1;
        pooled2_ready = 1;
        conv_map1 = 0;
        conv_map2 = 0;
        errors = 0;
        count1 = 0;
        count2 = 0;

        for (i = 0; i < 196; i = i + 1) begin
            conv_map1[i*32 +: 32] =
                ((i % 14) * 100) - (i / 14) * 37;
            conv_map2[i*32 +: 32] =
                -(((i % 14) * 83) - (i / 14) * 29);
        end

        repeat (3) @(negedge clk);
        reset = 0;

        for (i = 0; i < 196; i = i + 1) begin
            while (!input_ready)
                @(negedge clk);
            conv1_data = conv_map1[i*32 +: 32];
            conv2_data = conv_map2[i*32 +: 32];
            conv_valid = 1;
            @(negedge clk);
            conv_valid = 0;
        end

        wait (done);
        repeat (3) @(negedge clk);

        if (count1 == 49 && count2 == 49 && errors == 0)
            $display("STREAMING MAXPOOL 2X2 TEST PASSED");
        else
            $display("STREAMING MAXPOOL 2X2 FAILED: c1=%0d c2=%0d errors=%0d",
                     count1, count2, errors);
        $finish;
    end

    initial begin
        #500000;
        $display("TIMEOUT: streaming maxpool test");
        $finish;
    end
endmodule
