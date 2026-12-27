module TIMING_OPTIMIZED_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    input wire signed [7:0] input_data,
    input wire input_valid,
    output wire input_ready,
    input wire [1:0] mode,
    input wire [71:0] filter1_kernel,
    input wire [71:0] filter2_kernel,
    output wire output_valid,
    output wire done,
    output wire [31:0] result_digest
);

    wire area_output_valid;
    wire area_done;
    wire [31:0] area_digest;
    reg [31:0] digest_stage1;
    reg [31:0] digest_stage2;
    reg valid_stage1;
    reg valid_stage2;

    AREA_OPTIMIZED_TOP area_inst (
        .clk(clk),
        .reset(reset),
        .start(start),
        .input_data(input_data),
        .input_valid(input_valid),
        .input_ready(input_ready),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .output_valid(area_output_valid),
        .done(area_done),
        .result_digest(area_digest)
    );

    assign result_digest = digest_stage2;
    assign output_valid = valid_stage2;
    assign done = valid_stage2;

    always @(posedge clk) begin
        if (reset) begin
            digest_stage1 <= 0;
            digest_stage2 <= 0;
            valid_stage1 <= 0;
            valid_stage2 <= 0;
        end else begin
            digest_stage1 <= area_digest;
            valid_stage1 <= area_output_valid;
            digest_stage2 <= digest_stage1;
            valid_stage2 <= valid_stage1;
        end
    end
endmodule
