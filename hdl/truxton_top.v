//============================================================================
// truxton_top -- Analogue Pocket top level for the Truxton / Tatsujin
// (Toaplan V1) core. Jalon 2 SKELETON: this file's job is to compile and
// fit on the Pocket FPGA (Cyclone V 5CEBA4F23C8) with the real design
// inside. Functional bring-up (ROM loading, SDRAM behaviour, video,
// audio, inputs) belongs to Jalons 3-6; every signal tied to a fixed
// value for the skeleton is listed in the Jalon 2 report.
//
// Structure (Mission 7 architecture):
//   truxton_pll (70 MHz) -> jtframe_pocket_base (vendored, unmodified)
//                        -> truxton_adapter -> toaplan_v1 (validated)
//                        -> sdram (original Toaplan controller, VHDL,
//                           original MiSTer geometry -- COL=10 is Jalon 3)
//
// The APF pin list is identical to jtframe_pocket_top's, so the fork's
// pocket.qsf pin assignments apply unchanged.
//============================================================================
module truxton_top(
    // clock inputs 74.25 MHz, not phase aligned
    input             clk_74a,
    input             clk_74b,

    // cartridge interface
    inout     [7:0]   cart_tran_bank2,
    output            cart_tran_bank2_dir,
    inout     [7:0]   cart_tran_bank3,
    output            cart_tran_bank3_dir,
    inout     [7:0]   cart_tran_bank1,
    output            cart_tran_bank1_dir,
    inout     [7:4]   cart_tran_bank0,
    output            cart_tran_bank0_dir,
    inout             cart_tran_pin30,
    output            cart_tran_pin30_dir,
    output            cart_pin30_pwroff_reset,
    inout             cart_tran_pin31,
    output            cart_tran_pin31_dir,

    // infrared
    input             port_ir_rx,
    output            port_ir_tx,
    output            port_ir_rx_disable,

    // GBA link port
    inout             port_tran_si,
    output            port_tran_si_dir,
    inout             port_tran_so,
    output            port_tran_so_dir,
    inout             port_tran_sck,
    output            port_tran_sck_dir,
    inout             port_tran_sd,
    output            port_tran_sd_dir,

    // cellular psram 0 and 1
    output    [21:16] cram0_a,
    inout     [15:0]  cram0_dq,
    input             cram0_wait,
    output            cram0_clk,
    output            cram0_adv_n,
    output            cram0_cre,
    output            cram0_ce0_n,
    output            cram0_ce1_n,
    output            cram0_oe_n,
    output            cram0_we_n,
    output            cram0_ub_n,
    output            cram0_lb_n,

    output    [21:16] cram1_a,
    inout     [15:0]  cram1_dq,
    input             cram1_wait,
    output            cram1_clk,
    output            cram1_adv_n,
    output            cram1_cre,
    output            cram1_ce0_n,
    output            cram1_ce1_n,
    output            cram1_oe_n,
    output            cram1_we_n,
    output            cram1_ub_n,
    output            cram1_lb_n,

    // sdram, 512 Mbit 16bit (64 MBytes)
    output    [12:0]  dram_a,
    output    [1:0]   dram_ba,
    inout     [15:0]  dram_dq,
    output    [1:0]   dram_dqm,
    output            dram_clk,
    output            dram_cke,
    output            dram_ras_n,
    output            dram_cas_n,
    output            dram_we_n,

    // sram, 2 Mbit 16bit (256kB)
    output    [16:0]  sram_a,
    inout     [15:0]  sram_dq,
    output            sram_oe_n,
    output            sram_we_n,
    output            sram_ub_n,
    output            sram_lb_n,

    // vblank driven by dock
    input             vblank,

    // i/o to 6515D breakout usb uart
    output            dbg_tx,
    input             dbg_rx,

    // i/o pads near jtag connector
    output            user1,
    input             user2,

    // RFU internal i2c bus
    inout             aux_sda,
    output            aux_scl,

    // RFU, do not use
    inout             bist,
    output            vpll_feed,

    // video, audio output to scaler
    output     [11:0] scal_vid,
    output            scal_clk,
    output            scal_de,
    output            scal_skip,
    output            scal_vs,
    output            scal_hs,

    output            scal_audmclk,
    input             scal_audadc,
    output            scal_auddac,
    output            scal_audlrck,

    inout             spi_clk,
    inout       [1:0] spi_dio,
    input             spi_ss,

    // controller data
    inout             bridge_1wire
);

