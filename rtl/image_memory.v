
module IMAGE_MEMORY (
    input wire [7:0] address0,
    input wire [7:0] address1,
    input wire [7:0] address2,
    input wire [7:0] address3,
    input wire [7:0] address4,
    input wire [7:0] address5,
    input wire [7:0] address6,
    input wire [7:0] address7,
    input wire [7:0] address8,

    output wire [7:0] pixel0,
    output wire [7:0] pixel1,
    output wire [7:0] pixel2,
    output wire [7:0] pixel3,
    output wire [7:0] pixel4,
    output wire [7:0] pixel5,
    output wire [7:0] pixel6,
    output wire [7:0] pixel7,
    output wire [7:0] pixel8
);

    reg signed [7:0] image_mem [0:255];

    integer i;

    // Generate a test image with pixel values
    // represented in centered signed INT8 format.
    initial begin
        for (i = 0; i < 256; i = i + 1)
            image_mem[i] = i - 128;
    end

    assign pixel0 = image_mem[address0];
    assign pixel1 = image_mem[address1];
    assign pixel2 = image_mem[address2];

    assign pixel3 = image_mem[address3];
    assign pixel4 = image_mem[address4];
    assign pixel5 = image_mem[address5];

    assign pixel6 = image_mem[address6];
    assign pixel7 = image_mem[address7];
    assign pixel8 = image_mem[address8];

endmodule
