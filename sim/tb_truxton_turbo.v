// Unit test for truxton_turbo: one frame in five, first tick of a
// press active, release stops immediately, re-press restarts.
// Run: iverilog -o /tmp/tb_turbo sim/tb_truxton_turbo.v \
//        hdl/truxton_turbo.v && vvp /tmp/tb_turbo
`timescale 1ns/1ps
module tb_truxton_turbo;
    reg clk = 0, rst = 1, frame_tick = 0, held = 0;
    wire active;
    integer errors = 0;
    integer tick_count;
    integer active_ticks;

    truxton_turbo dut(.clk(clk), .rst(rst), .frame_tick(frame_tick),
                      .held(held), .active(active));

    always #5 clk = ~clk;

    task tick;
        begin
            @(negedge clk) frame_tick = 1;
            @(negedge clk) frame_tick = 0;
        end
    endtask

    task expect_active(input exp, input [255:0] what);
        begin
            if( active !== exp ) begin
                errors = errors + 1;
                $display("FAIL %0s: active=%b expected %b", what, active, exp);
            end
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;

        // Idle: never active.
        tick; expect_active(0, "idle tick");

        // Press mid-frame: output waits for the first frame tick,
        // then is active for that whole frame.
        held = 1;
        repeat (3) @(negedge clk);
        expect_active(0, "press before first tick");
        tick; expect_active(1, "first tick of press");
        // One frame in five: next four ticks quiet, fifth active.
        tick; expect_active(0, "tick 2");
        tick; expect_active(0, "tick 3");
        tick; expect_active(0, "tick 4");
        tick; expect_active(0, "tick 5");
        tick; expect_active(1, "tick 6 (1 in 5)");
        tick; expect_active(0, "tick 7");

        // Long hold: exactly 4 active ticks out of the next 20.
        active_ticks = 0;
        for( tick_count = 0; tick_count < 20; tick_count = tick_count + 1 ) begin
            tick;
            if( active ) active_ticks = active_ticks + 1;
        end
        if( active_ticks != 4 ) begin
            errors = errors + 1;
            $display("FAIL long hold: %0d active ticks in 20, expected 4",
                     active_ticks);
        end

        // Release stops immediately, even mid-pulse-frame.
        // Advance to an active tick first.
        tick;
        while( !active ) tick;
        held = 0;
        @(negedge clk);
        expect_active(0, "release mid-pulse");
        tick; expect_active(0, "tick after release");

        // Re-press restarts on its first tick.
        held = 1;
        tick; expect_active(1, "re-press first tick");
        tick; expect_active(0, "re-press tick 2");

        // Reset clears.
        rst = 1;
        @(negedge clk);
        expect_active(0, "reset");
        rst = 0; held = 0;

        if( errors == 0 ) $display("PASS tb_truxton_turbo");
        else              $display("FAIL tb_truxton_turbo: %0d errors", errors);
        $finish;
    end
endmodule
