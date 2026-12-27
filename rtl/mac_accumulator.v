
module APPROX_MAC_ACCUMULATOR (
    input wire clk,
    input wire reset,
    input wire clear,
    input wire accumulate,

    input wire signed [7:0] x,
    input wire signed [7:0] w,
    input wire [1:0] mode,

    output reg signed [31:0] accumulator
);

    wire [36:0] mac_input_bus;
    wire [32:0] mac_output_bus;

    assign mac_input_bus = {
        x,
        w,
        16'b0,
        mode,
        3'b000
    };

    INTEGRATED_APPROX_MAC mac_inst (
        .input_bus(mac_input_bus),
        .output_bus(mac_output_bus)
    );

    always @(posedge clk) begin
        if (reset)
            accumulator <= 32'sd0;

        else if (clear)
            accumulator <= 32'sd0;

        else if (accumulate)
            accumulator <= accumulator
                         + $signed(mac_output_bus[31:0]);
    end

endmodule
