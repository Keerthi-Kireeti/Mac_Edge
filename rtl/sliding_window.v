
module SLIDING_WINDOW (
    input wire clk,
    input wire reset,
    input wire start,
    input wire window_ready,

    output wire [71:0] pixel_window,

    output reg [3:0] window_x,
    output reg [3:0] window_y,

    output reg window_valid,
    output reg done
);

    // Calculate starting addresses for each image row.
    wire [7:0] row0_base = {window_y, 4'b0000};
    wire [7:0] row1_base = row0_base + 8'd16;
    wire [7:0] row2_base = row0_base + 8'd32;

    wire [7:0] col_base = {4'b0000, window_x};

    // Nine pixel addresses.
    wire [7:0] addr0 = row0_base + col_base;
    wire [7:0] addr1 = addr0 + 8'd1;
    wire [7:0] addr2 = addr0 + 8'd2;

    wire [7:0] addr3 = row1_base + col_base;
    wire [7:0] addr4 = addr3 + 8'd1;
    wire [7:0] addr5 = addr3 + 8'd2;

    wire [7:0] addr6 = row2_base + col_base;
    wire [7:0] addr7 = addr6 + 8'd1;
    wire [7:0] addr8 = addr6 + 8'd2;

    // Pixel outputs from image memory.
    wire [7:0] p0, p1, p2;
    wire [7:0] p3, p4, p5;
    wire [7:0] p6, p7, p8;

    IMAGE_MEMORY memory_inst (
        .address0(addr0),
        .address1(addr1),
        .address2(addr2),

        .address3(addr3),
        .address4(addr4),
        .address5(addr5),

        .address6(addr6),
        .address7(addr7),
        .address8(addr8),

        .pixel0(p0),
        .pixel1(p1),
        .pixel2(p2),

        .pixel3(p3),
        .pixel4(p4),
        .pixel5(p5),

        .pixel6(p6),
        .pixel7(p7),
        .pixel8(p8)
    );

    // Packed window:
    // [7:0]   = top-left
    // [15:8]  = top-middle
    // [23:16] = top-right
    // [31:24] = middle-left
    // [39:32] = center
    // [47:40] = middle-right
    // [55:48] = bottom-left
    // [63:56] = bottom-middle
    // [71:64] = bottom-right

    assign pixel_window = {
        p8, p7, p6,
        p5, p4, p3,
        p2, p1, p0
    };

    // Window controller.
    always @(posedge clk) begin

        if (reset) begin
            window_x <= 0;
            window_y <= 0;
            window_valid <= 0;
            done <= 0;
        end

        else begin

            done <= 0;

            if (!window_valid) begin

                if (start) begin
                    window_x <= 0;
                    window_y <= 0;
                    window_valid <= 1;
                end

            end

            else if (window_ready) begin

                if (window_x == 13) begin

                    window_x <= 0;

                    if (window_y == 13) begin
                        window_valid <= 0;
                        done <= 1;
                    end

                    else begin
                        window_y <= window_y + 1'b1;
                    end

                end

                else begin
                    window_x <= window_x + 1'b1;
                end

            end

        end
    end

endmodule
