// Small-pin-count wrapper for iCE40 placement/timing.
// The input stream is runtime-driven; no large feature-map buses or
// constant feature-map contents are present.
module FEATURE_STREAM_PHYSICAL_TOP #(
    parameter ITERATIVE_DIVIDER = 1
) (
    input wire clk,
    input wire reset,
    input wire start,
    input wire data_valid,
    input wire signed [31:0] data_in,

    output wire input_ready,
    output wire done,
    output wire [31:0] result_digest
);

    wire signed [37:0] sum1;
    wire signed [37:0] sum2;
    wire signed [31:0] max1;
    wire signed [31:0] max2;
    wire signed [31:0] min1;
    wire signed [31:0] min2;
    wire signed [31:0] average1;
    wire signed [31:0] average2;

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(ITERATIVE_DIVIDER)
    ) dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .data_valid(data_valid),
        .data_in(data_in),
        .input_ready(input_ready),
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

    // All eight result values affect observable top-level outputs.
    assign result_digest =
        sum1[31:0] ^
        {{26{1'b0}}, sum1[37:32]} ^
        sum2[31:0] ^
        {{26{1'b0}}, sum2[37:32]} ^
        max1 ^ max2 ^
        min1 ^ min2 ^
        average1 ^ average2;

endmodule
