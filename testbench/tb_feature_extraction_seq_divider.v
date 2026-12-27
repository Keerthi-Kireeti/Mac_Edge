`timescale 1ns/1ps

module tb_feature_extraction_seq_divider;

    reg clk = 0;
    reg reset = 1;
    reg start = 0;
    reg [1567:0] map1 = 0;
    reg [1567:0] map2 = 0;

    wire signed [37:0] sum1, sum2;
    wire signed [31:0] max1, max2, min1, min2, average1, average2;
    wire done;

    integer i;
    integer errors = 0;

    FEATURE_EXTRACTION_SEQ dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .pooled_map1_flat(map1),
        .pooled_map2_flat(map2),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .average1(average1),
        .average2(average2),
        .done(done)
    );

    always #5 clk = ~clk;

    task launch;
    begin
        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done == 1'b1);
        @(negedge clk);
    end
    endtask

    task check_value;
        input condition;
        input [8*80-1:0] message;
    begin
        if (condition)
            $display("PASS: %0s", message);
        else begin
            $display("FAIL: %0s", message);
            errors = errors + 1;
        end
    end
    endtask

    initial begin
        $dumpfile("simulation/feature_extraction_seq_divider.vcd");
        $dumpvars(0, tb_feature_extraction_seq_divider);

        // Reset.
        repeat (3) @(negedge clk);
        reset = 0;

        // Test 1: +50 / 49 = +1 (truncation toward zero).
        // Test 2: -50 / 49 = -1 (truncation toward zero).
        map1 = 0;
        map2 = 0;
        map1[31:0] = 32'sd50;
        map2[31:0] = -32'sd50;
        launch();

        check_value(sum1 == 38'sd50 && average1 == 32'sd1,
                    "positive non-multiple: 50 / 49 = 1");
        check_value(sum2 == -38'sd50 && average2 == -32'sd1,
                    "negative non-multiple: -50 / 49 = -1");
        check_value(max1 == 50 && min1 == 0 &&
                    max2 == 0 && min2 == -50,
                    "signed maximum and minimum");

        // Wait for FINISH to return to IDLE after start is low.
        @(negedge clk);

        // Test 3: all 49 values at the most-negative signed 32-bit value.
        // The average must remain exactly -2147483648.
        map1 = 0;
        map2 = 0;
        for (i = 0; i < 49; i = i + 1)
            map2[i*32 +: 32] = 32'h80000000;
        launch();

        check_value(sum2 == -38'sd105226698752,
                    "38-bit sum handles 49 times INT32_MIN");
        check_value(average2 == 32'sh80000000,
                    "average preserves INT32_MIN exactly");
        check_value(max2 == 32'sh80000000 &&
                    min2 == 32'sh80000000,
                    "extrema handle INT32_MIN");

        $display("-----------------------------------------");
        $display("DIVIDER TESTS COMPLETE: errors=%0d", errors);
        if (errors == 0)
            $display("ITERATIVE DIVIDER TEST PASSED");
        else
            $display("ITERATIVE DIVIDER TEST FAILED");
        $finish;
    end

    initial begin
        #100000;
        $display("ERROR: testbench timeout");
        $finish;
    end

endmodule
