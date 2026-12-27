module AI_ACTIVATION (
    input wire signed [31:0] input_value,
    input wire [1:0] activation_mode,
    input wire signed [31:0] activation_zero_point,
    output wire signed [31:0] output_value
);
    assign output_value =
        (activation_mode == 2'b01 && input_value < activation_zero_point)
        ? activation_zero_point : input_value;
endmodule