// ---------------------------------------------------------------------
// Clocks: dedicated 70 MHz game PLL (Jalon 2 decision 1).
// clk_rom = clk48 = clk_sys: jtframe_pocket_base only consumes clk48
// in its line-frame-buffer path, which is not compiled in (no
// JTFRAME_LF_BUFFER); its other blocks run on clk_rom/clk_sys, which
// are the same clock in the jtframe Pocket model too.
// ---------------------------------------------------------------------
wire clk_sys;
wire pll_locked;

truxton_pll u_pll(
    .refclk   ( clk_74a   ),
    .rst      ( 1'b0      ),
    .outclk_0 ( clk_sys   ),
    .outclk_1 ( dram_clk  ),
    .locked   ( pll_locked)
);

// ---------------------------------------------------------------------
// Core <-> base wiring
// ---------------------------------------------------------------------
wire [23:0] rgb_game;
wire        hbl, vbl, hsync, vsync;
wire        pxl_cen, pxl2_cen;
wire signed [15:0] audio_game;

// Two pauses (Syl, 2026-12-26), consistent with Gradius and
// Salamander. Pocket-menu pause is the standing rule for every
// core he develops: pause while the Pocket menu is open on a
// plain black background, no JT splash/logo/credits, resume on
// close (the 25% dim prototype of 2026-12-25 read as black
// under the PocketOS overlay, so black is explicit again).
// Button pause on R (toaplan_pause below): the game freezes
// with the image visible at 75% brightness, audio muted, a
// second R resumes at full brightness. osd_shown is jtframe's
// inmenu host-command level; either pause freezes the CPUs
// inside toaplan_v1 (pause_request) while video timing keeps
// running for the scaler, and rotation is untouched, so
// vertical games stay upright (or in TATE) while paused.
wire        osd_shown;
wire        btn_paused;
wire [23:0] rgb;
pause_dim u_pause_dim(
    .menu    ( osd_shown  ),
    .dim75   ( btn_paused ),
    .rgb_in  ( rgb_game   ),
    .rgb_out ( rgb        )
);
wire signed [15:0] audio_out =
    (osd_shown | btn_paused) ? 16'sd0 : audio_game;

wire [31:0] dipsw;
wire [63:0] status;
wire [17:0] core_mod;
wire [15:0] joystick1, joystick2;
wire [ 3:0] but_start, but_coin;
wire        base_rst_req;

wire [25:0] base_ioctl_addr;
wire [ 7:0] base_ioctl_dout;
wire        base_ioctl_wr, base_ioctl_ram, base_ioctl_cart,
            base_ioctl_lock, base_ioctl_cheat, base_ioctl_rom;
wire        prog_rdy;

wire        game_reset;
wire        game_reset_raw;
wire        core_ioctl_download, core_ioctl_wr;
wire [24:0] core_ioctl_addr;
wire [ 7:0] core_ioctl_dout;
wire [15:0] core_ioctl_index;
wire [15:0] joy0, joy1;
wire [ 7:0] sw0, sw1, sw2;
wire [ 3:0] pcb;
wire        samesame_1p, zw_1p, hf_1p, dw_345, turbo_suspend_p1,
            turbo_suspend_p2;
wire        turbo_68k, swap_p1p2, scroll_debug, status19;
wire [ 1:0] opl2_volume;
wire [ 3:0] hs_offset, vs_offset, hs_width, vs_width;

wire [22:0] core_sdram_addr;
wire [31:0] core_sdram_data, sdram_q;
wire        core_sdram_we, core_sdram_req, sdram_ack, sdram_valid;

// prog_we must be a one-cycle PULSE on the rising edge of the SDRAM
// write request. download_req inside rom_controller is download_buffer's
// `valid`, a LEVEL held from the 4th byte of a word until the next byte
// write -- feeding that level to base as prog_we re-arms prog_wait after
// byte 0 of the next host word, so the serializer then waits for an ack
// that needs bytes 1-3 first: bytes are dropped, the stream shifts and
// the ROM lands in SDRAM corrupted (hardware 2026-12-24: red screen;
// cycle model of serializer+buffer: level = dropped bytes at every
// host/ack timing, edge pulse = exact stream).
reg  prog_we_d;
wire prog_we_pulse = core_sdram_we & core_sdram_req & ~prog_we_d;
always @(posedge clk_sys) prog_we_d <= core_sdram_we & core_sdram_req;

// Truxton Orientation (Syl, 2026-12-26): Flip Screen and
// Rotate screen merged into one menu list to free a slot for
// Weapon at the APF 16-setting maximum. One APF variable has
// one address, and Flip was a DIP bit while Rotate is status
// bit 2, so the merged list lives on the status word: bit 2
// rotate, bit 23 flip. On Truxton the flip half is fed back
// into both places the DIP bit used to reach -- the scaler
// rotation sense here and DSWA bit 1 towards the game
// (sw0_core below) -- so the four list choices reproduce the
// four old Flip/Rotate combinations exactly. Other games
// keep their separate Flip Screen DIP and Rotate screen
// entries; status bit 23 leaks 1 there and is gated off.
wire flip_eff = (pcb == 4'd4) ? status[23] : dipsw[1];

jtframe_pocket_base #(
    .SIGNED_SND ( 1'b1 ),
    .COLORW     ( 8    )
) u_base (
    .rst          ( ~pll_locked  ),
    .rst_req      ( base_rst_req ),
    .clk_74a      ( clk_74a      ),
    .clk_sys      ( clk_sys      ),
    .clk_rom      ( clk_sys      ),
    .clk48        ( clk_sys      ),
    .pxl_cen      ( pxl_cen      ),
    .pxl2_cen     ( pxl2_cen     ),
    .sdram_init   ( pll_locked   ),   // skeleton tie (Jalon 3: real init state)
    .osd_shown    ( osd_shown    ),   // Pocket menu open: pause + dim
    .core_mod     ( core_mod     ),
    .game_vol     (              ),
    .black_frame  ( 2'b00        ),
    // rotate[0] = vertical (MOD bit 0); rotate[1] = rotation sense,
    // jtframe semantics: Flip Screen DIP (DSWA bit 1) XOR MOD bit 2
    // (dipflip_xor). MOD 0x8005 sets the xor so the upright image is
    // not upside down (hardware 2026-12-24: sense 0 gave a 180-degree
    // flipped picture, Pocket held upside down to read the DIP screen).
    .rotate       ( {flip_eff ^ core_mod[2], core_mod[0]} ),
    .dipsw        ( dipsw        ),
    // prog_we: one-cycle pulse when a 4-byte download word completes
    // (see prog_we_pulse above). Neither the ROM-session level nor the
    // download_req level works: base's serializer holds prog_wait while
    // prog_we is high and then only advances a byte on prog_rdy
    // (sdram_ack), but the ack needs all 4 bytes first -- session level
    // deadlocked every word (stale Mirlo frame), request level dropped
    // bytes and shifted the stream (red screen), both 2026-12-24.
    // With the edge pulse, bytes 0-2 advance on the serializer timeout
    // and byte 3 triggers the SDRAM write + ack.
    .prog_we      ( prog_we_pulse ),
    .prog_rdy     ( prog_rdy     ),
    .spi_clk      ( spi_clk      ),
    .spi_dio      ( spi_dio      ),
    .spi_ss       ( spi_ss       ),
    .base_rgb     ( rgb          ),
    .game_r       ( rgb[23:16]   ),
    .game_g       ( rgb[15:8]    ),
    .game_b       ( rgb[7:0]     ),
    .base_LHBL    ( ~hbl         ),
    .base_LVBL    ( ~vbl         ),
    .base_hs      ( hsync        ),
    .base_vs      ( vsync        ),
    .scal_vid     ( scal_vid     ),
    .scal_clk     ( scal_clk     ),
    .scal_de      ( scal_de      ),
    .scal_skip    ( scal_skip    ),
    .scal_vs      ( scal_vs      ),
    .scal_hs      ( scal_hs      ),
    .status       ( status       ),
    .joystick1    ( joystick1    ),
    .joystick2    ( joystick2    ),
    .joystick3    (              ),
    .joystick4    (              ),
    .joyana_l1    (              ),
    .joyana_r1    (              ),
    .joyana_l2    (              ),
    .joyana_r2    (              ),
    .joyana_l3    (              ),
    .joyana_r3    (              ),
    .joyana_l4    (              ),
    .joyana_r4    (              ),
    .but_coin     ( but_coin     ),
    .but_start    ( but_start    ),
    .board_gfx    (              ),
    .board_plus   (              ),
    .board_minus  (              ),
    .mouse_dx     (              ),
    .mouse_dy     (              ),
    .mouse_f      (              ),
    .mouse_idx    (              ),
    .mouse_st     (              ),
    .snd_left     ( audio_out    ),
    .snd_right    ( audio_out    ),
    .snd_sample   ( 1'b0         ),   // unused inside jtframe_pocket_audio
    .audio_mclk   ( scal_audmclk ),
    .audio_dac    ( scal_auddac  ),
    .audio_lrck   ( scal_audlrck ),
    .bridge_1wire ( bridge_1wire ),
    // Line-frame buffer: not compiled in; inputs tied off
    .ln_we        ( 1'b0         ),
    .game_vrender ( 8'd0         ),
    .game_hdump   ( 9'd0         ),
    .ln_addr      ( 9'd0         ),
    .ln_data      ( 16'd0        ),
    .ln_done      ( 1'b0         ),
    .ln_hs        (              ),
    .ln_vs        (              ),
    .ln_lvbl      (              ),
    .ln_dout      (              ),
    .ln_pxl       (              ),
    .ln_v         (              ),
    .fb_keep      ( 1'b0         ),
    // PSRAM (driven by base's tied-off CRAM outputs without LF buffer)
    .cr_addr      ( cram0_a      ),
    .cr_adq       ( cram0_dq     ),
    .cr_advn      ( cram0_adv_n  ),
    .cr_cen       ( {cram0_ce1_n, cram0_ce0_n} ),
    .cr_clk       ( cram0_clk    ),
    .cr_cre       ( cram0_cre    ),
    .cr_dsn       ( {cram0_ub_n, cram0_lb_n} ),
    .cr_oen       ( cram0_oe_n   ),
    .cr_wen       ( cram0_we_n   ),
    .cr_wait      ( cram0_wait   ),
    // ROM load from SPI
    .ioctl_addr   ( base_ioctl_addr  ),
    .ioctl_dout   ( base_ioctl_dout  ),
    .ioctl_din    ( 8'd0             ),  // no upload path in v1
    .ioctl_wr     ( base_ioctl_wr    ),
    .ioctl_ram    ( base_ioctl_ram   ),
    .ioctl_lock   ( base_ioctl_lock  ),
    .ioctl_cheat  ( base_ioctl_cheat ),
    .ioctl_rom    ( base_ioctl_rom   ),
    .ioctl_cart   ( base_ioctl_cart  ),
    .st_addr      ( 8'd0             ),
    .debug_bus    ( 8'd0             ),
    .st_dout      (                  ),
    // Analogizer outputs: not used by this core
    .cart3_vid    (              ),
    .cart2_vid    (              ),
    .cart1_vid    (              ),
    .cart1_vdir   (              ),
    .cart2_vdir   (              ),
    .cart3_vdir   (              ),
    .yc_vid       (              ),
    .yc_en        (              ),
    .anv_en       (              ),
    .ps2_clk      (              ),
    .ps2_data     (              ),
    .snac_p1      ( 16'd0        ),
    .snac_p2      ( 16'd0        ),
    .snac_p3      ( 16'd0        ),
    .snac_p4      ( 16'd0        ),
    .snac_cfg     (              )
);

truxton_adapter u_adapter(
    .base_ioctl_addr  ( base_ioctl_addr  ),
    .base_ioctl_dout  ( base_ioctl_dout  ),
    .base_ioctl_wr    ( base_ioctl_wr    ),
    .base_ioctl_rom   ( base_ioctl_rom   ),
    .base_ioctl_ram   ( base_ioctl_ram   ),
    .base_ioctl_cart  ( base_ioctl_cart  ),
    .base_ioctl_lock  ( base_ioctl_lock  ),
    .base_ioctl_cheat ( base_ioctl_cheat ),
    .base_rst_req     ( base_rst_req     ),
    .dipsw            ( dipsw            ),
    .status           ( status           ),
    .core_mod         ( core_mod         ),
    .joystick1        ( joystick1        ),
    .joystick2        ( joystick2        ),
    .but_start        ( but_start        ),
    .but_coin         ( but_coin         ),
    .sdram_ack        ( sdram_ack        ),
    .prog_rdy         ( prog_rdy         ),
    .core_reset       ( game_reset_raw   ),
    .core_ioctl_download ( core_ioctl_download ),
    .core_ioctl_wr    ( core_ioctl_wr    ),
    .core_ioctl_addr  ( core_ioctl_addr  ),
    .core_ioctl_dout  ( core_ioctl_dout  ),
    .core_ioctl_index ( core_ioctl_index ),
    .joy0             ( joy0             ),
    .joy1             ( joy1             ),
    .sw0              ( sw0              ),
    .sw1              ( sw1              ),
    .sw2              ( sw2              ),
    .pcb              ( pcb              ),
    .samesame_1p      ( samesame_1p      ),
    .zw_1p            ( zw_1p            ),
    .hf_1p            ( hf_1p            ),
    .dw_345           ( dw_345           ),
    .turbo_68k        ( turbo_68k        ),
    .opl2_volume      ( opl2_volume      ),
    .swap_p1p2        ( swap_p1p2        ),
    .scroll_debug     ( scroll_debug     ),
    .status19         ( status19         ),
    .hs_offset        ( hs_offset        ),
    .vs_offset        ( vs_offset        ),
    .hs_width         ( hs_width         ),
    .vs_width         ( vs_width         )
);

// Stretched reset (truxton_reset): the DIP-change reset pulse
// from jtframe is about two clk_sys cycles, shorter than the gap
// between clk_10M CPU enables, so it can reset part of the
// machine and be missed by the CPU (hardware 2026-12-25: Lives
// change with Start Stage 2 crashed instead of rebooting).
// Stretching to 8192 cycles makes it atomic. Start Stage / Loop
// changes (status[18:14], Truxton pcb 4, Zero Wing pcb 0,
// Hellfire pcb 3 and Out Zone pcb 2) trigger the same
// stretched reset, since free status bits never reset via
// PocketOS and changing Stage alone appeared to do nothing.
// Fire Shark (pcb 5, Syl, 2026-12-26) has ten stages, one
// more than the 3-bit field holds, so its stage bit 3 rides
// free status bit 24 and joins the watched field as bit 5;
// it is gated with pcb == 5 (Demon's World pcb 8 likewise,
// ten stages, Syl 2026-12-26) so the leaked 1 on games whose
// presets do not cover bit 24 (every other game) can never
// trigger a reset or an auto-start there. Changing Stage
// 1 -> 9 changes only that bit, and it must still reboot.
wire [5:0] stage_loop_watch = { (pcb == 4'd5 || pcb == 4'd8) & status[24],
                                status[18:14] };
truxton_reset u_reset(
    .clk        ( clk_sys        ),
    .req        ( game_reset_raw ),
    .stage_loop ( stage_loop_watch ),
    .stage_en   ( pcb == 4'd4 || pcb == 4'd0 || pcb == 4'd3 ||
                  pcb == 4'd2 || pcb == 4'd5 || pcb == 4'd6 ||
                  pcb == 4'd8 ),
    .reset      ( game_reset     )
);

// Button pause on R (Syl, 2026-12-26), every game and
// alternative. Pause is a declared input (pad_trig_r) after
// Coin/Start: id 4 in the two-button games, id 5 in Vimana
// and Demon's World (Rapid Shot on X takes id 2 there), so
// the button map routes R to joystick bit 8 or 9
// respectively (0xF5FF01 / 0x5FF201 in pocket/package.py).
// Either pad pauses (handheld, docked pad 2); R itself never
// reaches the game (joy0/joy1 carry buttons in bits 7:4
// only). A saved remap covering the older ids leaves the new
// Pause id on its R default. Menu-open presses are ignored
// and a reset clears the pause (toaplan_pause), so a
// settings-change reboot from the menu boots running.
wire pause_btn = (pcb == 4'd6 || pcb == 4'd8) ?
    (joystick1[9] | joystick2[9]) :
    (joystick1[8] | joystick2[8]);
toaplan_pause u_pause(
    .clk       ( clk_sys    ),
    .rst       ( game_reset ),
    .osd_shown ( osd_shown  ),
    .btn       ( pause_btn  ),
    .paused    ( btn_paused )
);

// Turbo Shot (Syl, 2026-12-24): status bit 13, a free bit of the
// status word (0xfb000000, like Rotate screen on bit 2) so toggling
// it does not reset the core the way a DIP-word change would.
// While On, a held Shot (joystick bit 4, button B) is pulsed one
// video frame in five (~11.5 Hz at Truxton's ~57.6 Hz frame rate,
// truxton_turbo) instead of being held steady; Bomb (bit 5) is
// never pulsed. One generator per player, so handheld and docked
// pad 2 are both covered. Held is gated with the Pocket-menu pause
// so the pulse train restarts cleanly on menu close.
//
// Smart suspension (Syl, 2026-12-25): Fire Shark's red
// flamethrower needs Shot held steady to reach full length,
// and Truxton's blue homing weapon is destroyed by releasing
// Shot, so while a player has either equipped
// (turbo_suspend_p1/p2 from the work-RAM snoops in
// toaplan_v1, always 0 on other games) that player's Shot
// passes through unpulsed, like the Mega Drive port's rapid-
// fire suppression on Fire Shark. The other weapons keep the
// pulse train, and it resumes on the first frame tick after
// switching away. The menu label is "Turbo Shot (smart)" on
// Fire Shark and Truxton.
// Rally Bike (pcb 7) has no Shot: button 0 is Accelerator,
// never pulse it. Demon's World (pcb 8) has no Turbo Shot setting (Syl,
// 2026-12-25): its PCB Rapid Shot button covers it, and the
// uncovered status bit leaks 1, so gate it off here. Vimana
// (pcb 6) has no Turbo Shot setting either (Syl, 2026-12-25):
// Shot B is tap for the twin shot, hold to charge, so pulsing
// a held B would break the charge; rapid fire is a separate
// Rapid Shot button on X below.
wire turbo_en = status[13] & (pcb != 4'd8) & (pcb != 4'd7)
              & (pcb != 4'd6);
wire turbo_en_a = turbo_en & ~turbo_suspend_p1;
wire turbo_en_b = turbo_en & ~turbo_suspend_p2;
reg  vbl_z;
wire frame_tick = vbl & ~vbl_z;
always @(posedge clk_sys) vbl_z <= game_reset ? 1'b0 : vbl;

// The gate pulses joystick bit 4 (Shot) only; bit 5 (Bomb,
// Shot Direction, Shield) and every other bit pass through
// untouched (Syl, 2026-12-25; sim/tb_turbo_gate.v).
// Vimana Rapid Shot on X (joystick bit 6, button map
// 0xFFF201): while X is held, Shot (bit 4) gets the same
// one-frame-in-five pulse train; B itself passes through
// untouched, so tap and charge keep working, and holding B
// and X together simply ORs the two. Bit 6 is cleared towards
// the game (Vimana has no third arcade button to feed).
wire vimana_rapid_a, vimana_rapid_b;
truxton_turbo u_vimana_rapid_a(
    .clk        ( clk_sys    ),
    .rst        ( game_reset ),
    .frame_tick ( frame_tick ),
    .held       ( (pcb == 4'd6) & joy0[6] & ~osd_shown & ~btn_paused ),
    .active     ( vimana_rapid_a )
);
truxton_turbo u_vimana_rapid_b(
    .clk        ( clk_sys    ),
    .rst        ( game_reset ),
    .frame_tick ( frame_tick ),
    .held       ( (pcb == 4'd6) & joy1[6] & ~osd_shown & ~btn_paused ),
    .active     ( vimana_rapid_b )
);
wire [15:0] joy0_src = (pcb == 4'd6) ?
    { joy0[15:7], 1'b0, joy0[5], joy0[4] | vimana_rapid_a,
      joy0[3:0] } : joy0;
wire [15:0] joy1_src = (pcb == 4'd6) ?
    { joy1[15:7], 1'b0, joy1[5], joy1[4] | vimana_rapid_b,
      joy1[3:0] } : joy1;

wire [15:0] joy0_core, joy1_core;
truxton_turbo_gate u_turbo_a(
    .clk        ( clk_sys    ),
    .rst        ( game_reset ),
    .frame_tick ( frame_tick ),
    .en         ( turbo_en_a ),
    .osd_shown  ( osd_shown | btn_paused ),
    .joy_in     ( joy0_src   ),
    .joy_out    ( joy0_core  )
);
truxton_turbo_gate u_turbo_b(
    .clk        ( clk_sys    ),
    .rst        ( game_reset ),
    .frame_tick ( frame_tick ),
    .en         ( turbo_en_b ),
    .osd_shown  ( osd_shown | btn_paused ),
    .joy_in     ( joy1_src   ),
    .joy_out    ( joy1_core  )
);

// Start Stage / Loop auto-start (Syl, 2026-12-25): changing
// Stage/Loop reboots the game, and the reboot used to mean the
// timed boot warning, the title screen, then coin+start by
// hand. truxton_autostart injects Down (skips the warning, the
// program polls the input mirrors in its wait loops), then
// Coin A and repeated Start 1P pulses until a real game is
// running (truxton_in_game from the core, demo excluded), so a
// Stage change lands directly in the chosen stage. Only a
// Stage/Loop change triggers it -- cold boot and DIP-change
// reboots keep the original warning/title -- and never with
// the Service Mode (dipsw bit 2) or, on Truxton, DIP Display
// (bit 14) DIP on, so injection cannot navigate the service
// menu. Zero Wing (pcb 0, Syl 2026-12-26) shares the field,
// the reset and this sequence; its bit 14 is Invincibility,
// not DIP Display, so it does not gate the injection, and
// zerowing_in_game (demo excluded) ends the sequence.
// Hellfire (pcb 3, Syl 2026-12-26) likewise; its bit 14 is
// Invincibility too, and hellfire_in_game ends the sequence.
// Out Zone (pcb 2, Syl 2026-12-26) likewise, outzone_in_game
// ends the sequence. Fire Shark (pcb 5, Syl 2026-12-26)
// likewise, fireshark_in_game ends the sequence; its
// Service Mode DIP is bit 2 like the others, and the watched
// field includes its stage bit 3 (status bit 24, gated
// above) so Stage 9/10 changes auto-start too.
// Button pause freezes the sequence exactly like the menu
// (osd_shown | btn_paused below): count held, injection off,
// so pausing mid-autostart resumes the sequence where it
// stopped instead of spraying coin/start into a frozen CPU.
wire truxton_in_game, zerowing_in_game, hellfire_in_game,
     outzone_in_game, fireshark_in_game, vimana_in_game,
     demonsworld_in_game;
wire [15:0] autostart_inject;
truxton_autostart u_autostart(
    .clk        ( clk_sys         ),
    .rst        ( game_reset      ),
    .pcb_en     ( pcb == 4'd4 || pcb == 4'd0 || pcb == 4'd3 ||
                  pcb == 4'd2 || pcb == 4'd5 || pcb == 4'd6 ||
                  pcb == 4'd8 ),
    .en         ( !dipsw[2] && (pcb != 4'd4 || !dipsw[14]) ),
    .stage_loop ( stage_loop_watch ),
    .frame_tick ( frame_tick      ),
    .osd_shown  ( osd_shown | btn_paused ),
    .in_game    ( truxton_in_game | zerowing_in_game |
                  hellfire_in_game | outzone_in_game |
                  fireshark_in_game | vimana_in_game |
                  demonsworld_in_game ),
    .inject     ( autostart_inject )
);
wire [15:0] joy0_final = joy0_core | autostart_inject;

// DSWA towards the game, with Truxton's Flip Screen bit
// driven by the merged Orientation list (see flip_eff).
wire [7:0] sw0_core = {sw0[7:2], flip_eff, sw0[0]};

toaplan_v1 u_core(
    .clk_sys        ( clk_sys        ),
    .reset          ( game_reset     ),
    .pause_request  ( osd_shown | btn_paused ),
    // Start Stage / Start Loop: free status bits 16:14
    // (stage-1 low bits) and 18:17 (loop-1), non-persistent
    // menu lists; Fire Shark's ten stages put stage bit 3 on
    // status bit 24, gated to pcb 5 like the watch field
    // above. Changing them reboots via truxton_reset (Syl,
    // 2026-12-25: Stage alone must not appear to do nothing).
    .start_stage    ( { (pcb == 4'd5 || pcb == 4'd8) & status[24],
                        status[16:14] } ),
    .start_loop     ( status[18:17]  ),
    // Zero Wing Disable Red Flash: persistent status bit 19,
    // right after the Truxton Stage/Loop field; toggling it
    // does not reboot (free status bit, like Turbo Shot).
    .disable_red_flash ( status[19]  ),
    .zw_1p          ( zw_1p          ),
    .hf_1p          ( hf_1p          ),
    .zerowing_in_game ( zerowing_in_game ),
    .hellfire_in_game ( hellfire_in_game ),
    .outzone_in_game ( outzone_in_game ),
    .fireshark_in_game ( fireshark_in_game ),
    .vimana_in_game    ( vimana_in_game    ),
    .dw_345            ( dw_345            ),
    .demonsworld_in_game ( demonsworld_in_game ),
    // Truxton Invincibility: persistent status bit 20, right
    // after Disable Red Flash; toggling it does not reboot
    // (free status bit, like Turbo Shot) and it only forces
    // Test Mode in a real game, never at boot and never in
    // the attract demo (truxton_invincible).
    .truxton_invincible ( status[20] ),
    .truxton_in_game    ( truxton_in_game ),
    // Truxton Weapon: non-persistent status bits 22:21,
    // right after Invincibility; changing it does not reboot
    // (free status bits) -- that is the point, it switches
    // the weapon live like a capsule pickup and reapplies
    // at each respawn (truxton_weapon).
    .truxton_weapon     ( status[22:21] ),
    .fs_1p          ( samesame_1p    ),
    .turbo_suspend_p1 ( turbo_suspend_p1 ),
    .turbo_suspend_p2 ( turbo_suspend_p2 ),
    .ioctl_download ( core_ioctl_download ),
    .ioctl_wr       ( core_ioctl_wr  ),
    .ioctl_addr     ( core_ioctl_addr ),
    .ioctl_dout     ( core_ioctl_dout ),
    .ioctl_index    ( core_ioctl_index ),
    .joy0           ( joy0_final     ),
    .joy1           ( joy1_core      ),
    .sw0            ( sw0_core       ),
    .sw1            ( sw1            ),
    .sw2            ( sw2            ),
    .pcb            ( pcb            ),
    .turbo_68k      ( turbo_68k      ),
    .opl2_volume    ( opl2_volume    ),
    .swap_p1p2      ( swap_p1p2      ),
    .scroll_debug   ( scroll_debug   ),
    .status19       ( status19       ),
    .hs_offset      ( hs_offset      ),
    .vs_offset      ( vs_offset      ),
    .hs_width       ( hs_width       ),
    .vs_width       ( vs_width       ),
    .rgb            ( rgb_game       ),
    .hbl            ( hbl            ),
    .vbl            ( vbl            ),
    .hsync          ( hsync          ),
    .vsync          ( vsync          ),
    .pxl_cen        ( pxl_cen        ),
    .pxl2_cen       ( pxl2_cen       ),
    .audio_out      ( audio_game     ),
    .sdram_addr     ( core_sdram_addr ),
    .sdram_data     ( core_sdram_data ),
    .sdram_we       ( core_sdram_we  ),
    .sdram_req      ( core_sdram_req ),
    .sdram_ack      ( sdram_ack      ),
    .sdram_valid    ( sdram_valid    ),
    .sdram_q        ( sdram_q        )
);

// Original Toaplan SDRAM controller (VHDL), original MiSTer geometry
// at this jalon (COL=9 default): only the fit matters here.
sdram #(.CLK_FREQ(70.0)) u_sdram(
    .reset     ( ~pll_locked    ),
    .clk       ( clk_sys        ),
    .addr      ( core_sdram_addr ),
    .data      ( core_sdram_data ),
    .we        ( core_sdram_we  ),
    .req       ( core_sdram_req ),
    .ack       ( sdram_ack      ),
    .valid     ( sdram_valid    ),
    .q         ( sdram_q        ),
    .sdram_a   ( dram_a         ),
    .sdram_ba  ( dram_ba        ),
    .sdram_dq  ( dram_dq        ),
    .sdram_cke ( dram_cke       ),
    .sdram_cs_n(                ),   // no CS pin on Pocket (pocket.qsf)
    .sdram_ras_n( dram_ras_n    ),
    .sdram_cas_n( dram_cas_n    ),
    .sdram_we_n ( dram_we_n     ),
    .sdram_dqml ( dram_dqm[0]   ),
    .sdram_dqmh ( dram_dqm[1]   )
);

// ---------------------------------------------------------------------
// Unused Pocket ports (same tie-offs as jtframe_pocket_top where it
// leaves blocks unused; the cartridge/analogizer path is not used by
// this core -- jtframe_pocket_base's analog video outputs are left
// unconnected above).
// ---------------------------------------------------------------------
assign port_ir_tx              = 1'b0;
assign port_ir_rx_disable      = 1'b1;
assign cart_tran_bank3         = 8'hzz;
assign cart_tran_bank3_dir     = 1'b0;
assign cart_tran_bank2         = 8'hzz;
assign cart_tran_bank2_dir     = 1'b0;
assign cart_tran_bank1         = 8'hzz;
assign cart_tran_bank1_dir     = 1'b0;
assign cart_tran_bank0         = 4'hz;
assign cart_tran_bank0_dir     = 1'b0;
assign cart_tran_pin30         = 1'bz;
assign cart_tran_pin30_dir     = 1'b0;
assign cart_pin30_pwroff_reset = 1'b0;
assign cart_tran_pin31         = 1'bz;
assign cart_tran_pin31_dir     = 1'b0;
assign port_tran_so            = 1'bz;
assign port_tran_so_dir        = 1'b0;
assign port_tran_si            = 1'bz;
assign port_tran_si_dir        = 1'b0;
assign port_tran_sck           = 1'bz;
assign port_tran_sck_dir       = 1'b0;
assign port_tran_sd            = 1'bz;
assign port_tran_sd_dir        = 1'b0;
assign cram1_a                 = 6'd0;
assign cram1_dq                = 16'd0;
assign cram1_clk               = 1'b0;
assign cram1_adv_n             = 1'b1;
assign cram1_cre               = 1'b0;
assign cram1_ce0_n             = 1'b1;
assign cram1_ce1_n             = 1'b1;
assign cram1_oe_n              = 1'b1;
assign cram1_we_n              = 1'b1;
assign cram1_ub_n              = 1'b1;
assign cram1_lb_n              = 1'b1;
assign sram_a                  = 17'd0;
assign sram_oe_n               = 1'b1;
assign sram_we_n               = 1'b1;
assign sram_ub_n               = 1'b1;
assign sram_lb_n               = 1'b1;
assign dbg_tx                  = 1'b0;
assign aux_scl                 = 1'b0;
assign user1                   = 1'bz;
assign vpll_feed               = 1'bz;
assign bist                    = 1'bz;

endmodule
