module FEATURE_SEQ_TOP (
    input wire clk,
    input wire reset,
    input wire start,

    input wire [1567:0] map1,
    input wire [1567:0] map2,

    output wire signed [37:0] sum1,
    output wire signed [37:0] sum2,

    output wire signed [31:0] max1,
    output wire signed [31:0] max2,

    output wire signed [31:0] min1,
    output wire signed [31:0] min2,

    output wire signed [31:0] avg1,
    output wire signed [31:0] avg2,

    output wire done
);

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
        .average1(avg1),
        .average2(avg2),
        .done(done)
    );

endmodule