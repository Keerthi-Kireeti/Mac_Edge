module AI_APPROX_MAC (
    input wire signed [8:0] activation,
    input wire signed [7:0] weight,
    input wire signed [31:0] accumulator,
    input wire [1:0] precision_mode,
    output wire signed [31:0] mac_result
);
    wire signed [16:0] exact_product;
    reg signed [16:0] approximate_product;

    assign exact_product = activation * weight;

    always @* begin
        case (precision_mode)
            2'b00: approximate_product = exact_product;
            2'b01: approximate_product = exact_product & 17'h1fffe;
            2'b10: approximate_product = exact_product & 17'h1fffc;
            2'b11: approximate_product = exact_product & 17'h1fff8;
            default: approximate_product = exact_product;
        endcase
    end

    assign mac_result = accumulator +
        {{15{approximate_product[16]}}, approximate_product};
endmodule
