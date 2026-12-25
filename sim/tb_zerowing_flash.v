// Unit test for zerowing_flash: the vblank routine copies the
// scroll shadows with long writes (layer 1 X then Y, shadow
// 0xf880 normal / 0x7f00 flipped), then on a kill writes the
// standalone flash value 0x8000 (0x0680 flipped) to layer 1 Y.
// With Disable Red Flash on, that standalone write is replaced
// by the remembered shadow; everything else passes through.
// Run: iverilog -o /tmp/tb_flash sim/tb_zerowing_flash.v \
//        hdl/zerowing_flash.v && vvp /tmp/tb_flash
`timescale 1ns/1ps
module tb_zerowing_flash;
    reg        clk = 0;
    reg        reset = 1;
    reg        wr_en = 0;
    reg        disable_flash = 0;
    reg  [3:0] pcb = 0;
    reg  [1:0] layer = 1;
    reg        is_y = 1;
    reg  [15:0] scroll_value = 0;
    wire [15:0] filtered;
    integer errors = 0;

    zerowing_flash dut(.clk(clk), .reset(reset), .wr_en(wr_en),
                       .disable_flash(disable_flash), .pcb(pcb),
                       .layer(layer), .is_y(is_y),
                       .scroll_value(scroll_value),
                       .filtered(filtered));

    always #5 clk = ~clk;

    // One scroll-block write: check the filtered value during
    // the write, then clock the strobe through.
    task write_check(input [1:0] lay, input y, input [15:0] val,
                     input [15:0] expected, input [255:0] what);
        begin
            @(negedge clk);
            layer = lay; is_y = y; scroll_value = val; wr_en = 1;
            #1;
            if( filtered !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: filtered=%h expected %h",
                         what, filtered, expected);
            end
            @(posedge clk);
            @(negedge clk);
            wr_en = 0;
        end
    endtask

    initial begin
        @(posedge clk); @(negedge clk); reset = 0;

        // No shadow latched yet: flash write passes through
        // even with the setting on.
        disable_flash = 1;
        write_check(1, 1, 16'h8000, 16'h8000, "no shadow yet");

        // Vblank shadow copy, normal orientation: layer 0..3
        // long writes; layer 1 Y shadow is 0xf880.
        write_check(0, 0, 16'h4180, 16'h4180, "L0 X");
        write_check(0, 1, 16'hf880, 16'hf880, "L0 Y");
        write_check(1, 0, 16'h1240, 16'h1240, "L1 X");
        write_check(1, 1, 16'hf880, 16'hf880, "L1 Y shadow");
        write_check(2, 0, 16'h4380, 16'h4380, "L2 X");
        write_check(2, 1, 16'hf880, 16'hf880, "L2 Y");
        write_check(3, 0, 16'he380, 16'he380, "L3 X");
        write_check(3, 1, 16'hf880, 16'hf880, "L3 Y");

        // Kill flash, setting on: replaced by the shadow.
        write_check(1, 1, 16'h8000, 16'hf880, "flash on");
        // Repeated strobe of the same flash write: still shadow.
        write_check(1, 1, 16'h8000, 16'hf880, "flash on again");

        // Setting off: original flash write untouched, and the
        // shadow keeps tracking for a later toggle.
        disable_flash = 0;
        write_check(1, 1, 16'h8000, 16'h8000, "flash off");
        write_check(1, 0, 16'h1200, 16'h1200, "L1 X off");
        write_check(1, 1, 16'hf880, 16'hf880, "L1 Y shadow off");
        disable_flash = 1;
        write_check(1, 1, 16'h8000, 16'hf880, "flash toggled on");

        // Flip-screen orientation: shadow 0x7f00, flash 0x0680.
        write_check(1, 0, 16'he8c0, 16'he8c0, "flip L1 X");
        write_check(1, 1, 16'h7f00, 16'h7f00, "flip L1 Y shadow");
        write_check(2, 0, 16'h1300, 16'h1300, "flip L2 X");
        write_check(2, 1, 16'h7f00, 16'h7f00, "flip L2 Y");
        write_check(1, 1, 16'h0680, 16'h7f00, "flip flash on");
        disable_flash = 0;
        write_check(1, 1, 16'h0680, 16'h0680, "flip flash off");
        disable_flash = 1;

        // A shadow copy that legitimately equals a flash
        // constant passes through and becomes the new shadow.
        write_check(1, 0, 16'h1240, 16'h1240, "L1 X const");
        write_check(1, 1, 16'h8000, 16'h8000, "shadow = 8000");
        write_check(1, 1, 16'h8000, 16'h8000, "flash = shadow");

        // Other layers / X / games are never substituted.
        write_check(1, 0, 16'h1240, 16'h1240, "L1 X again");
        write_check(1, 1, 16'hf880, 16'hf880, "L1 Y shadow again");
        write_check(0, 1, 16'h8000, 16'h8000, "L0 Y flash val");
        write_check(2, 1, 16'h8000, 16'h8000, "L2 Y flash val");
        write_check(3, 1, 16'h0680, 16'h0680, "L3 Y flash val");
        write_check(1, 0, 16'h8000, 16'h8000, "L1 X flash val");
        pcb = 2;
        write_check(1, 1, 16'h8000, 16'h8000, "Out Zone flash val");
        pcb = 4;
        write_check(1, 1, 16'h8000, 16'h8000, "Truxton flash val");
        pcb = 0;

        // Non-flash standalone Y writes pass through.
        write_check(1, 1, 16'h1234, 16'h1234, "standalone other");

        if( errors == 0 ) $display("PASS tb_zerowing_flash");
        else $display("FAIL tb_zerowing_flash: %0d errors", errors);
        $finish;
    end
endmodule
