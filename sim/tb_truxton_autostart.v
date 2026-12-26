`default_nettype none
// Unit test for truxton_autostart: a Start Stage/Loop change
// waits for reset release AND Pocket menu close, then injects
// Down for 240 frames (the warning poll is ~185 frame periods
// after reset release on a warm reboot, not the bench's
// post-CRTC frame ~68; 120 released Down before the poll and
// the sequence sprayed coin/start through warning/title/demo
// to frame 960 -- Syl's untouched-20 s crash, 2026-12-25),
// Coin A at 246/426, Start 1P every 30 frames from 256 until
// a real game reports in_game (honoured from frame 200, past
// the RAM test) or the frame-600 give-up. A reset mid-sequence
// restarts it (PocketOS menu-exit reset); Service/DIP Display
// (en=0) cancels only once the menu closes with it still off;
// cold boot injects nothing.
// Run: iverilog -o /tmp/tb_auto sim/tb_truxton_autostart.v \
//        hdl/truxton_autostart.v && vvp /tmp/tb_auto
`timescale 1ns/1ps
module tb_truxton_autostart;
    reg        clk = 0;
    reg        rst = 0;
    reg        en = 1;
    reg [5:0]  stage_loop = 6'd0;
    reg        frame_tick = 0;
    reg        osd_shown = 0;
    reg        in_game = 0;
    wire [15:0] inject;
    integer    errors = 0;
    integer    i;

    localparam DOWN  = 16'h0004;
    localparam COIN  = 16'h0400;
    localparam START = 16'h0100;

    truxton_autostart dut(.clk(clk), .rst(rst), .pcb_en(1'b1),
                          .en(en),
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

        // Stage change inside the Pocket menu: reset releases
        // while the menu is open, sequence must wait for the
        // menu to close, then Down from frame 0.
        osd_shown = 1;
        change_stage(5'b00001);
        check(16'd0, "menu open, waiting");
        tick(200); check(16'd0, "menu open, still waiting");
        osd_shown = 0;
        repeat (2) @(negedge clk);
        check(DOWN, "down at menu close");
        tick(185); check(DOWN, "down held at warning poll 185");
        tick(54);  check(DOWN, "down frame 239");
        tick(1);   check(16'd0, "down released frame 240");
        tick(5);   check(16'd0, "idle frame 245");
        tick(1);   check(COIN, "coin frame 246");
        tick(4);   check(COIN, "coin frame 250");
        tick(1);   check(16'd0, "coin released frame 251");
        tick(4);   check(16'd0, "idle frame 255");
        tick(1);   check(START, "start frame 256");
        tick(4);   check(START, "start frame 260");
        tick(1);   check(16'd0, "start released frame 261");
        tick(24);  check(16'd0, "idle frame 285");
        tick(1);   check(START, "start repeat frame 286");

        // Game starts: injection stops at once, stays stopped.
        in_game = 1;
        repeat (2) @(negedge clk);
        check(16'd0, "in game stops injection");
        tick(50);  check(16'd0, "stays stopped in game");
        in_game = 0;
        tick(50);  check(16'd0, "no retrigger without change");

        // Reset mid-sequence (menu-exit reset) restarts it.
        change_stage(5'b00010);
        check(DOWN, "down again stage 3");
        tick(50);
        @(negedge clk); rst = 1;
        repeat (4) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);
        check(DOWN, "down restarted after reset");
        tick(239); check(DOWN, "down frame 239 after restart");
        tick(7);   check(COIN, "coin after restart");

        // Service DIP on in the same menu session: sequence
        // survives while the menu is open, cancels on close
        // with en still off; turning it back off before close
        // lets the sequence run.
        osd_shown = 1;
        change_stage(5'b00011);
        en = 0;
        tick(50);  check(16'd0, "service on, menu open");
        en = 1;
        osd_shown = 0;
        repeat (2) @(negedge clk);
        check(DOWN, "service back off, sequence runs");
        in_game = 1;
        repeat (2) @(negedge clk);
        in_game = 0;

        osd_shown = 1;
        change_stage(5'b00100);
        en = 0;
        osd_shown = 0;
        repeat (4) @(negedge clk);
        tick(200); check(16'd0, "service on at close, cancelled");
        en = 1;
        tick(200); check(16'd0, "no stale trigger after en returns");

        // No game ever starts: coin repeats once at 426,
        // Start keeps pulsing, give up after frame 600 --
        // bounded, so a missed warning leaves manual
        // coin/start instead of spraying the demo/game.
        change_stage(5'b00101);
        check(DOWN, "down loop change");
        tick(426); check(COIN, "coin repeat frame 426");
        tick(10);  check(START, "start frame 436");
        tick(165); check(16'd0, "gave up after 600");
        tick(400); check(16'd0, "stays given up, no late spray");

        // en low exactly at the change instant (menu-exit
        // interact rewrite transient): trigger must survive.
        osd_shown = 1; en = 0;
        change_stage(5'b00001);
        en = 1; osd_shown = 0;
        repeat (2) @(negedge clk);
        check(DOWN, "en glitch at change, sequence runs");
        tick(260); in_game = 1;
        repeat (2) @(negedge clk);
        check(16'd0, "en glitch case ends in game");
        in_game = 0;

        // en drop for 10 frames mid-RUN: injection gated off,
        // sequence not cancelled, Down resumes.
        change_stage(5'b00010);
        check(DOWN, "down before en drop");
        tick(10); en = 0;
        tick(10); check(16'd0, "injection gated while en low");
        en = 1;
        repeat (2) @(negedge clk);
        check(DOWN, "down resumes after en drop");
        tick(240); in_game = 1;
        repeat (2) @(negedge clk);
        in_game = 0;

        // Spurious in_game during the RAM test (its marching
        // patterns write the snooped state/flag words): no
        // cancel before frame 200; honoured from 200 on.
        change_stage(5'b00011);
        in_game = 1;
        tick(150); check(DOWN, "early in_game ignored");
        tick(50);
        repeat (2) @(negedge clk);
        check(16'd0, "in_game at 200 stops");
        in_game = 0;

        // Reset coincident with en drop: restart wins.
        change_stage(5'b00100);
        tick(10);
        @(negedge clk); rst = 1; en = 0;
        repeat (4) @(negedge clk);
        rst = 0; en = 1;
        repeat (2) @(negedge clk);
        check(DOWN, "reset restart beats en drop");
        tick(260); in_game = 1;
        repeat (2) @(negedge clk);
        in_game = 0;

        if( errors == 0 ) $display("PASS tb_truxton_autostart");
        else $display("FAIL tb_truxton_autostart: %0d errors", errors);
        $finish;
    end
endmodule
