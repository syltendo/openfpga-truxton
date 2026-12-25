`default_nettype none
// Unit test for truxton_invincible: the Test Mode (DSWA bit 2)
// force must stay off at boot / title / attract even with the
// setting on (boot would enter the service menu), turn on in
// the in-game state (0x081cfe == 5), follow the setting live
// mid-game, and never fire on other pcbs.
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
    wire       force_service;
    integer    errors = 0;

    truxton_invincible dut(.clk(clk), .rst(rst), .en(en),
                           .setting(setting), .state_wr(state_wr),
                           .state_data(state_data),
                           .force_service(force_service));

    always #5 clk = ~clk;

    task check(input expected, input [255:0] what);
        begin
            #1;
            if( force_service !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: force=%b expected %b",
                         what, force_service, expected);
            end
        end
    endtask

    task write_state(input [15:0] v);
        begin
            @(negedge clk); state_wr = 1; state_data = v;
            @(negedge clk); state_wr = 0;
        end
    endtask

    initial begin
        // Setting on from launch: no force through reset, boot
        // RAM-test state writes, title (1) or attract states.
        setting = 1;
        repeat (4) @(negedge clk);
        check(1'b0, "reset, setting on");
        rst = 0;
        write_state(16'h0020); check(1'b0, "RAM test write");
        write_state(16'd0);    check(1'b0, "state 0");
        write_state(16'd1);    check(1'b0, "title state 1");
        write_state(16'd4);    check(1'b0, "attract state 4");

        // Game start: force on.
        write_state(16'd5);    check(1'b1, "in game, setting on");

        // Live toggle mid-game, no reboot needed.
        setting = 0;           check(1'b0, "in game, setting off");
        setting = 1;           check(1'b1, "in game, setting on again");

        // Game over / continue countdown leaves state 5: off,
        // back on when play resumes.
        write_state(16'd6);    check(1'b0, "continue state 6");
        write_state(16'd5);    check(1'b1, "resumed state 5");
        write_state(16'd1);    check(1'b0, "back to title");

        // Other games: never forced, even in state 5.
        en = 0;
        write_state(16'd5);    check(1'b0, "other pcb state 5");
        en = 1;                check(1'b1, "Truxton again");

        // Reset clears the in-game latch (persistent setting on
        // must not re-enter service at boot).
        rst = 1;
        repeat (2) @(negedge clk);
        check(1'b0, "reset clears latch");
        rst = 0;
        check(1'b0, "after reset, before state 5");

        if( errors == 0 ) $display("PASS tb_truxton_invincible");
        else $display("FAIL tb_truxton_invincible: %0d errors", errors);
        $finish;
    end
endmodule
