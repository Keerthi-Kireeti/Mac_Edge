// Streaming feature extraction for two 7x7 pooled feature maps.
// Feed exactly 49 signed 32-bit samples for map 1, then 49 for map 2.
// ITERATIVE_DIVIDER=0: combinational constant division by 49.
// ITERATIVE_DIVIDER=1: shared 38-cycle restoring divider by 49.
module FEATURE_EXTRACTION_STREAM #(
    parameter ITERATIVE_DIVIDER = 0
) (
    input wire clk,
    input wire reset,
    input wire start,

    input wire data_valid,
    input wire signed [31:0] data_in,
    output wire input_ready,

    output reg signed [37:0] sum1,
    output reg signed [37:0] sum2,

    output reg signed [31:0] max1,
    output reg signed [31:0] max2,

    output reg signed [31:0] min1,
    output reg signed [31:0] min2,

    output reg signed [31:0] average1,
    output reg signed [31:0] average2,

    output wire done
);

    localparam IDLE        = 3'd0;
    localparam COLLECT_MAP1= 3'd1;
    localparam DIVIDE_MAP1 = 3'd2;
    localparam COLLECT_MAP2= 3'd3;
    localparam DIVIDE_MAP2 = 3'd4;
    localparam FINISH      = 3'd5;

    reg [2:0] state;
    reg [5:0] index;

    reg signed [37:0] sum_accumulator;
    reg signed [31:0] running_max;
    reg signed [31:0] running_min;

    wire signed [37:0] extended_input;
    wire signed [37:0] sum_with_input;
    wire signed [31:0] max_with_input;
    wire signed [31:0] min_with_input;

    assign extended_input = {{6{data_in[31]}}, data_in};

    // The first accepted value initializes sum/max/min for each map.
    assign sum_with_input =
        (index == 6'd0) ? extended_input :
                          (sum_accumulator + extended_input);

    assign max_with_input =
        (index == 6'd0 || data_in > running_max) ? data_in : running_max;

    assign min_with_input =
        (index == 6'd0 || data_in < running_min) ? data_in : running_min;

    assign input_ready =
        (state == COLLECT_MAP1) || (state == COLLECT_MAP2);

    assign done = (state == FINISH);

    // Shared restoring divider registers. They are optimized away when
    // ITERATIVE_DIVIDER=0.
    reg [37:0] dividend_shift;
    reg [31:0] quotient_reg;
    reg [5:0] remainder_reg;
    reg [5:0] divide_count;
    reg divider_negative;

    wire [6:0] shifted_remainder;
    wire quotient_bit;
    wire [6:0] remainder_subtracted;
    wire [5:0] remainder_next;
    wire [31:0] quotient_next;

    assign shifted_remainder = {remainder_reg, dividend_shift[37]};
    assign quotient_bit = (shifted_remainder >= 7'd49);
    assign remainder_subtracted = shifted_remainder - 7'd49;
    assign remainder_next =
        quotient_bit ? remainder_subtracted[5:0] :
                       shifted_remainder[5:0];
    assign quotient_next = {quotient_reg[30:0], quotient_bit};

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            index <= 6'd0;

            sum_accumulator <= 38'sd0;
            running_max <= 32'sd0;
            running_min <= 32'sd0;

            sum1 <= 38'sd0;
            sum2 <= 38'sd0;
            max1 <= 32'sd0;
            max2 <= 32'sd0;
            min1 <= 32'sd0;
            min2 <= 32'sd0;
            average1 <= 32'sd0;
            average2 <= 32'sd0;

            dividend_shift <= 38'd0;
            quotient_reg <= 32'd0;
            remainder_reg <= 6'd0;
            divide_count <= 6'd0;
            divider_negative <= 1'b0;
        end else begin
            case (state)
                IDLE: begin
                    if (start) begin
                        index <= 6'd0;
                        sum_accumulator <= 38'sd0;
                        state <= COLLECT_MAP1;
                    end
                end

                COLLECT_MAP1: begin
                    if (data_valid) begin
                        sum_accumulator <= sum_with_input;
                        running_max <= max_with_input;
                        running_min <= min_with_input;

                        if (index == 6'd48) begin
                            sum1 <= sum_with_input;
                            max1 <= max_with_input;
                            min1 <= min_with_input;

                            if (ITERATIVE_DIVIDER != 0) begin
                                dividend_shift <= sum_with_input[37] ?
                                                  -sum_with_input :
                                                   sum_with_input;
                                divider_negative <= sum_with_input[37];
                                quotient_reg <= 32'd0;
                                remainder_reg <= 6'd0;
                                divide_count <= 6'd0;
                                state <= DIVIDE_MAP1;
                            end else begin
                                average1 <= sum_with_input / 49;
                                index <= 6'd0;
                                sum_accumulator <= 38'sd0;
                                state <= COLLECT_MAP2;
                            end
                        end else begin
                            index <= index + 1'b1;
                        end
                    end
                end

                DIVIDE_MAP1: begin
                    dividend_shift <= {dividend_shift[36:0], 1'b0};
                    quotient_reg <= quotient_next;
                    remainder_reg <= remainder_next;

                    if (divide_count == 6'd37) begin
                        average1 <= divider_negative ?
                                    -$signed(quotient_next) :
                                     $signed(quotient_next);
                        index <= 6'd0;
                        sum_accumulator <= 38'sd0;
                        state <= COLLECT_MAP2;
                    end else begin
                        divide_count <= divide_count + 1'b1;
                    end
                end

                COLLECT_MAP2: begin
                    if (data_valid) begin
                        sum_accumulator <= sum_with_input;
                        running_max <= max_with_input;
                        running_min <= min_with_input;

                        if (index == 6'd48) begin
                            sum2 <= sum_with_input;
                            max2 <= max_with_input;
                            min2 <= min_with_input;

                            if (ITERATIVE_DIVIDER != 0) begin
                                dividend_shift <= sum_with_input[37] ?
                                                  -sum_with_input :
                                                   sum_with_input;
                                divider_negative <= sum_with_input[37];
                                quotient_reg <= 32'd0;
                                remainder_reg <= 6'd0;
                                divide_count <= 6'd0;
                                state <= DIVIDE_MAP2;
                            end else begin
                                average2 <= sum_with_input / 49;
                                state <= FINISH;
                            end
                        end else begin
                            index <= index + 1'b1;
                        end
                    end
                end

                DIVIDE_MAP2: begin
                    dividend_shift <= {dividend_shift[36:0], 1'b0};
                    quotient_reg <= quotient_next;
                    remainder_reg <= remainder_next;

                    if (divide_count == 6'd37) begin
                        average2 <= divider_negative ?
                                    -$signed(quotient_next) :
                                     $signed(quotient_next);
                        state <= FINISH;
                    end else begin
                        divide_count <= divide_count + 1'b1;
                    end
                end

                // Hold done high until the next start pulse.
                FINISH: begin
                    if (start) begin
                        index <= 6'd0;
                        sum_accumulator <= 38'sd0;
                        state <= COLLECT_MAP1;
                    end
                end

                default: begin
                    state <= IDLE;
                    index <= 6'd0;
                end
            endcase
        end
    end

endmodule
