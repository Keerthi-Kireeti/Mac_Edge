module SEQUENTIAL_TWO_FILTER_CONV (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] mode,
    input wire [71:0] filter1_kernel,
    input wire [71:0] filter2_kernel,

    input wire window_valid,
    input wire [71:0] pixel_window,
    output wire window_ready,

    input wire conv_ready,
    output reg conv_valid,
    output reg signed [31:0] conv1_data,
    output reg signed [31:0] conv2_data,

    output reg [7:0] windows_processed,
    output wire done
);

    localparam IDLE = 3'd0;
    localparam WAIT_WINDOW = 3'd1;
    localparam CLEAR1 = 3'd2;
    localparam RUN1 = 3'd3;
    localparam CLEAR2 = 3'd4;
    localparam RUN2 = 3'd5;
    localparam HOLD_OUTPUT = 3'd6;
    localparam FINISH = 3'd7;

    reg [2:0] state;
    reg [3:0] index;
    reg [71:0] active_window;
    reg [71:0] active_kernel;
    reg signed [31:0] accumulator1;
    reg signed [31:0] accumulator2;
    reg signed [31:0] filter1_accumulator;
    wire signed [7:0] selected_pixel;
    wire signed [7:0] selected_weight;
    wire [36:0] mac_input;
    wire [32:0] mac_output;

    assign window_ready = (state == WAIT_WINDOW);
    assign done = (state == FINISH);

    assign selected_pixel = active_window[index*8 +: 8];
    assign selected_weight = active_kernel[index*8 +: 8];

    assign mac_input = {
        selected_pixel,
        selected_weight,
        16'b0,
        mode,
        3'b000
    };

    INTEGRATED_APPROX_MAC mac_inst (
        .input_bus(mac_input),
        .output_bus(mac_output)
    );

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            index <= 0;
            active_window <= 0;
            active_kernel <= 0;
            accumulator1 <= 0;
            accumulator2 <= 0;
            filter1_accumulator <= 0;
            conv_valid <= 0;
            conv1_data <= 0;
            conv2_data <= 0;
            windows_processed <= 0;
        end else begin
            conv_valid <= 0;
            case (state)
                IDLE: begin
                    if (start)
                        state <= WAIT_WINDOW;
                end

                WAIT_WINDOW: begin
                    if (window_valid) begin
                        active_window <= pixel_window;
                        active_kernel <= filter1_kernel;
                        index <= 0;
                        state <= CLEAR1;
                    end
                end

                CLEAR1: begin
                    accumulator1 <= 0;
                    index <= 0;
                    state <= RUN1;
                end

                RUN1: begin
                    active_kernel <= filter1_kernel;
                    if (index == 4'd8) begin
                        filter1_accumulator <= accumulator1 + $signed(mac_output[31:0]);
                        active_kernel <= filter2_kernel;
                        index <= 0;
                        state <= CLEAR2;
                    end else begin
                        accumulator1 <= accumulator1 + $signed(mac_output[31:0]);
                        index <= index + 1'b1;
                    end
                end

                CLEAR2: begin
                    accumulator2 <= 0;
                    index <= 0;
                    state <= RUN2;
                end

                RUN2: begin
                    active_kernel <= filter2_kernel;
                    if (index == 4'd8) begin
                        conv1_data <= (filter1_accumulator < 0)
                                    ? 32'sd0
                                    : filter1_accumulator;

                        conv2_data <= ((accumulator2 +
                            $signed(mac_output[31:0])) < 0)
                                    ? 32'sd0
                                    : (accumulator2 +
                                       $signed(mac_output[31:0]));

                        state <= HOLD_OUTPUT;
                    end else begin
                        accumulator2 <= accumulator2 + $signed(mac_output[31:0]);
                        index <= index + 1'b1;
                    end
                end

                HOLD_OUTPUT: begin
                    if (conv_ready) begin
                        conv_valid <= 1'b1;
                        windows_processed <= windows_processed + 1'b1;
                        if (windows_processed == 8'd195)
                            state <= FINISH;
                        else
                            state <= WAIT_WINDOW;
                    end
                end

                FINISH: begin
                    if (start) begin
                        index <= 0;
                        accumulator1 <= 0;
                        accumulator2 <= 0;
                        filter1_accumulator <= 0;
                        windows_processed <= 0;
                        state <= WAIT_WINDOW;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
