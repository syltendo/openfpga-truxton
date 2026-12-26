// Parity bench top for Jalon 1 (Verilator). See SIM.md.
//
// The DUT is selected at compile time:
//   -DORIGINAL : dut = emu (verbatim zerowing.sv) + hps_io/pll/arcade_video/
//                screen_rotate bench substitutions.
//   (default)  : dut = truxton_test_top (extract bench top, sim only).
//
// Both benches share: this top, the SDRAM chip model, the trace taps and
// logging, the stop condition. The DUT instance is named `dut` in both, so
// the ioctl pump's absolute ack reference (tb_parity.dut.sdram_ack) is the
// same text in both.
//
// Clocks are driven by the C++ harness: CLK_50M at 70 MHz (the behavioral
// PLL passes it through as clk_sys), CLK_AUDIO at 24.576 MHz (original
// bench only; the extract has no audio clock).
//
// Trace streams (DPI, binary, identical format both benches):
//   bus : {5'b0, cpu_a[23:0], cpu_as_n, cpu_rw, dtack_n, cpu_dout, cpu_din}
//         sampled at each clk_10M pulse (pre-edge values at the clk_sys
//         edge where clk_10M is high -- the convention the design itself
//         uses for its clk_10M-keyed registers).
//   vid : {36'b0, rgb[23:0], hsync, vsync, hbl, vbl} at each clk_7M pulse.
//   frm : FNV-1a-64 hash of the rgb stream of each frame, emitted at each
//         vbl rising edge of the clk_7M-sampled stream.
//   aud : final audio output value at each OPL2 sample_valid event
//         (original: AUDIO_L at CLK_AUDIO edges; extract: the clk_sys
//         final sample register at clk_sys edges -- both read the
//         pre-edge value, i.e. the previous sample after gain).
module tb_parity(
    input  wire CLK_50M,
    input  wire CLK_AUDIO,
    input  wire RESET,
    output wire STOP_REQ
);
    import "DPI-C" function void dpi_log_bus(input longint unsigned word);
    import "DPI-C" function void dpi_log_vid(input longint unsigned word);
    import "DPI-C" function void dpi_log_frame(input longint unsigned hash);
    import "DPI-C" function void dpi_log_aud(input shortint val);

    // SDRAM chip wiring (identical in both benches)
    wire [15:0] sdram_dq;
    wire        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n,
                sdram_we_n, sdram_dqml, sdram_dqmh;
    wire [12:0] sdram_a;
    wire [1:0]  sdram_ba;

