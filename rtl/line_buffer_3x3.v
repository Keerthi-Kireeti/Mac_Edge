module LINE_BUFFER_3X3 (
    input wire clk,
    input wire reset,
    input wire start,

    input wire signed [7:0] input_data,
    input wire input_valid,
    output wire input_ready,

    input wire window_ready,
    output reg window_valid,
    output reg [71:0] pixel_window,
    output reg [7:0] windows_processed,
    output wire done
);

    localparam IDLE = 2'd0;
    localparam RUNNING = 2'd1;
    localparam FINISH = 2'd2;

    reg [1:0] state;
    reg [4:0] row;
    reg [4:0] col;
    reg signed [7:0] row0 [0:15];
    reg signed [7:0] row1 [0:15];
    reg signed [7:0] row2 [0:15];
    integer k;

    reg window_pending;
    reg signed [7:0] payload [0:8];

    assign input_ready = (state == RUNNING) && !window_pending;
    assign done = (state == FINISH);

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            row <= 0;
            col <= 0;
            windows_processed <= 0;
            window_valid <= 0;
            window_pending <= 0;
            pixel_window <= 72'd0;
            for (k = 0; k < 16; k = k + 1) begin
                row0[k] <= 0;
                row1[k] <= 0;
                row2[k] <= 0;
            end
        end else begin
            if (window_pending) begin
                if (window_ready) begin
                    window_pending <= 0;
                    window_valid <= 0;
                    windows_processed <= windows_processed + 1'b1;

                    if (col == 15) begin
                        col <= 0;
                        if (row == 15) begin
                            state <= FINISH;
                        end else begin
                            row <= row + 1'b1;
                        end
                    end else begin
                        col <= col + 1'b1;
                    end

                    if (windows_processed == 8'd195)
                        state <= FINISH;
                end
            end else begin
                case (state)
                    IDLE: begin
                        if (start) begin
                            row <= 0;
                            col <= 0;
                            windows_processed <= 0;
                            state <= RUNNING;
                        end
                    end

                    RUNNING: begin
                        if (input_valid) begin
                            if (row == 0) begin
                                row0[col] <= input_data;
                            end else if (row == 1) begin
                                row1[col] <= input_data;
                            end else begin
                                if ((row >= 3) && (col == 0)) begin
                                    for (k = 0; k < 16; k = k + 1) begin
                                        row0[k] <= row1[k];
                                        row1[k] <= row2[k];
                                        row2[k] <= 0;
                                    end
                                end
                                row2[col] <= input_data;

                                if ((row >= 2) && (col >= 2)) begin
                                    payload[0] <= row0[col-2];
                                    payload[1] <= row0[col-1];
                                    payload[2] <= row0[col];
                                    payload[3] <= row1[col-2];
                                    payload[4] <= row1[col-1];
                                    payload[5] <= row1[col];
                                    payload[6] <= row2[col-2];
                                    payload[7] <= row2[col-1];
                                    payload[8] <= input_data;

                                    pixel_window <= {
                                        input_data,
                                        row2[col-1],
                                        row2[col-2],
                                        row1[col],
                                        row1[col-1],
                                        row1[col-2],
                                        row0[col],
                                        row0[col-1],
                                        row0[col-2]
                                    };
                                    window_valid <= 1'b1;
                                    window_pending <= 1'b1;
                                end
                            end

                            if (!((row >= 2) && (col >= 2))) begin
                                if (col == 15) begin
                                    col <= 0;
                                    if (row == 15)
                                        state <= FINISH;
                                    else
                                        row <= row + 1'b1;
                                end else begin
                                    col <= col + 1'b1;
                                end
                            end
                        end
                    end

                    FINISH: begin
                        if (start) begin
                            row <= 0;
                            col <= 0;
                            windows_processed <= 0;
                            state <= RUNNING;
                        end else begin
                            state <= FINISH;
                        end
                    end
                endcase
            end
        end
    end

endmodule
