module AI_REQUANTIZATION (
    input wire signed [31:0] accum,
    input wire signed [31:0] multiplier_q31,
    input wire signed [31:0] zero_point,
    input wire [1:0] saturate_mode,
    output reg signed [31:0] result
);
    reg signed [63:0] scaled;
    reg signed [63:0] rounded;

    always @* begin
        scaled = accum * multiplier_q31;
        // Q31 round-to-nearest with ties toward +infinity. Keep this exact
        // rule in the software golden reference as well.
        rounded = (scaled + 64'sd1073741824) >>> 31;
        rounded = rounded + zero_point;

        if (saturate_mode == 2'b01) begin
            if (rounded > 64'sd127)
                rounded = 64'sd127;
            else if (rounded < -64'sd128)
                rounded = -64'sd128;
        end else if (saturate_mode == 2'b10) begin
            if (rounded > 64'sd2147483647)
                rounded = 64'sd2147483647;
            else if (rounded < -64'sd2147483648)
                rounded = -64'sd2147483648;
        end else if (saturate_mode == 2'b11) begin
            if (rounded > 64'sd255)
                rounded = 64'sd255;
            else if (rounded < 0)
                rounded = 0;
        end

        result = rounded[31:0];
    end
endmodule
