
`timescale 1ns/1ps

module tb_maxpool2x2_map;

    reg [6271:0] feature_map_flat;

    wire [1567:0] pooled_map_flat;

    integer i;
    integer errors = 0;

    MAXPOOL2X2_MAP dut (
        .feature_map_flat(feature_map_flat),
        .pooled_map_flat(pooled_map_flat)
    );

    initial begin

        // Initialize 14x14 feature map
        for (i = 0; i < 196; i = i + 1)
            feature_map_flat[i*32 +: 32] = i;

        #10;

        // First pooling block:
        // max(0, 1, 14, 15) = 15

        if ($signed(pooled_map_flat[31:0]) == 15)
            $display("TEST 1 PASSED: First pooled value");
        else begin
            $display("TEST 1 FAILED");
            errors = errors + 1;
        end

        // Last pooling block:
        // max(180,181,194,195) = 195

        if ($signed(pooled_map_flat[48*32 +: 32]) == 195)
            $display("TEST 2 PASSED: Last pooled value");
        else begin
            $display("TEST 2 FAILED");
            errors = errors + 1;
        end

        // Signed negative values
        feature_map_flat[0*32 +: 32] = -10;
        feature_map_flat[1*32 +: 32] = -3;
        feature_map_flat[14*32 +: 32] = -7;
        feature_map_flat[15*32 +: 32] = -8;

        #10;

        if ($signed(pooled_map_flat[31:0]) == -3)
            $display("TEST 3 PASSED: Signed max pooling");
        else begin
            $display("TEST 3 FAILED");
            errors = errors + 1;
        end

        $display("--------------------------------");

        $display("POOLED FEATURE MAP = 7 x 7");
        $display("TOTAL POOLING BLOCKS = 49");
        $display("TOTAL ERRORS = %0d", errors);

        if (errors == 0)
            $display("MAXPOOL MAP TEST PASSED");
        else
            $display("MAXPOOL MAP TEST FAILED");

        $display("--------------------------------");

        $finish;

    end

endmodule
