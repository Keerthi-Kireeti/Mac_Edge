`include "model/weights/model_config.vh"

module MAC_EDGEAI_INFERENCE_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] precision_mode,
    input wire [7:0] input_data,
    input wire input_valid,
    output wire input_ready,
    output wire [3:0] predicted_class,
    output wire done
);
    reg [7:0] conv_weights_mem [0:71];
    reg [31:0] conv_bias_mem [0:7];
    reg [7:0] fc_weights_mem [0:13519];
    reg [31:0] fc_bias_mem [0:9];
    reg [31:0] fc_requant_mem [0:9];
    reg [31:0] conv_requant_mem [0:7];
    wire [575:0] conv_weights_flat;
    wire [255:0] conv_bias_flat;
    wire [255:0] conv_requant_multipliers;
    reg [7:0] fc_weight_data;
    wire [31:0] fc_bias_data;
    wire [319:0] fc_requant_multipliers;
    genvar g0;
    genvar g1;
    genvar g2;
    genvar g3;
    genvar g4;
    wire [13:0] fc_weight_address;
    wire [3:0] fc_bias_address;
    wire inference_input_ready;

    generate
        for (g0 = 0; g0 < 72; g0 = g0 + 1)
            assign conv_weights_flat[g0*8 +: 8] = conv_weights_mem[g0];
        for (g1 = 0; g1 < 8; g1 = g1 + 1)
            assign conv_bias_flat[g1*32 +: 32] = conv_bias_mem[g1];
        for (g4 = 0; g4 < 10; g4 = g4 + 1)
            assign fc_requant_multipliers[g4*32 +: 32] = fc_requant_mem[g4];
        for (g0 = 0; g0 < 8; g0 = g0 + 1)
            assign conv_requant_multipliers[g0*32 +: 32] = conv_requant_mem[g0];
    endgenerate
    wire inference_done;

    assign input_ready = inference_input_ready;
    assign done = inference_done;
    assign fc_bias_data = fc_bias_mem[fc_bias_address];

    always @(posedge clk)
        fc_weight_data <= fc_weights_mem[fc_weight_address];

    initial begin
        $readmemh("model/weights/conv_weights.mem", conv_weights_mem);
        $readmemh("model/weights/conv_bias.mem", conv_bias_mem);
        $readmemh("model/weights/fc_weights.mem", fc_weights_mem);
        $readmemh("model/weights/fc_bias.mem", fc_bias_mem);
        $readmemh("model/weights/conv_requant.mem", conv_requant_mem);
        $readmemh("model/weights/fc_requant.mem", fc_requant_mem);
    end

    AI_INFERENCE_CONTROLLER inference_inst (
        .clk(clk),
        .reset(reset),
        .start(start),
        .input_data(input_data),
        .input_valid(input_valid),
        .precision_mode(precision_mode),
        .input_ready(inference_input_ready),
        .input_zero_point(`AI_INPUT_ZERO_POINT),
        .conv_zero_point(`AI_CONV_ZERO_POINT),
        .conv_weights_flat(conv_weights_flat),
        .conv_bias_flat(conv_bias_flat),
        .conv_requant_multipliers(conv_requant_multipliers),
        .fc_weight_data(fc_weight_data),
        .fc_bias_data(fc_bias_data),
        .fc_requant_multipliers(fc_requant_multipliers),
        .fc_zero_point(`AI_FC_ZERO_POINT),
        .fc_weight_address(fc_weight_address),
        .fc_bias_address(fc_bias_address),
        .predicted_class(predicted_class),
        .done(inference_done)
    );
endmodule