`ifdef ORIGINAL
    wire [48:0] hps_bus;
    wire [3:0]  adc_bus;
    wire [15:0] aud_l;
    emu dut(
        .CLK_50M(CLK_50M),
        .RESET(RESET),
        .HPS_BUS(hps_bus),
        .CLK_VIDEO(),
        .CE_PIXEL(),
        .VIDEO_ARX(),
        .VIDEO_ARY(),
        .VGA_R(),
        .VGA_G(),
        .VGA_B(),
        .VGA_HS(),
        .VGA_VS(),
        .VGA_DE(),
        .VGA_F1(),
        .VGA_SL(),
        .VGA_SCALER(),
        .HDMI_WIDTH('0),
        .HDMI_HEIGHT('0),
        .HDMI_FREEZE(),
        .FB_EN(),
        .FB_FORMAT(),
        .FB_WIDTH(),
        .FB_HEIGHT(),
        .FB_BASE(),
        .FB_STRIDE(),
        .FB_VBL('0),
        .FB_LL('0),
        .FB_FORCE_BLANK(),
        .LED_USER(),
        .LED_POWER(),
        .LED_DISK(),
        .BUTTONS(),
        .CLK_AUDIO(CLK_AUDIO),
        .AUDIO_L(aud_l),
        .AUDIO_R(),
        .AUDIO_S(),
        .AUDIO_MIX(),
        .ADC_BUS(adc_bus),
        .SD_SCK(),
        .SD_MOSI(),
        .SD_MISO('0),
        .SD_CS(),
        .SD_CD('0),
        .DDRAM_CLK(),
        .DDRAM_BUSY('0),
        .DDRAM_BURSTCNT(),
        .DDRAM_ADDR(),
        .DDRAM_DOUT('0),
        .DDRAM_DOUT_READY('0),
        .DDRAM_RD(),
        .DDRAM_DIN(),
        .DDRAM_BE(),
        .DDRAM_WE(),
        .SDRAM_CLK(sdram_clk),
        .SDRAM_CKE(sdram_cke),
        .SDRAM_A(sdram_a),
        .SDRAM_BA(sdram_ba),
        .SDRAM_DQ(sdram_dq),
        .SDRAM_DQML(sdram_dqml),
        .SDRAM_DQMH(sdram_dqmh),
        .SDRAM_nCS(sdram_cs_n),
        .SDRAM_nCAS(sdram_cas_n),
        .SDRAM_nRAS(sdram_ras_n),
        .SDRAM_nWE(sdram_we_n),
        .UART_CTS('0),
        .UART_RTS(),
        .UART_RXD('0),
        .UART_TXD(),
        .UART_DTR(),
        .UART_DSR('0),
        .USER_IN('0),
        .USER_OUT(),
        .OSD_STATUS('0)
    );
`else
    truxton_test_top dut(
        .CLK_50M(CLK_50M),
        .RESET(RESET),
        .SDRAM_CLK(sdram_clk),
        .SDRAM_CKE(sdram_cke),
        .SDRAM_A(sdram_a),
        .SDRAM_BA(sdram_ba),
        .SDRAM_DQ(sdram_dq),
        .SDRAM_DQML(sdram_dqml),
        .SDRAM_DQMH(sdram_dqmh),
        .SDRAM_nCS(sdram_cs_n),
        .SDRAM_nCAS(sdram_cas_n),
        .SDRAM_nRAS(sdram_ras_n),
        .SDRAM_nWE(sdram_we_n)
    );
`endif

    sdram_chip_model chip(
        .clk  (sdram_clk),
        .cke  (sdram_cke),
        .a    (sdram_a),
        .ba   (sdram_ba),
        .cs_n (sdram_cs_n),
        .ras_n(sdram_ras_n),
        .cas_n(sdram_cas_n),
        .we_n (sdram_we_n),
        .dqml (sdram_dqml),
        .dqmh (sdram_dqmh),
        .dq   (sdram_dq)
    );

    // ---------------- trace taps (hierarchical, bench only) ----------------
`ifdef ORIGINAL
    wire        t_clk10 = dut.clk_10M;
    wire        t_clk7  = dut.clk_7M;
    wire [23:0] t_cpu_a = dut.cpu_a;
    wire        t_as_n  = dut.cpu_as_n;
    wire        t_rw    = dut.cpu_rw;
    wire [15:0] t_dout  = dut.cpu_dout;
    wire [15:0] t_din   = dut.cpu_din;
    wire        t_dtack = dut.dtack_n;
    wire [23:0] t_rgb   = dut.rgb;
    wire        t_hs    = dut.hsync;
    wire        t_vs    = dut.vsync;
    wire        t_hbl   = dut.hbl;
    wire        t_vbl   = dut.vbl;
    wire        t_sv    = dut.opl2_fpga.sample_valid;
    wire [15:0] t_aud   = aud_l;
    wire        t_done  = dut.hps_io.pump.done;
`else
    wire        t_clk10 = dut.u_core.clk_10M;
    wire        t_clk7  = dut.u_core.clk_7M;
    wire [23:0] t_cpu_a = dut.u_core.cpu_a;
    wire        t_as_n  = dut.u_core.cpu_as_n;
    wire        t_rw    = dut.u_core.cpu_rw;
    wire [15:0] t_dout  = dut.u_core.cpu_dout;
    wire [15:0] t_din   = dut.u_core.cpu_din;
    wire        t_dtack = dut.u_core.dtack_n;
    wire [23:0] t_rgb   = dut.u_core.rgb;
    wire        t_hs    = dut.u_core.hsync;
    wire        t_vs    = dut.u_core.vsync;
    wire        t_hbl   = dut.u_core.hbl;
    wire        t_vbl   = dut.u_core.vbl;
    wire        t_sv    = dut.u_core.opl_sv;
    wire [15:0] t_aud   = dut.u_core.audio_out;
    wire        t_done  = dut.pump.done;
`endif

    // ---------------- bus trace ----------------
    always @(posedge CLK_50M) begin
