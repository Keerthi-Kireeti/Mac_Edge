
module MAXPOOL2X2 (
    input wire signed [31:0] pixel0,
    input wire signed [31:0] pixel1,
    input wire signed [31:0] pixel2,
    input wire signed [31:0] pixel3,

    output reg signed [31:0] pooled_value
);

    always @(*) begin

        pooled_value = pixel0;

        if (pixel1 > pooled_value)
            pooled_value = pixel1;

        if (pixel2 > pooled_value)
            pooled_value = pixel2;

        if (pixel3 > pooled_value)
            pooled_value = pixel3;

    end

endmodule
