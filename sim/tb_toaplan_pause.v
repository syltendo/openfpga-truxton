// Unit test for button pause (Syl, 2026-12-26): toaplan_pause
// toggle semantics + pause_dim scaling.
//   R press toggles, holding R does not retrigger, R while the
//   Pocket menu is open is ignored, reset clears the pause,
//   menu black wins over the 75% button-pause dim, and the dim
//   is exact floor(3*v/4) on every channel value.
// Run: iverilog -o /tmp/tb_toaplan_pause sim/tb_toaplan_pause.v \
//        hdl/toaplan_pause.v hdl/pause_dim.v && \
//      vvp /tmp/tb_toaplan_pause
`timescale 1ns/1ps
module tb_toaplan_pause;
    reg clk = 0, rst = 0, osd = 0, btn = 0;
    wire paused;
    reg menu = 0, dim75 = 0;
    reg [23:0] rgb_in = 0;
    wire [23:0] rgb_out;
    integer errors = 0;
    integer v;
    reg [7:0] expv;

    toaplan_pause dut(.clk(clk), .rst(rst), .osd_shown(osd),
                      .btn(btn), .paused(paused));
    pause_dim u_dim(.menu(menu), .dim75(dim75),
                    .rgb_in(rgb_in), .rgb_out(rgb_out));

    always #5 clk = ~clk;

    task tick; begin @(posedge clk); #1; end endtask
    task press_r; begin btn = 1; tick; tick; btn = 0; tick; end endtask
    task expect_paused(input exp, input [255:0] what);
        begin
            if (paused !== exp) begin
                errors = errors + 1;
                $display("FAIL %0s: paused=%b expected %b",
                         what, paused, exp);
            end
        end
    endtask
    task check_rgb(input [23:0] exp, input [255:0] what);
        begin
            #1;
            if (rgb_out !== exp) begin
                errors = errors + 1;
                $display("FAIL %0s: rgb_out=%h expected %h",
                         what, rgb_out, exp);
            end
        end
    endtask

    initial begin
        tick; expect_paused(0, "starts running");
        press_r; expect_paused(1, "R pauses");
        // Holding R must not retrigger.
        btn = 1; tick; tick; tick; tick;
        expect_paused(0, "second R resumes");
        tick; tick; expect_paused(0, "held R no retrigger");
        btn = 0; tick;
        press_r; expect_paused(1, "R pauses again");
        // Menu open: R ignored both ways, pause state kept.
        osd = 1; press_r; expect_paused(1, "R in menu ignored");
        osd = 0; tick;
        expect_paused(1, "menu close keeps button pause");
        press_r; expect_paused(0, "R resumes after menu");
        osd = 1; press_r; expect_paused(0, "R in menu no pause");
        osd = 0; tick;
        // Reset clears and ignores.
        press_r; expect_paused(1, "paused before reset");
        rst = 1; tick; expect_paused(0, "reset clears pause");
        press_r; expect_paused(0, "R during reset ignored");
        rst = 0; tick;
        press_r; expect_paused(1, "R works after reset");
        press_r; expect_paused(0, "final resume");

        // RGB: full, 75% exact, menu black wins.
        menu = 0; dim75 = 0;
        rgb_in = 24'hffffff; check_rgb(24'hffffff, "full white");
        rgb_in = 24'h804020; check_rgb(24'h804020, "full colour");
        dim75 = 1;
        rgb_in = 24'h000000; check_rgb(24'h000000, "75 black");
        rgb_in = 24'hffffff; check_rgb(24'hbfbfbf, "75 white 191");
        rgb_in = 24'h804020; check_rgb(24'h603018, "75 colour");
        rgb_in = 24'hff0000; check_rgb(24'hbf0000, "75 red only");
        for (v = 0; v < 256; v = v + 1) begin
            rgb_in = {v[7:0], v[7:0], v[7:0]};
            expv = (v*3)>>2;
            check_rgb({expv, expv, expv}, "75 sweep all values");
        end
        menu = 1;
        rgb_in = 24'hffffff; check_rgb(24'h000000, "menu black wins");
        dim75 = 0;
        rgb_in = 24'h804020; check_rgb(24'h000000, "menu black alone");
        menu = 0;
        rgb_in = 24'h804020; check_rgb(24'h804020, "resume full");

        if (errors == 0) $display("PASS tb_toaplan_pause");
        else $display("FAIL tb_toaplan_pause: %0d errors", errors);
        $finish;
    end
endmodule