`ifndef DEMONSWORLD
`ifndef FAST_BENCH
        if (t_clk10)
            dpi_log_bus({5'b0, t_cpu_a, t_as_n, t_rw, t_dtack, t_dout, t_din});
`endif
`endif
    end

    // ---------------- video trace + per-frame hash ----------------
    reg [63:0] fhash = 64'hcbf29ce484222325;
    reg        vbl_prev_s = 1'b0;
    reg [15:0] frames_after_dl = 16'd0;
    always @(posedge CLK_50M) begin : vidlog
        reg [63:0] h;
        if (t_clk7) begin
`ifndef DEMONSWORLD
`ifndef FAST_BENCH
            dpi_log_vid({36'b0, t_rgb, t_hs, t_vs, t_hbl, t_vbl});
`endif
`endif
            h = fhash;
            if (t_vbl && !vbl_prev_s) begin
                dpi_log_frame(h);
                h = 64'hcbf29ce484222325;
                if (t_done) frames_after_dl <= frames_after_dl + 1'b1;
            end
            fhash <= (h ^ {40'b0, t_rgb}) * 64'h100000001b3;
            vbl_prev_s <= t_vbl;
        end
    end

    // ---------------- audio trace ----------------
`ifdef ORIGINAL
    always @(posedge CLK_AUDIO) begin
        if (t_sv) dpi_log_aud(t_aud);
    end
`else
    always @(posedge CLK_50M) begin
`ifndef FAST_BENCH
        if (t_sv) dpi_log_aud(t_aud);
`endif
    end
`endif

`ifdef DEMONSWORLD
    // Demon's World boot check: DSP event log + 60 frames after download.
    reg dsp_active_d = 1'b0;
    reg done_d = 1'b0;
    reg dsp_released = 1'b0;
    reg dsp_ctrl_d = 1'b0;
    reg prot_seen = 1'b0;
    reg [31:0] cycles_after_release = 32'd0;
    reg [31:0] cycles_after_download = 32'd0;
    reg cpu_halt_d = 1'b0;
    reg [31:0] dsp_port_writes = 32'd0;
    always @(posedge CLK_50M) begin
        if (t_done && !done_d)
            $display("DEMONS download done t=%0t cpu_a=%h dsp_rom_loaded=%b", $time, dut.u_core.cpu_a, dut.u_core.dsp_rom_loaded);
        done_d <= t_done;
        if (dut.u_core.demon_dsp_ctrl_write && !dsp_ctrl_d)
            $display("DEMONS DSP ctrl write data=%h cpu_a=%h loaded=%b", dut.u_core.cpu_dout, dut.u_core.cpu_a, dut.u_core.dsp_rom_loaded);
        dsp_ctrl_d <= dut.u_core.demon_dsp_ctrl_write;
        if (!prot_seen && dut.u_core.cpu_a >= 24'h001416 && dut.u_core.cpu_a <= 24'h001480) begin
            $display("DEMONS protection subroutine cpu_a=%h", dut.u_core.cpu_a);
            prot_seen <= 1'b1;
        end
        if (dut.u_core.dsp_active && !dsp_active_d)
            $display("DEMONS DSP active t=%0t pc=%h", $time, dut.u_core.tms_rom_addr);
        if (dut.u_core.cpu_halt_by_dsp && !cpu_halt_d)
            $display("DEMONS 68K halt by DSP t=%0t cpu_a=%h", $time, dut.u_core.cpu_a);
        if (!dut.u_core.cpu_halt_by_dsp && cpu_halt_d) begin
            $display("DEMONS 68K released t=%0t cpu_a=%h dsp_port_writes=%0d", $time, dut.u_core.cpu_a, dsp_port_writes);
            dsp_released <= 1'b1;
        end
        if (dsp_released)
            cycles_after_release <= cycles_after_release + 32'd1;
        if (t_done) begin
            cycles_after_download <= cycles_after_download + 32'd1;
            if (cycles_after_download != 32'd0 &&
                cycles_after_download[24:0] == 25'd0)
                $display("DEMONS progress after_download=%0d cpu_a=%h dsp_active=%b halt=%b released=%b frames=%0d",
                         cycles_after_download, dut.u_core.cpu_a,
                         dut.u_core.dsp_active, dut.u_core.cpu_halt_by_dsp,
                         dsp_released, frames_after_dl);
        end
        if (dut.u_core.demon_tms_port_wr) begin
            dsp_port_writes <= dsp_port_writes + 32'd1;
            if (dsp_port_writes < 32'd40)
                $display("DEMONS DSP OUT port=%0d data=%h seg=%0d addr=%h execute=%b t=%0t",
                         dut.u_core.demon_tms_port, dut.u_core.tms_dout,
                         dut.u_core.dsp_host_seg, dut.u_core.shared_dsp_ram_addr,
                         dut.u_core.dsp_execute, $time);
        end
        dsp_active_d <= dut.u_core.dsp_active;
        cpu_halt_d <= dut.u_core.cpu_halt_by_dsp;
    end
    assign STOP_REQ = t_done && ((frames_after_dl >= 180) || (dsp_released && cycles_after_release >= 32'd2000000));
`else
    // Stop after the download plus 150 full frames (boot + >= 2 s attract).
`ifdef FRAMES_DEF
    assign STOP_REQ = t_done && (frames_after_dl >= `FRAMES_DEF);
`else
    assign STOP_REQ = t_done && (frames_after_dl >= 150);
`endif
`endif

`ifdef ZW_FORCE_Z80
    // Bench-only workaround for the known Zero Wing SOUND
    // ERROR artefact (upstream-identical, 2026-12-25): the
    // Z80 never leaves reset in this bench, so the 68k sound
    // test waits forever and no coin/start is ever seen.
    // Forcing the Z80 reset released after download lets
    // the real program reach the title and a real game, so
    // the Start Stage substitution can be observed. This
    // touches bench code only, never the core.
    always @(posedge CLK_50M)
        if (t_done) dut.u_core.reset_z80_n = 1'b1;
`endif
`ifdef ZW_LOG
    // Zero Wing Start Stage bench (2026-12-26): log every RAM
    // word write to the flag/state/checkpoint/stage/rank/
    // music words of both sets, with the frame count, so the
    // substitution (or its absence in attract) is directly
    // readable. Extract bench only.
    always @(posedge CLK_50M) begin
        if (t_done && dut.u_core.clk_10M && dut.u_core.ram_cs &&
            !dut.u_core.cpu_rw && !dut.u_core.cpu_lds_n &&
            !dut.u_core.cpu_uds_n &&
            (dut.u_core.cpu_a == 24'h081b6a ||
             dut.u_core.cpu_a == 24'h081b6c ||
             dut.u_core.cpu_a == 24'h081ba6 ||
             dut.u_core.cpu_a == 24'h081ba8 ||
             dut.u_core.cpu_a == 24'h081bac ||
             dut.u_core.cpu_a == 24'h081bb6 ||
             dut.u_core.cpu_a == 24'h081898 ||
             dut.u_core.cpu_a == 24'h08189a ||
             dut.u_core.cpu_a == 24'h0818b6 ||
             dut.u_core.cpu_a == 24'h0818b8 ||
             dut.u_core.cpu_a == 24'h0818bc ||
             dut.u_core.cpu_a == 24'h0818c6 ||
             dut.u_core.cpu_a == 24'h0818ee))
            $display("ZW frame=%0d wr %h = %h subst=%b in_game=%b",
                     frames_after_dl, dut.u_core.cpu_a,
                     dut.u_core.cpu_dout,
                     dut.u_core.zw_subst,
                     dut.u_core.zerowing_in_game);
    end
`endif
`ifdef HF_LOG
    // Hellfire Start Stage bench (2026-12-26): log every RAM
    // word write to flag/state/checkpoint/stage/loop/rank,
    // with the frame count. Extract bench only.
    always @(posedge CLK_50M) begin
        if (t_done && dut.u_core.clk_10M && dut.u_core.ram_cs &&
            !dut.u_core.cpu_rw && !dut.u_core.cpu_lds_n &&
            !dut.u_core.cpu_uds_n &&
            (dut.u_core.cpu_a == 24'h0425f4 ||
             dut.u_core.cpu_a == 24'h0425f6 ||
             dut.u_core.cpu_a == 24'h042656 ||
             dut.u_core.cpu_a == 24'h042658 ||
             dut.u_core.cpu_a == 24'h04265a ||
             dut.u_core.cpu_a == 24'h04265c ||
             dut.u_core.cpu_a == 24'h04265e))
            $display("HF frame=%0d wr %h = %h subst=%b in_game=%b",
                     frames_after_dl, dut.u_core.cpu_a,
                     dut.u_core.cpu_dout,
                     dut.u_core.hf_subst,
                     dut.u_core.hellfire_in_game);
    end
`endif
`ifdef OZ_LOG
    // Out Zone Start Stage bench (2026-12-26): log every RAM
    // word write to flag/state/music/checkpoint/stage/loop/
    // rank, with the frame count. Extract bench only.
    always @(posedge CLK_50M) begin
        if (t_done && dut.u_core.clk_10M && dut.u_core.ram_cs &&
            !dut.u_core.cpu_rw && !dut.u_core.cpu_lds_n &&
            !dut.u_core.cpu_uds_n &&
            (dut.u_core.cpu_a == 24'h240bc8 ||
             dut.u_core.cpu_a == 24'h240bca ||
             dut.u_core.cpu_a == 24'h240b84 ||
             dut.u_core.cpu_a == 24'h240c00 ||
             dut.u_core.cpu_a == 24'h240c02 ||
             dut.u_core.cpu_a == 24'h240c04 ||
             dut.u_core.cpu_a == 24'h240bf4))
            $display("OZ frame=%0d wr %h = %h subst=%b in_game=%b",
                     frames_after_dl, dut.u_core.cpu_a,
                     dut.u_core.cpu_dout,
                     dut.u_core.oz_subst,
                     dut.u_core.outzone_in_game);
        if (t_done && dut.u_core.oz_b_ack)
            $display("OZ frame=%0d portB %h = %h",
                     frames_after_dl, dut.u_core.oz_b_addr,
                     dut.u_core.oz_b_data);
    end
`endif
`ifdef FS_LOG
    // Fire Shark Start Stage bench (2026-12-26): log every
    // RAM word write to flag/state/checkpoint/area/loop/
    // music (both layouts), with the frame count. Extract
    // bench only.
    always @(posedge CLK_50M) begin
        if (t_done && dut.u_core.clk_10M && dut.u_core.ram_cs &&
            !dut.u_core.cpu_rw && !dut.u_core.cpu_lds_n &&
            !dut.u_core.cpu_uds_n &&
            (dut.u_core.cpu_a == 24'h0c1e6a ||
             dut.u_core.cpu_a == 24'h0c1e6c ||
             dut.u_core.cpu_a == 24'h0c1eaa ||
             dut.u_core.cpu_a == 24'h0c1eac ||
             dut.u_core.cpu_a == 24'h0c1eae ||
             dut.u_core.cpu_a == 24'h0c1eb8 ||
             dut.u_core.cpu_a == 24'h0c1afc ||
             dut.u_core.cpu_a == 24'h0c1afe ||
             dut.u_core.cpu_a == 24'h0c1b1a ||
             dut.u_core.cpu_a == 24'h0c1b1c ||
             dut.u_core.cpu_a == 24'h0c1b5c ||
             dut.u_core.cpu_a == 24'h0c1b5e ||
             dut.u_core.cpu_a == 24'h0c1b1e ||
             dut.u_core.cpu_a == 24'h0c1b60 ||
             dut.u_core.cpu_a == 24'h0c1b2a))
            $display("FS frame=%0d wr %h = %h subst=%b in_game=%b",
                     frames_after_dl, dut.u_core.cpu_a,
                     dut.u_core.cpu_dout,
                     dut.u_core.fs_subst,
                     dut.u_core.fireshark_in_game);
        if (t_done && dut.u_core.fs_b_req)
            $display("FS frame=%0d portB %h = %h",
                     frames_after_dl, dut.u_core.fs_b_addr,
                     dut.u_core.fs_b_data);
    end
`endif
endmodule
