`default_nettype none
// Unit test for truxton_autostart: a Start Stage/Loop change
// injects Down (warning skip), then Coin A, then repeated
// Start 1P pulses until a real game reports in_game; menu
// open freezes the sequence; Service/DIP Display (en=0), a
// DIP reset mid-sequence, and no game after one retry all
// stop injection; cold boot injects nothing.
// Run: iverilog -o /tmp/tb_auto sim/tb_truxton_autostart.v \
//        hdl/truxton_autostart.v && vvp /tmp/tb_auto
`timescale 1ns/1ps
module tb_truxton_autostart;
    reg        clk = 0;
    reg        rst = 0;
    reg        en = 1;
    reg [4:0]  stage_loop = 5'd0;
    reg        frame_tick = 0;
    reg        osd_shown = 0;
    reg        in_game = 0;
    wire [15:0] inject;
    integer    errors = 0;
    integer    i;

    localparam DOWN  = 16'h0004;
    localparam COIN  = 16'h0400;
    localparam START = 16'h0100;

    truxton_autostart dut(.clk(clk), .rst(rst), .en(en),
                          .stage_loop(stage_loop),
                          .frame_tick(frame_tick),
                          .osd_shown(osd_shown),
                          .in_game(in_game), .inject(inject));

    always #5 clk = ~clk;

    task check(input [15:0] expected, input [511:0] what);
        begin
            #1;
            if( inject !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: inject=%04x expected %04x",
                         what, inject, expected);
            end
        end
    endtask

    task tick(input integer n);
        begin
            for( i = 0; i < n; i = i + 1 ) begin
                @(negedge clk); frame_tick = 1;
                @(negedge clk); frame_tick = 0;
            end
        end
    endtask

    // Stage change + stretched reset, as the top level does it.
    task change_stage(input [4:0] v);
        begin
            @(negedge clk); stage_loop = v; rst = 1;
            repeat (4) @(negedge clk);
            rst = 0;
            repeat (2) @(negedge clk);
        end
    endtask

    initial begin
        // Cold boot: no injection, however long we wait.
        tick(100); check(16'd0, "cold boot idle");

        // Stage 1 -> 2: Down held from reset release.
        change_stage(5'b00001);
        check(DOWN, "down at reset release");
        tick(71);  check(DOWN, "down frame 71");
        tick(1);   check(16'd0, "down released frame 72");
        tick(5);   check(16'd0, "idle frame 77");
        tick(1);   check(COIN, "coin frame 78");
        tick(4);   check(COIN, "coin frame 82");
        tick(1);   check(16'd0, "coin released frame 83");
        tick(4);   check(16'd0, "idle frame 87");
        tick(1);   check(START, "start frame 88");
        tick(4);   check(START, "start frame 92");
        tick(1);   check(16'd0, "start released frame 93");
        tick(24);  check(16'd0, "idle frame 117");
        tick(1);   check(START, "start repeat frame 118");

        // Game starts: injection stops at once, stays stopped.
        in_game = 1;
        repeat (2) @(negedge clk);
        check(16'd0, "in game stops injection");
        tick(50);  check(16'd0, "stays stopped in game");
        in_game = 0;
        tick(50);  check(16'd0, "no retrigger without change");

        // Menu open freezes the counter and the injection.
        change_stage(5'b00010);
        check(DOWN, "down again stage 3");
        tick(10);
        osd_shown = 1;
        repeat (2) @(negedge clk);
        check(16'd0, "menu open, no injection");
        tick(100);
        osd_shown = 0;
        repeat (2) @(negedge clk);
        check(DOWN, "counter froze during menu");
        tick(62);  check(16'd0, "down ends after menu freeze");

        // DIP reset mid-sequence cancels.
        tick(6);   check(COIN, "coin before DIP reset");
        @(negedge clk); rst = 1;
        repeat (4) @(negedge clk);
        rst = 0;
        tick(100); check(16'd0, "DIP reset cancelled sequence");

        // Service/DIP Display (en=0): change does nothing.
        en = 0;
        change_stage(5'b00011);
        tick(100); check(16'd0, "service DIP, no injection");
        en = 1;
        tick(100); check(16'd0, "no stale trigger after en returns");

        // No game ever starts: one coin/start retry, then give up.
        change_stage(5'b00100);
        check(DOWN, "down stage 5");
        tick(72);  check(16'd0, "down done");
        tick(6);   check(COIN, "coin first attempt");
        tick(132); check(16'd0, "idle frame 210");
        tick(1);   check(16'd0, "retry count 72");
        tick(6);   check(COIN, "coin retry frame 78");
        tick(10);  check(START, "start retry frame 88");
        tick(122); check(16'd0, "idle retry frame 210");
        tick(1);   check(16'd0, "gave up");
        tick(200); check(16'd0, "stays given up");

        if( errors == 0 ) $display("PASS tb_truxton_autostart");
        else $display("FAIL tb_truxton_autostart: %0d errors", errors);
        $finish;
    end
endmodule
