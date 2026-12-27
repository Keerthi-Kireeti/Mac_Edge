
module INTEGRATED_APPROX_MAC (
    input  [36:0] input_bus,
    output reg [32:0] output_bus
);

    wire signed [7:0] X = input_bus[36:29];
    wire signed [7:0] W = input_bus[28:21];
    wire signed [15:0] B = input_bus[20:5];

    wire [1:0] mode = input_bus[4:3];
    wire [2:0] features = input_bus[2:0];

    reg signed [15:0] product;
    reg signed [15:0] approx_product;
    reg signed [31:0] mac_result;

    always @(*) begin

        product = X * W;

        case (mode)
            2'b00: approx_product = product;
            2'b01: approx_product = product & 16'hFFFE;
            2'b10: approx_product = product & 16'hFFFC;
            2'b11: approx_product = product & 16'hFFF8;
            default: approx_product = product;
        endcase

        mac_result =
            {{16{approx_product[15]}}, approx_product}
            + {{16{B[15]}}, B};

        output_bus[31:0] = mac_result;
        output_bus[32] = (features == 3'b111);

    end

endmodule
