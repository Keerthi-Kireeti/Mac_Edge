
module FEATURE_SEQ_PHYSICAL_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    output wire done
);

    reg [1567:0] map1_bus;
    reg [1567:0] map2_bus;

    integer i;

    wire signed [37:0] sum1;
    wire signed [37:0] sum2;

    wire signed [31:0] max1;
    wire signed [31:0] max2;

    wire signed [31:0] min1;
    wire signed [31:0] min2;

    wire signed [31:0] avg1;
    wire signed [31:0] avg2;

    initial begin
        for (i = 0; i < 49; i = i + 1) begin
            map1_bus[i*32 +: 32] = i * 10;
            map2_bus[i*32 +: 32] = i * 20;
        end
    end

    FEATURE_SEQ_TOP dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .map1(map1_bus),
        .map2(map2_bus),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .avg1(avg1),
        .avg2(avg2),
        .done(done)
    );

endmodule
