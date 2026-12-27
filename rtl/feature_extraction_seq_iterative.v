// Sequential feature extraction with a shared iterative divider by 49.
// The module interface is unchanged from the original FEATURE_EXTRACTION_SEQ.
// Division is exact signed integer division (truncation toward zero).
module FEATURE_EXTRACTION_SEQ (
    input wire clk,
    input wire reset,
    input wire start,

    input wire [1567:0] pooled_map1_flat,
    input wire [1567:0] pooled_map2_flat,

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

    localparam IDLE         = 3'd0;
    localparam PROCESS_MAP1 = 3'd1;
    localparam DIVIDE_MAP1  = 3'd2;
    localparam LOAD_MAP2    = 3'd3;
    localparam PROCESS_MAP2 = 3'd4;
    localparam DIVIDE_MAP2  = 3'd5;
    localparam FINISH       = 3'd6;

    reg [2:0] state;
    reg [5:0] index;

    // Shared accumulation and extrema datapath.
    reg signed [37:0] sum_accumulator;
    reg signed [31:0] running_max;
    reg signed [31:0] running_min;

    wire signed [31:0] current_value;
    assign current_value =
        (state == PROCESS_MAP2)
        ? $signed(pooled_map2_flat[index*32 +: 32])
        : $signed(pooled_map1_flat[index*32 +: 32]);

    wire signed [37:0] extended_value;
    assign extended_value = {{6{current_value[31]}}, current_value};

    wire signed [37:0] next_sum;
    wire signed [31:0] next_max;
    wire signed [31:0] next_min;

    assign next_sum = sum_accumulator + extended_value;
    assign next_max = (current_value > running_max) ? current_value : running_max;
    assign next_min = (current_value < running_min) ? current_value : running_min;

    // Shared 38-step restoring divider.
    // The magnitude is divided by 49; sign is applied to the quotient at the end.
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
        quotient_bit ? remainder_subtracted[5:0] : shifted_remainder[5:0];
    assign quotient_next = {quotient_reg[30:0], quotient_bit};

    assign done = (state == FINISH);

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            index <= 0;

            sum_accumulator <= 0;
            running_max <= 0;
            running_min <= 0;

            sum1 <= 0;
            sum2 <= 0;
            max1 <= 0;
            max2 <= 0;
            min1 <= 0;
            min2 <= 0;
            average1 <= 0;
            average2 <= 0;

            dividend_shift <= 0;
            quotient_reg <= 0;
            remainder_reg <= 0;
            divide_count <= 0;
            divider_negative <= 0;
        end else begin
            case (state)
                IDLE: begin
                    if (start) begin
                        index <= 0;
                        sum_accumulator <= 0;
                        running_max <= $signed(pooled_map1_flat[31:0]);
                        running_min <= $signed(pooled_map1_flat[31:0]);
                        state <= PROCESS_MAP1;
                    end
                end

                PROCESS_MAP1: begin
                    sum_accumulator <= next_sum;
                    running_max <= next_max;
                    running_min <= next_min;

                    if (index == 6'd48) begin
                        sum1 <= next_sum;
                        max1 <= next_max;
                        min1 <= next_min;

                        // Load absolute value of the completed signed sum.
                        dividend_shift <= next_sum[37] ? -next_sum : next_sum;
                        divider_negative <= next_sum[37];
                        quotient_reg <= 0;
                        remainder_reg <= 0;
                        divide_count <= 0;
                        state <= DIVIDE_MAP1;
                    end else begin
                        index <= index + 1'b1;
                    end
                end

                DIVIDE_MAP1: begin
                    dividend_shift <= {dividend_shift[36:0], 1'b0};
                    quotient_reg <= quotient_next;
                    remainder_reg <= remainder_next;

                    if (divide_count == 6'd37) begin
                        average1 <= divider_negative
                                  ? -$signed(quotient_next)
                                  :  $signed(quotient_next);
                        state <= LOAD_MAP2;
                    end else begin
                        divide_count <= divide_count + 1'b1;
                    end
                end

                LOAD_MAP2: begin
                    index <= 0;
                    sum_accumulator <= 0;
                    running_max <= $signed(pooled_map2_flat[31:0]);
                    running_min <= $signed(pooled_map2_flat[31:0]);
                    state <= PROCESS_MAP2;
                end

                PROCESS_MAP2: begin
                    sum_accumulator <= next_sum;
                    running_max <= next_max;
                    running_min <= next_min;

                    if (index == 6'd48) begin
                        sum2 <= next_sum;
                        max2 <= next_max;
                        min2 <= next_min;

                        dividend_shift <= next_sum[37] ? -next_sum : next_sum;
                        divider_negative <= next_sum[37];
                        quotient_reg <= 0;
                        remainder_reg <= 0;
                        divide_count <= 0;
                        state <= DIVIDE_MAP2;
                    end else begin
                        index <= index + 1'b1;
                    end
                end

                DIVIDE_MAP2: begin
                    dividend_shift <= {dividend_shift[36:0], 1'b0};
                    quotient_reg <= quotient_next;
                    remainder_reg <= remainder_next;

                    if (divide_count == 6'd37) begin
                        average2 <= divider_negative
                                  ? -$signed(quotient_next)
                                  :  $signed(quotient_next);
                        state <= FINISH;
                    end else begin
                        divide_count <= divide_count + 1'b1;
                    end
                end

                FINISH: begin
                    if (!start)
                        state <= IDLE;
                end

                default: begin
                    state <= IDLE;
                    index <= 0;
                end
            endcase
        end
    end

endmodule
