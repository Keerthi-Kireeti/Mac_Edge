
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

    // FSM states
    localparam IDLE         = 3'd0;
    localparam PROCESS_MAP1 = 3'd1;
    localparam LOAD_MAP2    = 3'd2;
    localparam PROCESS_MAP2 = 3'd3;
    localparam FINISH       = 3'd4;

    reg [2:0] state;

    // Position within the 7x7 feature map
    reg [5:0] index;

    // Shared arithmetic registers
    reg signed [37:0] sum_accumulator;

    reg signed [31:0] running_max;
    reg signed [31:0] running_min;

    // Selected input value
    wire signed [31:0] current_value;

    assign current_value =
        (state == PROCESS_MAP2)
        ? $signed(pooled_map2_flat[index*32 +: 32])
        : $signed(pooled_map1_flat[index*32 +: 32]);

    // Sign extension for 38-bit accumulation
    wire signed [37:0] extended_value;

    assign extended_value =
        {{6{current_value[31]}}, current_value};

    // Shared next-value calculations
    wire signed [37:0] next_sum;

    wire signed [31:0] next_max;
    wire signed [31:0] next_min;

    assign next_sum = sum_accumulator + extended_value;

    assign next_max =
        (current_value > running_max)
        ? current_value : running_max;

    assign next_min =
        (current_value < running_min)
        ? current_value : running_min;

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

        end

        else begin

            case (state)

                IDLE: begin

                    if (start) begin

                        index <= 0;

                        sum_accumulator <= 0;

                        running_max <=
                            $signed(pooled_map1_flat[31:0]);

                        running_min <=
                            $signed(pooled_map1_flat[31:0]);

                        state <= PROCESS_MAP1;

                    end

                end

                PROCESS_MAP1: begin

                    // Process one Filter 1 value per cycle
                    sum_accumulator <= next_sum;

                    running_max <= next_max;
                    running_min <= next_min;

                    if (index == 48) begin

                        sum1 <= next_sum;
                        max1 <= next_max;
                        min1 <= next_min;

                        average1 <= next_sum / 49;

                        state <= LOAD_MAP2;

                    end

                    else begin

                        index <= index + 1'b1;

                    end

                end

                LOAD_MAP2: begin

                    // Reinitialize shared datapath
                    // for Filter 2

                    index <= 0;

                    sum_accumulator <= 0;

                    running_max <=
                        $signed(pooled_map2_flat[31:0]);

                    running_min <=
                        $signed(pooled_map2_flat[31:0]);

                    state <= PROCESS_MAP2;

                end

                PROCESS_MAP2: begin

                    // Process one Filter 2 value per cycle
                    sum_accumulator <= next_sum;

                    running_max <= next_max;
                    running_min <= next_min;

                    if (index == 48) begin

                        sum2 <= next_sum;
                        max2 <= next_max;
                        min2 <= next_min;

                        average2 <= next_sum / 49;

                        state <= FINISH;

                    end

                    else begin

                        index <= index + 1'b1;

                    end

                end

                FINISH: begin

                    // Wait until start is released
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
