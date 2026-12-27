`timescale 1ns/1ps

module tb_ai_inference_top;
    reg clk;
    reg reset;
    reg start;
    reg [1:0] precision_mode;
    reg [7:0] input_data;
    reg input_valid;
    wire input_ready;
    wire [3:0] predicted_class;
    wire done;

    reg [7:0] image_mem [0:783];
    reg [7:0] pooled_expected [0:1351];
    reg [7:0] fc_modes_expected [0:39];
    integer i;
    integer class_index;
    integer mode_index;
    integer expected_class;
    integer expected_logit;
    integer errors;
    time inference_start_time;

    always #5 clk = ~clk;

    MAC_EDGEAI_INFERENCE_TOP dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .precision_mode(precision_mode),
        .input_data(input_data),
        .input_valid(input_valid),
        .input_ready(input_ready),
        .predicted_class(predicted_class),
        .done(done)
    );

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        precision_mode = 2'b00;
        input_data = 0;
        input_valid = 0;
        errors = 0;
        inference_start_time = 0;

        $readmemh("model/quantized/golden0.mem", image_mem);
        $readmemh("model/quantized/golden0_pooled.mem", pooled_expected);
        $readmemh("model/quantized/golden0_fc_modes.mem", fc_modes_expected);

        for (mode_index = 0; mode_index < 4; mode_index = mode_index + 1) begin
            reset = 1;
            start = 0;
            input_valid = 0;
            precision_mode = mode_index[1:0];
            repeat (3) @(negedge clk);
            reset = 0;

            for (i = 0; i < 784; i = i + 1) begin
                while (!input_ready)
                    @(negedge clk);
                input_data = image_mem[i];
                input_valid = 1;
                @(negedge clk);
                input_valid = 0;
            end

            inference_start_time = $time;
            start = 1;
            @(negedge clk);
            start = 0;
            precision_mode = precision_mode ^ 2'b01;

            wait (done);
            @(negedge clk);

            $display("AI INFERENCE TOP mode=%0d predicted=%0d", mode_index,
                     predicted_class);
            if (mode_index == 0) begin
                $display("AI INFERENCE LATENCY ns=%0t cycles=%0d",
                         $time - inference_start_time,
                         ($time - inference_start_time) / 10);
                for (i = 0; i < 1352; i = i + 1)
                    if (dut.inference_inst.pooled_mem[i] !== pooled_expected[i]) begin
                        $display("POOL MISMATCH index=%0d rtl=%0d ref=%0d", i,
                                 dut.inference_inst.pooled_mem[i], pooled_expected[i]);
                        errors = errors + 1;
                    end
            end

            expected_class = 0;
            expected_logit = 0;
            for (class_index = 0; class_index < 10; class_index = class_index + 1) begin
                if (dut.inference_inst.fc_inst.class_logits[class_index] !==
                    {24'd0, fc_modes_expected[mode_index * 10 + class_index]}) begin
                    $display("FC MISMATCH mode=%0d class=%0d rtl=%0d ref=%0d",
                             mode_index, class_index,
                             dut.inference_inst.fc_inst.class_logits[class_index],
                             fc_modes_expected[mode_index * 10 + class_index]);
                    errors = errors + 1;
                end
                if (fc_modes_expected[mode_index * 10 + class_index] > expected_logit) begin
                    expected_logit = fc_modes_expected[mode_index * 10 + class_index];
                    expected_class = class_index;
                end
            end
            if (predicted_class !== expected_class[3:0]) begin
                $display("CLASS MISMATCH mode=%0d rtl=%0d ref=%0d",
                         mode_index, predicted_class, expected_class);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("AI INFERENCE TOP TEST PASSED: four precision modes match integer reference");
        else
            $display("AI INFERENCE TOP TEST FAILED: errors=%0d", errors);
        $finish;
    end

    initial begin
        #50000000;
        $display("TIMEOUT: AI inference top state=%0d y=%0d x=%0d count=%0d done=%b",
                 dut.inference_inst.state,
                 dut.inference_inst.pool_y,
                 dut.inference_inst.pool_x,
                 dut.inference_inst.image_count,
                 done);
        $display("CONV state=%0d channel=%0d term=%0d acc=%0d conv_done=%b conv_valid=%b",
                 dut.inference_inst.conv_inst.state,
                 dut.inference_inst.conv_inst.channel_index,
                 dut.inference_inst.conv_inst.term_index,
                 dut.inference_inst.conv_inst.accumulator,
                 dut.inference_inst.conv_done,
                 dut.inference_inst.conv_valid);
        $finish;
    end
endmodule
