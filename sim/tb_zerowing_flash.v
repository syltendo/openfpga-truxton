// Unit test for zerowing_flash: with the setting on, Zero Wing
// layer 1 Y-scroll writes lose bit 15 (the +0x8000 red kill
// flash); everything else passes through unchanged.
// Run: iverilog -o /tmp/tb_flash sim/tb_zerowing_flash.v \
//        hdl/zerowing_flash.v && vvp /tmp/tb_flash
`timescale 1ns/1ps
module tb_zerowing_flash;
    reg        disable_flash = 0;
    reg  [3:0] pcb = 0;
    reg  [1:0] layer = 1;
    reg        is_y = 1;
    reg  [15:0] scroll_value = 0;
    wire [15:0] filtered;
    integer errors = 0;
    integer v;

    zerowing_flash dut(.disable_flash(disable_flash), .pcb(pcb),
                       .layer(layer), .is_y(is_y),
                       .scroll_value(scroll_value),
                       .filtered(filtered));

    task check(input [15:0] expected, input [255:0] what);
        begin
            #1;
            if( filtered !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: filtered=%h expected %h",
                         what, filtered, expected);
            end
        end
    endtask

    initial begin
        // Setting off (default): original flash write untouched.
        disable_flash = 0; pcb = 0; layer = 1; is_y = 1;
        scroll_value = 16'h8000; check(16'h8000, "off flash");
        scroll_value = 16'h86a5; check(16'h86a5, "off flash+base");
        scroll_value = 16'h06a5; check(16'h06a5, "off normal");

        // Setting on: flash write lands as the un-flashed value.
        disable_flash = 1;
        scroll_value = 16'h8000; check(16'h0000, "on flash");
        scroll_value = 16'h86a5; check(16'h06a5, "on flash+base");
        scroll_value = 16'hffff; check(16'h7fff, "on all bits");
        // Normal scroll writes (alternate path adds 0x0680) and
        // every value below 0x8000 pass through bit-exact.
        scroll_value = 16'h0680; check(16'h0680, "on normal step");
        scroll_value = 16'h7fff; check(16'h7fff, "on max normal");
        for( v = 0; v < 65536; v = v + 257 ) begin
            scroll_value = v[15:0];
            check({1'b0, v[14:0]}, "on sweep");
        end

        // Only layer 1 Y on Zero Wing is filtered.
        scroll_value = 16'h8000;
        layer = 0; check(16'h8000, "layer 0 Y");
        layer = 2; check(16'h8000, "layer 2 Y");
        layer = 3; check(16'h8000, "layer 3 Y");
        layer = 1; is_y = 0; check(16'h8000, "layer 1 X");
        is_y = 1;
        pcb = 2; check(16'h8000, "Out Zone layer 1 Y");
        pcb = 3; check(16'h8000, "Hellfire layer 1 Y");
        pcb = 4; check(16'h8000, "Truxton layer 1 Y");
        pcb = 5; check(16'h8000, "Fire Shark layer 1 Y");
        pcb = 0; check(16'h0000, "Zero Wing again");

        if( errors == 0 ) $display("PASS tb_zerowing_flash");
        else $display("FAIL tb_zerowing_flash: %0d errors", errors);
        $finish;
    end
endmodule
