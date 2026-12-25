// Unit test for fireshark_red + smart Turbo Shot gating
// (Syl, 2026-12-25): the red flamethrower suspends the turbo
// pulse train per player, blue/green keep it, outputs latch at
// vblank so the player-struct swap cannot exchange owners, and
// the Same! Same! Same! 1P set watches its shifted struct.
// Run: iverilog -o /tmp/tb_red sim/tb_fireshark_red.v \
//        hdl/truxton_turbo.v && vvp /tmp/tb_red
`timescale 1ns/1ps
module tb_fireshark_red;
    reg clk = 0, rst = 1, en = 1, fs_1p = 0;
    reg cpu_cen = 0, ram_wr = 0, vbl = 0;
    reg [23:1] cpu_a = 0;
    reg [7:0] cpu_dout = 0;
    wire red_p1, red_p2;
    integer errors = 0;

    fireshark_red dut(.clk(clk), .rst(rst), .en(en), .fs_1p(fs_1p),
                      .cpu_cen(cpu_cen), .ram_wr(ram_wr),
                      .cpu_a(cpu_a), .cpu_dout(cpu_dout), .vbl(vbl),
                      .red_p1(red_p1), .red_p2(red_p2));

    // Smart gating as wired in truxton_top.v.
    reg turbo_en = 1, shot = 0, frame_tick = 0;
    wire turbo_active;
    truxton_turbo u_turbo(.clk(clk), .rst(rst),
                          .frame_tick(frame_tick),
                          .held(turbo_en & ~red_p1 & shot),
                          .active(turbo_active));
    wire shot_core = (turbo_en & ~red_p1) ?
                     (shot & turbo_active) : shot;

    always #5 clk = ~clk;

    // One CPU write sample, clk_10M convention of toaplan_v1.
    task cpu_write(input [23:0] byte_addr, input [7:0] data);
        begin
            @(negedge clk);
            cpu_a = byte_addr[23:1]; cpu_dout = data;
            ram_wr = 1; cpu_cen = 1;
            @(negedge clk);
            ram_wr = 0; cpu_cen = 0;
        end
    endtask

    task vblank;
        begin
            @(negedge clk) vbl = 1;
            repeat (2) @(negedge clk);
            vbl = 0;
        end
    endtask

    task tick;
        begin
            @(negedge clk) frame_tick = 1;
            @(negedge clk) frame_tick = 0;
        end
    endtask

    task expect_red(input exp1, input exp2, input [255:0] what);
        begin
            if( red_p1 !== exp1 || red_p2 !== exp2 ) begin
                errors = errors + 1;
                $display("FAIL %0s: red_p1=%b red_p2=%b expected %b/%b",
                         what, red_p1, red_p2, exp1, exp2);
            end
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        expect_red(0, 0, "reset");

        // Blue (0) then green (8) for P1: never red.
        cpu_write(24'h0c16e4, 8'h00); vblank;
        expect_red(0, 0, "P1 blue");
        cpu_write(24'h0c16e4, 8'h08); vblank;
        expect_red(0, 0, "P1 green");
        cpu_write(24'h0c16e4, 8'h0c); vblank;
        expect_red(0, 0, "P1 green update state");

        // Red spawn/update states (0x10/0x14): red, but only
        // published at the next vblank (struct-swap safety).
        cpu_write(24'h0c16e4, 8'h10);
        expect_red(0, 0, "P1 red before vblank latch");
        vblank;
        expect_red(1, 0, "P1 red");
        cpu_write(24'h0c16e4, 8'h14); vblank;
        expect_red(1, 0, "P1 red update state");

        // P2 red independently; P1 back to blue.
        cpu_write(24'h0c1744, 8'h10);
        cpu_write(24'h0c16e4, 8'h00); vblank;
        expect_red(0, 1, "P1 blue, P2 red");

        // Struct swap copies exchange the words mid-frame; the
        // latched outputs must not follow until vblank, and the
        // swap back restores the resting values.
        cpu_write(24'h0c16e4, 8'h10);  // P2 word copied to P1 slot
        cpu_write(24'h0c1744, 8'h00);  // P1 word copied to P2 slot
        expect_red(0, 1, "mid-swap outputs held");
        cpu_write(24'h0c16e4, 8'h00);  // swap back
        cpu_write(24'h0c1744, 8'h10);
        vblank;
        expect_red(0, 1, "after swap back");

        // Other addresses and disabled pcb never move the flags.
        cpu_write(24'h0c16e2, 8'h10); vblank;  // pending word
        expect_red(0, 1, "pending weapon ignored");
        en = 0;
        cpu_write(24'h0c16e4, 8'h10); vblank;
        expect_red(0, 1, "disabled on other pcb");
        en = 1;

        // 1P set: shifted struct, P2 slot inert.
        fs_1p = 1;
        cpu_write(24'h0c16e4, 8'h00); vblank;
        expect_red(0, 1, "1P ignores 2P P1 slot");
        cpu_write(24'h0c12e4, 8'h10); vblank;
        expect_red(1, 1, "1P red at shifted struct");
        cpu_write(24'h0c1744, 8'h00); vblank;
        expect_red(1, 1, "1P ignores P2 slot");
        fs_1p = 0;
        cpu_write(24'h0c16e4, 8'h00);
        cpu_write(24'h0c1744, 8'h00); vblank;
        expect_red(0, 0, "back to 2P blue/blue");

        // Smart gating: blue weapon pulses 1 frame in 5...
        shot = 1;
        tick;
        if( shot_core !== 1'b1 ) begin
            errors = errors + 1;
            $display("FAIL blue first tick: shot_core=%b", shot_core);
        end
        tick;
        if( shot_core !== 1'b0 ) begin
            errors = errors + 1;
            $display("FAIL blue quiet tick: shot_core=%b", shot_core);
        end
        // ...red pickup mid-hold passes Shot steady every frame...
        cpu_write(24'h0c16e4, 8'h10); vblank;
        repeat (6) begin
            tick;
            if( shot_core !== 1'b1 ) begin
                errors = errors + 1;
                $display("FAIL red steady: shot_core=%b", shot_core);
            end
        end
        // ...and switching back to blue resumes the pulse train
        // on its first frame tick.
        cpu_write(24'h0c16e4, 8'h00); vblank;
        tick;
        if( shot_core !== 1'b1 ) begin
            errors = errors + 1;
            $display("FAIL blue resume tick: shot_core=%b", shot_core);
        end
        tick;
        if( shot_core !== 1'b0 ) begin
            errors = errors + 1;
            $display("FAIL blue resume quiet: shot_core=%b", shot_core);
        end
        shot = 0;

        if( errors == 0 ) $display("PASS tb_fireshark_red");
        else $display("FAIL tb_fireshark_red: %0d errors", errors);
        $finish;
    end
endmodule
