`default_nettype none
// Unit test for truxton_invincible: the Test Mode (DSWA bit 2)
// force must stay off at boot / title / attract demo even with
// the setting on, turn on in a real game, follow the setting
// live mid-game, and never fire on other pcbs.
//
// The attract demo is the case that bit on hardware (Syl,
// 2026-12-25: idle attract fell into the service menu with
// Invincibility left on): demo gameplay runs in state 5 like a
// real game, separated only by the demo flag (0x081cfd bit 7;
// attract init writes flag word 0x0080/0x00a0, a real start
// writes 0x0002). The sequence below replays the write order
// from the simulation bench log.
// Run: iverilog -o /tmp/tb_inv sim/tb_truxton_invincible.v \
//        hdl/truxton_invincible.v && vvp /tmp/tb_inv
`timescale 1ns/1ps
module tb_truxton_invincible;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg        setting = 0;
    reg        state_wr = 0;
    reg [15:0] state_data = 0;
    reg        flag_wr = 0;
    reg [7:0]  flag_data = 0;
    wire       force_service;
    wire       in_game_real;
    integer    errors = 0;

    truxton_invincible dut(.clk(clk), .rst(rst), .en(en),
                           .setting(setting), .state_wr(state_wr),
                           .state_data(state_data),
                           .flag_wr(flag_wr), .flag_data(flag_data),
                           .force_service(force_service),
                           .in_game_real(in_game_real));

    always #5 clk = ~clk;

    task check(input expected, input [511:0] what);
        begin
            #1;
            if( force_service !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: force=%b expected %b",
                         what, force_service, expected);
            end
        end
    endtask

    task check_game(input expected, input [511:0] what);
        begin
            #1;
            if( in_game_real !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: in_game_real=%b expected %b",
                         what, in_game_real, expected);
            end
        end
    endtask

    task write_state(input [15:0] v);
        begin
            @(negedge clk); state_wr = 1; state_data = v;
            @(negedge clk); state_wr = 0;
        end
    endtask

    task write_flag(input [7:0] v);
        begin
            @(negedge clk); flag_wr = 1; flag_data = v;
            @(negedge clk); flag_wr = 0;
        end
    endtask

    initial begin
        setting = 1;
        repeat (4) @(negedge clk);
        check(1'b0, "reset, setting on");
        rst = 0;
        write_state(16'h0020); check(1'b0, "RAM test write");
        write_flag(8'h80);     check(1'b0, "attract flag 0x80");
        write_state(16'd0);    check(1'b0, "state 0");
        write_state(16'd1);    check(1'b0, "title state 1");
        write_flag(8'ha0);     check(1'b0, "attract flag 0xa0");
        write_state(16'd4);    check(1'b0, "attract state 4");
        write_state(16'd1);    check(1'b0, "title again");

        // Attract demo gameplay: state 5, demo flag set. The
        // hardware bug: force must stay OFF here.
        write_state(16'd5);
        check(1'b0, "demo gameplay state 5, setting on");
        check_game(1'b0, "demo is not a real game");
        write_state(16'd1);    check(1'b0, "demo ends, title");

        // Real game start: flag 0x02 + state 5.
        write_flag(8'h02);     check(1'b0, "real flag, before state 5");
        write_state(16'd5);
        check(1'b1, "in game, setting on");
        check_game(1'b1, "real game");

        setting = 0;           check(1'b0, "in game, setting off");
        check_game(1'b1, "real game, setting off");
        setting = 1;           check(1'b1, "in game, setting on again");

        write_flag(8'h04);     check(1'b1, "game over flag 0x04");
        write_state(16'd6);    check(1'b0, "continue state 6");
        write_state(16'd5);    check(1'b1, "resumed state 5");

        // Back to attract: demo flag returns, force off.
        write_flag(8'h80);     check(1'b0, "attract flag returns");
        write_state(16'd0);    check(1'b0, "attract state 0");
        write_state(16'd5);    check(1'b0, "demo again, setting on");

        write_flag(8'h02);     check(1'b1, "real game again");
        en = 0;
        check(1'b0, "other pcb real game");
        check_game(1'b0, "other pcb not in game");
        en = 1;                check(1'b1, "Truxton again");

        rst = 1;
        repeat (2) @(negedge clk);
        check(1'b0, "reset clears latches");
        rst = 0;
        check(1'b0, "after reset, before state 5");
        write_state(16'd5);    check(1'b1, "state 5 after reset");

        if( errors == 0 ) $display("PASS tb_truxton_invincible");
        else $display("FAIL tb_truxton_invincible: %0d errors", errors);
        $finish;
    end
endmodule
