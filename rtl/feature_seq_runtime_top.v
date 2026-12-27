
module FEATURE_SEQ_RUNTIME_TOP (
    input wire clk,
    input wire reset,
    input wire start,

    input wire write_en,
    input wire write_map,
    input wire [5:0] write_addr,
    input wire signed [31:0] write_data,

    output wire done,
    output wire [31:0] result_digest
);

    reg [31:0] map1_mem [0:48];
    reg [31:0] map2_mem [0:48];

    reg [1567:0] map1_bus;
    reg [1567:0] map2_bus;

    integer j;

    wire signed [37:0] sum1;
    wire signed [37:0] sum2;

    wire signed [31:0] max1;
    wire signed [31:0] max2;

    wire signed [31:0] min1;
    wire signed [31:0] min2;

    wire signed [31:0] avg1;
    wire signed [31:0] avg2;

    always @(posedge clk) begin
        if (write_en && write_addr < 49) begin
            if (write_map == 1'b0)
                map1_mem[write_addr] <= write_data;
            else
                map2_mem[write_addr] <= write_data;
        end
    end

    always @(*) begin
        for (j = 0; j < 49; j = j + 1) begin
            map1_bus[j*32 +: 32] = map1_mem[j];
            map2_bus[j*32 +: 32] = map2_mem[j];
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

    assign result_digest =
        sum1[31:0] ^
        {26'b0, sum1[37:32]} ^
        sum2[31:0] ^
        {26'b0, sum2[37:32]} ^
        max1 ^ max2 ^
        min1 ^ min2 ^
        avg1 ^ avg2;

endmodule
