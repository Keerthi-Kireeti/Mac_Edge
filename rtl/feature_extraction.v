
module FEATURE_EXTRACTION (

    input wire [1567:0] pooled_map1_flat,
    input wire [1567:0] pooled_map2_flat,

    output reg signed [37:0] sum1,
    output reg signed [37:0] sum2,

    output reg signed [31:0] max1,
    output reg signed [31:0] max2,

    output reg signed [31:0] min1,
    output reg signed [31:0] min2,

    output reg signed [31:0] average1,
    output reg signed [31:0] average2

);

    integer i;

    reg signed [31:0] value1;
    reg signed [31:0] value2;

    always @(*) begin

        // Initialize accumulators
        sum1 = 38'sd0;
        sum2 = 38'sd0;

        max1 = $signed(pooled_map1_flat[31:0]);
        max2 = $signed(pooled_map2_flat[31:0]);

        min1 = $signed(pooled_map1_flat[31:0]);
        min2 = $signed(pooled_map2_flat[31:0]);

        // Process all 49 values
        for (i = 0; i < 49; i = i + 1) begin

            value1 = $signed(
                pooled_map1_flat[i*32 +: 32]
            );

            value2 = $signed(
                pooled_map2_flat[i*32 +: 32]
            );

            // Sum
            sum1 = sum1 + value1;
            sum2 = sum2 + value2;

            // Maximum for Filter 1
            if (value1 > max1)
                max1 = value1;

            // Maximum for Filter 2
            if (value2 > max2)
                max2 = value2;

            // Minimum for Filter 1
            if (value1 < min1)
                min1 = value1;

            // Minimum for Filter 2
            if (value2 < min2)
                min2 = value2;

        end

        // Integer average
        average1 = sum1 / 49;
        average2 = sum2 / 49;

    end

endmodule
