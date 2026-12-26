// Unit test for truxton_reset: a 1-cycle DIP reset request and a
// Start Stage/Loop change each produce a long stretched reset
// (8192 cycles), Turbo/Rotate bits outside the watched field are
// not modelled here (the top only feeds status[18:14]), other
// games (stage_en=0) never trigger on the field, and a held req
// (ROM download) holds reset and stretches after release.
// Run: iverilog -o /tmp/tb_reset sim/tb_truxton_reset.v \
//        hdl/truxton_reset.v && vvp /tmp/tb_reset
`timescale 1ns/1ps
module tb_truxton_reset;
    reg clk = 0, req = 0, stage_en = 1;
    reg [5:0] stage_loop = 6'd0;
    wire reset;
    integer errors = 0;
    integer high_cycles;

    truxton_reset dut(.clk(clk), .req(req), .stage_loop(stage_loop),
                      .stage_en(stage_en), .reset(reset));

    always #5 clk = ~clk;

    task count_high;
        begin
            high_cycles = 0;
            while (reset) begin
                @(negedge clk);
                if (reset) high_cycles = high_cycles + 1;
            end
        end
    endtask

    task expect_long(input [255:0] what);
        begin
            if (high_cycles < 8000) begin
                errors = errors + 1;
                $display("FAIL %0s: reset high %0d cycles, expected >=8000",
                         what, high_cycles);
            end else begin
                $display("ok %0s: reset high %0d cycles", what, high_cycles);
            end
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        if (reset) begin
            errors = errors + 1;
            $display("FAIL idle: reset high at power-on default stage");
        end

        // 1-cycle DIP reset request (the Lives-change case).
        @(negedge clk) req = 1;
        @(negedge clk) req = 0;
        if (!reset) begin
            errors = errors + 1;
            $display("FAIL dip pulse: reset not asserted");
        end
        count_high;
        expect_long("dip pulse");

        // Start Stage 1 -> 2 alone (status bits 16:14 = 001).
        @(negedge clk) stage_loop = 6'b000001;
        @(negedge clk);
        if (!reset) begin
            errors = errors + 1;
            $display("FAIL stage change: reset not asserted");
        end
        count_high;
        expect_long("stage change");

        // Start Loop change also resets.
        @(negedge clk) stage_loop = 6'b001001;
        @(negedge clk);
        count_high;
        expect_long("loop change");

        // No change: stays low.
        repeat (10) @(negedge clk);
        if (reset) begin
            errors = errors + 1;
            $display("FAIL steady field: reset re-triggered");
        end

        // Other game: leaked ones in the field must not trigger.
        stage_en = 0;
        @(negedge clk) stage_loop = 6'b111111;
        repeat (10) @(negedge clk);
        if (reset) begin
            errors = errors + 1;
            $display("FAIL other game: field change triggered reset");
        end
        stage_en = 1;
        @(negedge clk) stage_loop = 6'd0;
        @(negedge clk);
        count_high;
        expect_long("back to stage 1 loop 1");

        // Fire Shark Stage 1 -> 9 changes only the stage bit 3
        // (field bit 5, status bit 24): it must still reset.
        @(negedge clk) stage_loop = 6'b100000;
        @(negedge clk);
        if (!reset) begin
            errors = errors + 1;
            $display("FAIL stage bit 3: reset not asserted");
        end
        count_high;
        expect_long("stage bit 3 change");
        @(negedge clk) stage_loop = 6'd0;
        @(negedge clk);
        count_high;
        expect_long("stage 9 back to stage 1");

        // Held req (download session) holds reset, then stretches.
        @(negedge clk) req = 1;
        repeat (100) @(negedge clk);
        if (!reset) begin
            errors = errors + 1;
            $display("FAIL held req: reset dropped");
        end
        @(negedge clk) req = 0;
        count_high;
        expect_long("held req release");

        if (errors == 0) $display("PASS tb_truxton_reset");
        else $display("FAIL tb_truxton_reset: %0d errors", errors);
        $finish;
    end
endmodule
