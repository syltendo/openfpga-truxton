// Regression test for truxton_turbo_gate (Syl, 2026-12-25):
// Turbo Shot pulses joystick bit 4 (Shot) only. Bit 5 (Bomb,
// Shot Direction in Hellfire, Shield in Zero Wing), directions,
// Coin and Start must pass through bit-identical, for both
// players, whether Turbo Shot is on or off.
// Run: iverilog -o /tmp/tb_gate sim/tb_turbo_gate.v \
//        hdl/truxton_turbo.v && vvp /tmp/tb_gate
`timescale 1ns/1ps
module tb_turbo_gate;
    reg clk = 0, rst = 1, frame_tick = 0, osd = 0;
    reg en_a = 0, en_b = 0;
    reg [15:0] joy0 = 0, joy1 = 0;
    wire [15:0] out0, out1;
    integer errors = 0;
    integer i;
    integer shot_high, shot_low;

    truxton_turbo_gate u_a(.clk(clk), .rst(rst),
        .frame_tick(frame_tick), .en(en_a), .osd_shown(osd),
        .joy_in(joy0), .joy_out(out0));
    truxton_turbo_gate u_b(.clk(clk), .rst(rst),
        .frame_tick(frame_tick), .en(en_b), .osd_shown(osd),
        .joy_in(joy1), .joy_out(out1));

    always #5 clk = ~clk;

    task tick;
        begin
            @(negedge clk) frame_tick = 1;
            @(negedge clk) frame_tick = 0;
        end
    endtask

    // Every bit except Shot (bit 4) must be identical in/out.
    task check_untouched(input [255:0] what);
        begin
            if( {out0[15:5], out0[3:0]} !== {joy0[15:5], joy0[3:0]} ||
                {out1[15:5], out1[3:0]} !== {joy1[15:5], joy1[3:0]} ) begin
                errors = errors + 1;
                $display("FAIL %0s: non-Shot bits changed: joy0=%h out0=%h joy1=%h out1=%h",
                         what, joy0, out0, joy1, out1);
            end
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;

        // Turbo off: full passthrough, both buttons held.
        joy0 = 16'b0000_1100_0011_0101; // coin/start, Bomb+Shot, dirs
        joy1 = 16'b0000_0000_0011_1010;
        tick; check_untouched("turbo off");
        if( out0 !== joy0 || out1 !== joy1 ) begin
            errors = errors + 1;
            $display("FAIL turbo off passthrough");
        end

        // Turbo on, both buttons held: Shot pulses, Bomb steady.
        en_a = 1; en_b = 1;
        shot_high = 0; shot_low = 0;
        for( i = 0; i < 20; i = i + 1 ) begin
            tick; check_untouched("both held");
            if( out0[5] !== 1'b1 || out1[5] !== 1'b1 ) begin
                errors = errors + 1;
                $display("FAIL second button pulsed at tick %0d", i);
            end
            if( out0[4] ) shot_high = shot_high + 1;
            else          shot_low  = shot_low + 1;
        end
        if( shot_high == 0 || shot_low == 0 ) begin
            errors = errors + 1;
            $display("FAIL Shot not pulsing: high=%0d low=%0d",
                     shot_high, shot_low);
        end

        // Turbo on, second button only: output identical to input
        // at every tick (Bomb/Direction/Shield never pulsed).
        joy0 = 16'b0000_1100_0010_0101;
        joy1 = 16'b0000_0000_0010_1010;
        for( i = 0; i < 20; i = i + 1 ) begin
            tick; check_untouched("second only");
            if( out0 !== joy0 || out1 !== joy1 ) begin
                errors = errors + 1;
                $display("FAIL second-button-only changed at tick %0d: out0=%h out1=%h",
                         i, out0, out1);
            end
        end

        // Turbo on, Shot only: pulses, nothing else appears.
        joy0 = 16'b0000_0000_0001_0000;
        joy1 = 16'b0000_0000_0001_0000;
        shot_high = 0; shot_low = 0;
        for( i = 0; i < 20; i = i + 1 ) begin
            tick; check_untouched("shot only");
            if( out0[4] ) shot_high = shot_high + 1;
            else          shot_low  = shot_low + 1;
        end
        if( shot_high == 0 || shot_low == 0 ) begin
            errors = errors + 1;
            $display("FAIL Shot-only not pulsing: high=%0d low=%0d",
                     shot_high, shot_low);
        end

        // Smart suspension (en low, Fire Shark red weapon):
        // Shot passes through held steady.
        en_a = 0;
        joy0 = 16'b0000_0000_0011_0000;
        for( i = 0; i < 10; i = i + 1 ) begin
            tick; check_untouched("smart suspended");
            if( out0 !== joy0 ) begin
                errors = errors + 1;
                $display("FAIL smart suspension not steady at tick %0d", i);
            end
        end

        if( errors == 0 ) $display("PASS tb_turbo_gate");
        else              $display("FAIL tb_turbo_gate: %0d errors", errors);
        $finish;
    end
endmodule
