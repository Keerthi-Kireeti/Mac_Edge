module MAC_TIMING_WRAPPER (
    input wire clk,
    input wire [36:0] input_bus,
    output reg [32:0] output_bus
);

    reg [36:0] input_reg;
    wire [32:0] mac_output;

    INTEGRATED_APPROX_MAC mac_inst (
        .input_bus(input_reg),
        .output_bus(mac_output)
    );

    always @(posedge clk) begin
        input_reg <= input_bus;
        output_bus <= mac_output;
    end

endmodule