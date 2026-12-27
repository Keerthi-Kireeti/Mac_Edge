`timescale 1ns/1ps

module tb_feature_extraction_stream;

    reg clk;
    reg reset;
    reg start;
    reg data_valid;
    reg signed [31:0] data_in;

    wire ready_original;
    wire ready_iterative;
    wire done_original;
    wire done_iterative;

    wire signed [37:0] sum1_o, sum2_o;
    wire signed [37:0] sum1_i, sum2_i;
    wire signed [31:0] max1_o, max2_o, min1_o, min2_o;
    wire signed [31:0] max1_i, max2_i, min1_i, min2_i;
    wire signed [31:0] avg1_o, avg2_o;
    wire signed [31:0] avg1_i, avg2_i;

    integer errors;
    integer k;

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(0)
    ) original_dut (
        .clk(clk), .reset(reset), .start(start),
        .data_valid(data_valid), .data_in(data_in),
        .input_ready(ready_original),
        .sum1(sum1_o), .sum2(sum2_o),
        .max1(max1_o), .max2(max2_o),
        .min1(min1_o), .min2(min2_o),
        .average1(avg1_o), .average2(avg2_o),
        .done(done_original)
    );

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(1)
    ) iterative_dut (
        .clk(clk), .reset(reset), .start(start),
        .data_valid(data_valid), .data_in(data_in),
        .input_ready(ready_iterative),
        .sum1(sum1_i), .sum2(sum2_i),
        .max1(max1_i), .max2(max2_i),
        .min1(min1_i), .min2(min2_i),
        .average1(avg1_i), .average2(avg2_i),
        .done(done_iterative)
    );

    always #5 clk = ~clk;

    task send_sample;
        input signed [31:0] value;
        begin
            while (!(ready_original && ready_iterative))
                @(negedge clk);

            data_in = value;
            data_valid = 1'b1;
            @(negedge clk);
            data_valid = 1'b0;
            data_in = 32'sd0;
        end
    endtask

    initial begin
        clk = 1'b0;
        reset = 1'b1;
        start = 1'b0;
        data_valid = 1'b0;
        data_in = 32'sd0;
        errors = 0;

        repeat (3) @(negedge clk);
        reset = 1'b0;

        // Start one transaction.
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        // Map 1: sum = -50, average = -1 (truncation toward zero).
        send_sample(-32'sd50);
        for (k = 1; k < 49; k = k + 1)
            send_sample(32'sd0);

        // Map 2: sum = +50, average = +1.
        send_sample(32'sd50);
        for (k = 1; k < 49; k = k + 1)
            send_sample(32'sd0);

        wait (done_original && done_iterative);
        @(negedge clk);

        if (sum1_o !== -38'sd50 || sum1_i !== -38'sd50) begin
            $display("FAIL: map1 sum");
            errors = errors + 1;
        end
        if (sum2_o !== 38'sd50 || sum2_i !== 38'sd50) begin
            $display("FAIL: map2 sum");
            errors = errors + 1;
        end
        if (avg1_o !== -32'sd1 || avg1_i !== -32'sd1) begin
            $display("FAIL: map1 signed average");
            errors = errors + 1;
        end
        if (avg2_o !== 32'sd1 || avg2_i !== 32'sd1) begin
            $display("FAIL: map2 signed average");
            errors = errors + 1;
        end
        if (max1_o !== 32'sd0 || max1_i !== 32'sd0 ||
            min1_o !== -32'sd50 || min1_i !== -32'sd50) begin
            $display("FAIL: map1 extrema");
            errors = errors + 1;
        end
        if (max2_o !== 32'sd50 || max2_i !== 32'sd50 ||
            min2_o !== 32'sd0 || min2_i !== 32'sd0) begin
            $display("FAIL: map2 extrema");
            errors = errors + 1;
        end

        if (sum1_o !== sum1_i || sum2_o !== sum2_i ||
            max1_o !== max1_i || max2_o !== max2_i ||
            min1_o !== min1_i || min2_o !== min2_i ||
            avg1_o !== avg1_i || avg2_o !== avg2_i) begin
            $display("FAIL: original and iterative outputs differ");
            errors = errors + 1;
        end

        $display("Original:  sum1=%0d avg1=%0d max1=%0d min1=%0d",
                 sum1_o, avg1_o, max1_o, min1_o);
        $display("Iterative: sum1=%0d avg1=%0d max1=%0d min1=%0d",
                 sum1_i, avg1_i, max1_i, min1_i);
        $display("Original:  sum2=%0d avg2=%0d max2=%0d min2=%0d",
                 sum2_o, avg2_o, max2_o, min2_o);
        $display("Iterative: sum2=%0d avg2=%0d max2=%0d min2=%0d",
                 sum2_i, avg2_i, max2_i, min2_i);

        if (errors == 0)
            $display("STREAMING FEATURE EXTRACTION TEST PASSED");
        else
            $display("STREAMING FEATURE EXTRACTION FAILED: errors=%0d", errors);

        $finish;
    end

    initial begin
        #200000;
        $display("TIMEOUT: streaming test did not finish");
        $finish;
    end

endmodule
