module AI_POOLING (
    input wire signed [31:0] value0,
    input wire signed [31:0] value1,
    input wire signed [31:0] value2,
    input wire signed [31:0] value3,
    output wire signed [31:0] pooled_value
);
    wire signed [31:0] max01;
    wire signed [31:0] max23;
    assign max01 = (value0 > value1) ? value0 : value1;
    assign max23 = (value2 > value3) ? value2 : value3;
    assign pooled_value = (max01 > max23) ? max01 : max23;
endmodule
