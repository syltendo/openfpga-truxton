// Unit test for truxton_weapon: the launch task's template
// copy (ROM 0x5924: 64-byte template over the player object
// 0x081820, pending/active/power zeroed), capsule pickups
// (ROM 0x6a70 red clr pending/active, 0x6a9a green, 0x6ac8
// blue pending only), the attract demo's random weapon
// overwrite (ROM 0x594a, in_game low), and live setting
// changes in and out of a real game.
// Run: iverilog -o /tmp/tb_weapon sim/tb_truxton_weapon.v \
//        hdl/truxton_weapon.v && vvp /tmp/tb_weapon
`timescale 1ns/1ps
module tb_truxton_weapon;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg  [1:0] setting = 0;
    reg        in_game = 0;
    reg        cpu_cen = 0;
    reg        ram_word_wr = 0;
    reg  [22:0] cpu_a = 0;
    reg  [15:0] cpu_dout = 0;
    wire       subst;
    wire [15:0] subst_data;
    wire       live_req;
    wire [15:0] live_data;
    reg        live_ack = 0;
    integer errors = 0;

    truxton_weapon dut(.clk(clk), .rst(rst), .en(en),
                       .setting(setting), .in_game(in_game),
                       .cpu_cen(cpu_cen),
                       .ram_word_wr(ram_word_wr),
                       .cpu_a(cpu_a), .cpu_dout(cpu_dout),
                       .subst(subst), .subst_data(subst_data),
                       .live_req(live_req), .live_data(live_data),
                       .live_ack(live_ack));

    always #5 clk = ~clk;

    task wr(input [22:0] addr, input [15:0] data,
            input exp_subst, input [15:0] exp_data,
            input [255:0] what);
        begin
            @(negedge clk);
            cpu_a = addr; cpu_dout = data;
            ram_word_wr = 1; cpu_cen = 1;
            #1;
            if( subst !== exp_subst ||
                (exp_subst && subst_data !== exp_data) ) begin
                errors = errors + 1;
                $display("FAIL %0s: subst=%b data=%h expected %b/%h",
                         what, subst, subst_data, exp_subst, exp_data);
            end
            @(posedge clk);
            @(negedge clk);
            ram_word_wr = 0; cpu_cen = 0;
        end
    endtask

    task set_setting(input [1:0] value);
        begin
            @(negedge clk); setting = value;
            @(posedge clk); @(negedge clk);
        end
    endtask

    task check_live(input exp_req, input [15:0] exp_data,
                    input [255:0] what);
        begin
            #1;
            if( live_req !== exp_req ||
                (exp_req && live_data !== exp_data) ) begin
                errors = errors + 1;
                $display("FAIL %0s: live_req=%b data=%h expected %b/%h",
                         what, live_req, live_data, exp_req, exp_data);
            end
        end
    endtask

    task ack_live;
        begin
            @(negedge clk); live_ack = 1;
            @(posedge clk); @(negedge clk); live_ack = 0;
        end
    endtask

    // Template copy tail: +0x1c/+0x1e marker pair, pending,
    // active, power (never substituted: level 1 each life).
    task template_copy(input exp_subst, input [15:0] exp_data,
                       input [255:0] what);
        begin
            wr(23'h040c1e, 16'h0000, 0, 0, "tpl +1c");
            wr(23'h040c1f, 16'h03f0, 0, 0, "tpl +1e marker");
            wr(23'h040c20, 16'h0000, exp_subst, exp_data,
               "tpl pending");
            wr(23'h040c21, 16'h0000, exp_subst, exp_data,
               "tpl active");
            wr(23'h040c22, 16'h0000, 0, 0, "tpl power stays 0");
        end
    endtask

    initial begin
        @(posedge clk); @(negedge clk); rst = 0;

        // --- Original: template copy untouched (stock) ---
        in_game = 1; setting = 0;
        template_copy(0, 0, "original respawn");

        // --- Blue chosen outside game: no live write, then
        // respawn / new game / continue template applies it ---
        in_game = 0;
        set_setting(3);
        check_live(0, 0, "no live write outside game");
        in_game = 1;
        template_copy(1, 16'h0010, "blue respawn");

        // --- Capsule pickups in play never substitute ---
        // Red pickup leaving blue (ROM 0x6a70).
        wr(23'h040c20, 16'h0000, 0, 0, "red pickup pending");
        wr(23'h040c21, 16'h0000, 0, 0, "red pickup active");
        // Green pickup (ROM 0x6a9a), blue pickup (0x6ac8).
        wr(23'h040c20, 16'h0008, 0, 0, "green pickup");
        wr(23'h040c20, 16'h0010, 0, 0, "blue pickup");
        // Marker word alone (position write in play) no arm.
        wr(23'h040c1f, 16'h03f0, 0, 0, "marker alone");
        wr(23'h040c20, 16'h0000, 0, 0, "no subst marker alone");
        // Pair then an intervening write disarms.
        wr(23'h040c1e, 16'h0000, 0, 0, "pair pre");
        wr(23'h040c1f, 16'h03f0, 0, 0, "pair marker");
        wr(23'h040c30, 16'h1234, 0, 0, "intervening write");
        wr(23'h040c20, 16'h0000, 0, 0, "disarmed pending");

        // --- Live switches in game, each direction ---
        set_setting(2);   // blue -> green
        check_live(1, 16'h0008, "live green");
        ack_live;
        check_live(0, 0, "live green acked");
        set_setting(1);   // green -> red
        check_live(1, 16'h0000, "live red");
        ack_live;
        set_setting(3);   // red -> blue
        check_live(1, 16'h0010, "live blue");
        // Back to Original before the write lands cancels it.
        set_setting(0);
        check_live(0, 0, "original cancels live");
        // Original respawn is stock again.
        template_copy(0, 0, "original respawn again");

        // --- Green respawn value ---
        in_game = 0; set_setting(2); in_game = 1;
        template_copy(1, 16'h0008, "green respawn");
        // Red explicitly forced at respawn (value 0 writes).
        in_game = 0; set_setting(1); in_game = 1;
        template_copy(1, 16'h0000, "red respawn");

        // --- Attract demo: template + random overwrite pass ---
        in_game = 0; set_setting(3);
        template_copy(0, 0, "demo template");
        wr(23'h040c20, 16'h0010, 0, 0, "demo random pending");
        wr(23'h040c21, 16'h0010, 0, 0, "demo random active");
        check_live(0, 0, "no live write in demo");

        // --- Other pcb: nothing happens ---
        en = 0; in_game = 1;
        template_copy(0, 0, "other pcb template");
        set_setting(2);
        check_live(0, 0, "other pcb live");
        en = 1;

        // --- Setting changed during reset: no stale edge ---
        @(negedge clk); rst = 1; setting = 3;
        @(posedge clk); @(negedge clk); rst = 0;
        @(posedge clk); @(negedge clk);
        check_live(0, 0, "no live edge after reset");
        template_copy(1, 16'h0010, "blue after reset");

        if( errors == 0 ) $display("PASS tb_truxton_weapon");
        else $display("FAIL tb_truxton_weapon: %0d errors", errors);
        $finish;
    end
endmodule
