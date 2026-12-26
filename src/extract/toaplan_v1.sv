//============================================================================
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//
//============================================================================


`default_nettype none

//============================================================================
// toaplan_v1 -- Toaplan V1 game logic (Truxton / Tatsujin, PCB ID 4),
// mechanically extracted from the MiSTer core `emu` (zerowing) by
// Erin Olafson (va7deo), GPLv3. Extraction rules and the parity bench
// that validates them: see SIM.md at the repo root. Functional
// deviations from the original: the companion opl2_pkg.sv copy
// (INSTANTIATE_SAMPLE_DAC_CDC 1->0), the OPL2 gain stage in the
// clk_sys domain (registered single-channel gain, sample registered
// on sample_valid), and Pocket-menu pause (pause_request freezes the
// 68k/Z80 clock-enable generators; video timing keeps running so the
// scaler stays fed while the top level shows black).
//============================================================================
module toaplan_v1
(
    input  wire        clk_sys,
    input  wire        reset,
    input  wire        pause_request, // Pocket menu open: freeze CPUs
    // Start Stage / Start Loop (Syl, 2026-12-25/26): stage
    // 0-9 = Stage 1-10 (Truxton 1-5, Zero Wing 1-8, Hellfire
    // 1-6, Out Zone 1-7, Fire Shark 1-10), loop 0-2 = Loop
    // 1-3, from free status bits (stage low bits 16:14, loop
    // 18:17, Fire Shark stage bit 3 on bit 24, gated to pcb 5
    // in the top level); the top level reboots on a change
    // (truxton_reset) and auto-starts. See the substitution
    // block at the main RAM below.
    input  wire [3:0]  start_stage,
    input  wire [1:0]  start_loop,
    // Zero Wing Disable Red Flash (Syl, 2026-12-25): persistent
    // status bit 19; only pcb 0 uses it. See zerowing_flash.v.
    input  wire        disable_red_flash,
    // Zero Wing Start Stage / Start Loop (Syl, 2026-12-26):
    // same free status bits as Truxton (stage 0-7 = Stage
    // 1-8, loop 0-2 = Loop 1-3); zw_1p (MOD bit 3) selects
    // the 1P set's RAM layout. zerowing_in_game reports a
    // real game (demo excluded) for the auto-start. See
    // zerowing_stage.v.
    input  wire        zw_1p,
    output wire        zerowing_in_game,
    // Hellfire Start Stage / Start Loop (Syl, 2026-12-26):
    // same free status bits (stage 0-5 = Stage 1-6, loop
    // 0-2 = Loop 1-3); hf_1p (MOD bit 3) selects the 1P
    // set's RAM layout; hellfire_in_game reports a real game
    // (demo excluded) for the auto-start. See
    // hellfire_stage.v.
    input  wire        hf_1p,
    output wire        hellfire_in_game,
    // Out Zone Start Stage / Start Loop (Syl, 2026-12-26):
    // same free status bits (stage 0-6 = Stage 1-7, loop
    // 0-2 = Loop 1-3); outzone_in_game reports a real game
    // (demo excluded) for the auto-start. See
    // outzone_stage.v.
    output wire        outzone_in_game,
    // Fire Shark Start Stage / Start Loop (Syl, 2026-12-26):
    // ten stages, so stage is four bits (see start_stage
    // above); fs_1p (MOD bit 3) selects the Same! 1P RAM
    // layout; fireshark_in_game reports a real game (demo
    // excluded) for the auto-start. See fireshark_stage.v.
    output wire        fireshark_in_game,
    // Vimana Start Stage / Start Loop (Syl, 2026-12-26):
    // six stages in the shared field; vimana_in_game
    // reports a real game (demo excluded) for the
    // auto-start. See vimana_stage.v.
    output wire        vimana_in_game,
    // Demon's World Start Stage (Syl, 2026-12-26): ten
    // stages, stage bit 3 on status bit 24 like Fire
    // Shark; dw_345 (MOD bit 3) selects the Sets 3-5
    // handler stores; no Start Loop (no loop word or rank
    // progression in the program). See
    // demonsworld_stage.v.
    input  wire        dw_345,
    output wire        demonsworld_in_game,
    // Truxton Invincibility (Syl, 2026-12-25): persistent status
    // bit 20; only pcb 4 uses it. Forces the Test Mode switch
    // (DSWA bit 2) in a real game only, never at boot and never
    // in the attract demo (which shares the in-game state).
    // truxton_in_game reports that real-game state to the top
    // level for the Start Stage auto-start. See
    // truxton_invincible.v.
    input  wire        truxton_invincible,
    output wire        truxton_in_game,
    // Truxton Weapon (Syl, 2026-12-26): non-persistent status
    // bits 22:21 (0 Original, 1 Red, 2 Green, 3 Blue); only
    // pcb 4 uses it. Live switch writes the pending-weapon
    // word like a capsule pickup, and each life's template
    // copy is substituted so respawn/continue/alternating
    // turns start with the chosen weapon. See
    // truxton_weapon.v.
    input  wire [1:0]  truxton_weapon,
    // Smart Turbo Shot (Syl, 2026-12-25): fs_1p flags the
    // Same! Same! Same! 1P set (MOD bit 3, player struct at a
    // different RAM address); turbo_suspend_p1/p2 report a
    // weapon that needs Shot held steady -- Fire Shark's red
    // flamethrower per player, Truxton's blue homing weapon
    // (single alternating player object, so it gates both) --
    // snooped from work RAM (fireshark_red / truxton_blue,
    // hdl/truxton_turbo.v), so the top level can suspend the
    // turbo pulse train while it is equipped. Both outputs
    // are 0 on every other pcb.
    input  wire        fs_1p,
    output wire        turbo_suspend_p1,
    output wire        turbo_suspend_p2,

    // Download interface (regenerated ioctl, byte-wide)
    input  wire        ioctl_download,
    input  wire        ioctl_wr,
    input  wire [24:0] ioctl_addr,
    input  wire [7:0]  ioctl_dout,
    input  wire [15:0] ioctl_index,

    // Player inputs (MiSTer joystick bit layout)
    input  wire [15:0] joy0,
    input  wire [15:0] joy1,

    // DIP switches (were ioctl index 254) and board select (index 1)
    input  wire [7:0]  sw0,
    input  wire [7:0]  sw1,
    input  wire [7:0]  sw2,
    input  wire [3:0]  pcb,

    // Reduced status inputs (individual status[] bits in the original)
    input  wire        turbo_68k,     // status[15]
    input  wire [1:0]  opl2_volume,   // status[44:43]
    input  wire        swap_p1p2,     // status[38]
    input  wire        scroll_debug,  // status[32]
    input  wire        status19,      // status[19] (refresh_mod source)
    input  wire [3:0]  hs_offset,     // status[27:24]
    input  wire [3:0]  vs_offset,     // status[31:28]
    input  wire [3:0]  hs_width,      // status[59:56]
    input  wire [3:0]  vs_width,      // status[63:60]

    // Native video out (pre-pause, pre-scaler)
    output reg  [23:0] rgb,
    output wire        hbl,
    output wire        vbl,
    output wire        hsync,
    output wire        vsync,

    // Observation outputs (Jalon 2): the internal pixel enables, exposed
    // unchanged for jtframe_pocket_video. No logic added or modified --
    // these ports are wired straight to the existing clk_7M / clk_14M
    // nets (see the assigns next to their declaration below).
    output wire        pxl_cen,       // = clk_7M  (pixel enable)
    output wire        pxl2_cen,      // = clk_14M (2x pixel enable)

    // Final audio sample after OPL2 gain, clk_sys domain
    output reg signed [15:0] audio_out,

    // SDRAM controller interface (the controller itself stays outside
    // this module -- Mission 3 section 7.1 schema)
    output wire [22:0] sdram_addr,
    output wire [31:0] sdram_data,
    output wire        sdram_we,
    output wire        sdram_req,
    input  wire        sdram_ack,
    input  wire        sdram_valid,
    input  wire [31:0] sdram_q
);

reg        refresh_mod;
reg        new_vmode;

always @(posedge clk_sys) begin
    if (refresh_mod != status19) begin
        refresh_mod <= status19;
        new_vmode <= ~new_vmode;
    end
end

wire        tile_priority_type;
wire [15:0] scroll_y_offset;

localparam pcb_zero_wing     = 0;
localparam pcb_out_zone_conv = 1;
localparam pcb_out_zone      = 2;
localparam pcb_hellfire      = 3;
localparam pcb_truxton       = 4;
localparam pcb_fire_shark    = 5;
localparam pcb_vimana        = 6;
localparam pcb_rally_bike    = 7;
localparam pcb_demons_world  = 8;

wire dw8 = (pcb == pcb_demons_world);
wire is_rally = (pcb == pcb_rally_bike);
wire [15:0] rb_sprite_ram_dout; // Rally Bike mapped sprite RAM
wire [15:0] rb_attr_dout;
wire [15:0] rb_buf_attr_dout;


//<buttons names="Fire,Jump,Start,Coin,Pause" default="A,B,R,L,Start" />
// Inputs tied to z80_din
reg [7:0] p1;
reg [7:0] p2;
reg [7:0] z80_dswa;
reg [7:0] z80_dswb;
// Truxton Invincibility force (truxton_invincible, instantiated
// at the main RAM below where the state-word snoop signals are).
wire invincible_force;
reg [7:0] z80_tjump;
reg [7:0] system;

always @ ( posedge clk_sys ) begin
    p1        <= { 1'b0, p1_buttons[2:0], p1_right, p1_left, p1_down, p1_up };
    p2        <= { 1'b0, p2_buttons[2:0], p2_right, p2_left, p2_down, p2_up };
    z80_tjump <= sw2;

    if ( pcb == 0 || pcb == 1 || pcb == 2 || pcb == 3 && scroll_debug == 1 ) begin
        // zerowing, hellfire, outzone, outzone conversion debug options
        z80_dswa  <= { sw0[7:3], sw0[2] | invincible_force, sw0[1:0] };
        z80_dswb  <= { sw1[7], sw1[6] | scroll_debug, sw1[5:0] };
        system    <= { vbl, start2 | p1_buttons[3], start1 | p1_buttons[3], coin_b, coin_a, service, key_tilt, key_service };
    end else if ( pcb == 4 && scroll_debug == 1 ) begin
        // truxton debug options
        z80_dswa  <= { sw0[7:3], sw0[2] | scroll_debug | invincible_force, sw0[1:0] };
        z80_dswb  <= sw1;
        system    <= { vbl, start2, start1, coin_b, coin_a, service, key_tilt, key_service };
    end else begin
        // default
        z80_dswa  <= { sw0[7:3], sw0[2] | invincible_force, sw0[1:0] };
        z80_dswb  <= sw1;
        system    <= { vbl, start2, start1, coin_b, coin_a, service, key_tilt, key_service };
    end
end

reg        p1_swap;

reg        p1_right;
reg        p1_left;
reg        p1_down;
reg        p1_up;
reg [3:0]  p1_buttons;

reg        p2_right;
reg        p2_left;
reg        p2_down;
reg        p2_up;
reg [3:0]  p2_buttons;

reg start1;
reg start2;
reg coin_a;
reg coin_b;
reg b_pause;
reg service;

always @ * begin
    p1_swap <= swap_p1p2;

        if ( swap_p1p2 == 0 ) begin
        p1_right   <= joy0[0]   | key_p1_right;
        p1_left    <= joy0[1]   | key_p1_left;
        p1_down    <= joy0[2]   | key_p1_down;
        p1_up      <= joy0[3]   | key_p1_up;
        p1_buttons <= joy0[7:4] | {key_p1_c, key_p1_b, key_p1_a};

        p2_right   <= joy1[0]   | key_p2_right;
        p2_left    <= joy1[1]   | key_p2_left;
        p2_down    <= joy1[2]   | key_p2_down;
        p2_up      <= joy1[3]   | key_p2_up;
        p2_buttons <= joy1[7:4] | {key_p2_c, key_p2_b, key_p2_a};
    end else begin
        p2_right   <= joy0[0]   | key_p1_right;
        p2_left    <= joy0[1]   | key_p1_left;
        p2_down    <= joy0[2]   | key_p1_down;
        p2_up      <= joy0[3]   | key_p1_up;
        p2_buttons <= joy0[7:4] | {key_p1_c, key_p1_b, key_p1_a};

        p1_right   <= joy1[0]   | key_p2_right;
        p1_left    <= joy1[1]   | key_p2_left;
        p1_down    <= joy1[2]   | key_p2_down;
        p1_up      <= joy1[3]   | key_p2_up;
        p1_buttons <= joy1[7:4] | {key_p2_c, key_p2_b, key_p2_a};
    end
end

always @ * begin
        start1    <= joy0[8]  | joy1[8]  | key_start_1p;
        start2    <= joy0[9]  | joy1[9]  | key_start_2p;

        coin_a    <= joy0[10] | joy1[10] | key_coin_a;
        coin_b    <= joy0[11] | joy1[11] | key_coin_b;

        b_pause   <= joy0[12] | key_pause;
        service   <= key_test;
end

// Keyboard handler removed (extraction): in the reference bench the
// PS/2 input is permanently idle, so every key_* signal was permanently
// 0; they are tied to 0 here. (key_reset's only use was the reset
// composition, which is external to this module.)
wire key_start_1p = 1'b0, key_start_2p = 1'b0, key_coin_a = 1'b0, key_coin_b = 1'b0;
wire key_tilt = 1'b0, key_test = 1'b0, key_service = 1'b0, key_pause = 1'b0;
wire key_p1_up = 1'b0, key_p1_left = 1'b0, key_p1_down = 1'b0, key_p1_right = 1'b0,
     key_p1_a = 1'b0, key_p1_b = 1'b0, key_p1_c = 1'b0;
wire key_p2_up = 1'b0, key_p2_left = 1'b0, key_p2_down = 1'b0, key_p2_right = 1'b0,
     key_p2_a = 1'b0, key_p2_b = 1'b0, key_p2_c = 1'b0;

reg  clk_3_5M, clk_7M, clk_10M, clk_14M, clk_14M_N;

// Observation outputs (Jalon 2): direct taps on the existing enable nets.
assign pxl_cen  = clk_7M;
assign pxl2_cen = clk_14M;

localparam  CLKSYS=70;

reg [5:0] clk14_count;
reg [5:0] clk10_count;
reg [5:0] clk7_count;
reg [5:0] clk_3_5_count;

// Pocket-menu pause (Syl's standing rule for his cores: pause while
// the Pocket menu is open, plain black background, resume on close).
// The original MiSTer pause module only froze the counters below,
// which can leave clk_10M/clk_3_5M stuck high; here the enables are
// also forced low and the counters held, so the 68k clock input and
// the Z80 CEN phases both stop cleanly and resume in phase. Video
// enables (clk_7M/clk_14M) keep running: the scaler must stay fed
// while the menu is open, and the top level gates RGB to black and
// mutes audio. Pause is released during reset so a DIP-change reset
// issued from the menu still boots the game logic.
wire pause_cpu = pause_request & ~reset;

always @ (posedge clk_sys ) begin
    if ( pause_cpu ) begin
        clk_10M  <= 0;
        clk_3_5M <= 0;
    end else begin
        clk_10M <= 0;
        if ( turbo_68k == 0 ) begin
            // standard speed 20MHz = 10MHz 68k
            case (clk10_count)
                1: clk_10M <= 1;
                3: clk_10M <= 1;
            endcase
            if ( clk10_count == 6 ) begin
                clk10_count <= 0;
            end else begin
                clk10_count <= clk10_count + 1;
            end
        end else begin
            // standard speed 35MHz = 17.5MHz 68k
            case (clk10_count)
                1: clk_10M <= 1;
            endcase
            if ( clk10_count == 1 ) begin
                clk10_count <= 0;
            end else begin
                clk10_count <= clk10_count + 1;
            end
        end
        clk_3_5M <= ( clk_3_5_count == 0);
        if ( clk_3_5_count == 19 ) begin
            clk_3_5_count <= 0;
        end else begin
            clk_3_5_count <= clk_3_5_count + 1;
        end
    end
    clk_7M <= ( clk7_count == 0);
    if ( clk7_count == 9 ) begin
        clk7_count <= 0;
    end else begin
        clk7_count <= clk7_count + 1;
    end
    clk_14M <= ( clk14_count == 0);
    clk_14M_N <= ( clk14_count == 2);
    if ( clk14_count == 4 ) begin
        clk14_count <= 0;
    end else begin
        clk14_count <= clk14_count + 1;
    end
end

//////////////////////////////////////////////////////////////////
wire [8:0] hc;
wire [8:0] vc;

reg hbl_delay, vbl_delay;

always @ ( posedge clk_7M ) begin
    hbl_delay <= hbl;
    vbl_delay <= vbl;
end

video_timing video_timing (
    .clk(clk_7M),
    .reset(reset),
    .crtc0(crtc[0]),
    .crtc1(crtc[1]),
    .crtc2(crtc[2]),
    .crtc3(crtc[3]),
    .hs_offset(hs_offset),
    .vs_offset(vs_offset),
    .hs_width(hs_width),
    .vs_width(vs_width),
    .refresh_mod(refresh_mod),
    .hc(hc),
    .vc(vc),
    .hbl_delay(hbl),
    .vbl(vbl),
    .hsync(hsync),
    .vsync(vsync)
);

// The original MiSTer pause module (user-button toggle, dim after
// 10 s) is not reintroduced: Pocket-menu pause is the level-sensitive
// pause_cpu above, driven by pause_request from the top level.

/*
    Phase Accumulator Increments (Fractional Size 32, look up size 8 bit, total 40 bits)
    Increment Calculation - (Output Clock * 2 ^ Word Size) / Reference Clock
    Example
    NTSC = 3.579545
    PAL =  4.43361875
    W = 40 ( 32 bit fraction, 8 bit look up reference)
    Ref CLK = 42.954544 (This could us any clock)
    NTSC_Inc = 3.579545333 * 2 ^ 40 / 96 = 40997413706
*/

wire [9:0] sprite_adj_x = 0;
wire [9:0] sprite_adj_y = 0;
wire bcu_flip_cs;
wire fcu_flip_cs;

reg [1:0] adj_layer;
reg [15:0] scroll_adj_x [3:0];
reg [15:0] scroll_adj_y [3:0];
reg layer_en [3:0];

reg ce_pix;

reg tile_flip;
reg sprite_flip;

//assign vc = vcx - vs_offset;

// ===============================================================
// 68000 CPU
// ===============================================================

// clock generation
reg  fx68_phi1 = 0;
wire fx68_phi2 = !fx68_phi1;

// Demon's World DSP hold: withhold clk_10M pulses from fx68k only.
// RAM port A, DTACK/cpu_din sampling, video and the Z80 keep their
// existing enables, so the bridge can use work/sprite/palette RAM
// while the 68000 bus cycle is frozen. cpu_halt_by_dsp changes on
// clk_sys edges, aligned with the registered clk_10M pulse.
reg  cpu_halt_by_dsp;
wire cpu_clk = clk_10M & ~(dw8 & cpu_halt_by_dsp);

// phases for 68k clock
always @(posedge clk_sys) begin
    if ( cpu_clk == 1 ) begin
        fx68_phi1 <= ~fx68_phi1;
    end
end

// CPU outputs
wire cpu_rw;        // Read = 1, Write = 0
wire cpu_as_n;      // Address strobe
wire cpu_lds_n;     // Lower byte strobe
wire cpu_uds_n;     // Upper byte strobe
wire cpu_E;
wire [2:0]cpu_fc;   // Processor state
wire cpu_reset_n_o; // Reset output signal
wire cpu_halted_n;  // Halt output

// CPU busses
wire [15:0] cpu_dout;
wire [23:0] cpu_a /* synthesis keep */;
reg  [15:0] cpu_din;

// CPU inputs
reg  dtack_n;    // Data transfer ack (always ready)
reg  ipl2_n;
reg  ipl1_n; // Fire Shark only: level-1 interrupt on falling vblank

wire reset_n;
wire vpa_n = ~ ( cpu_lds_n == 0 && cpu_fc == 3'b111 );    // from outzone schematic

assign cpu_a[0] = reset;    // debug hack odd memory address should cause cpu exception

cc_shifter cc_reset (
    .clk_out(clk_10M),
    .i(reset_z80_n),
    .o(reset_n)
);

fx68k fx68k (
    // input
    .clk( cpu_clk ),
    .enPhi1(fx68_phi1),
    .enPhi2(fx68_phi2),
    .extReset(reset),
    .pwrUp(reset),

    // output
    .eRWn(cpu_rw),
    .ASn( cpu_as_n),
    .LDSn(cpu_lds_n),
    .UDSn(cpu_uds_n),
//    .E(cpu_E),
//    .VMAn(),
    .FC0(cpu_fc[0]),
    .FC1(cpu_fc[1]),
    .FC2(cpu_fc[2]),
//    .BGn(),
    .oRESETn(cpu_reset_n_o),
    .oHALTEDn(cpu_halted_n),

    // input
    .VPAn( vpa_n ),
    .DTACKn(dtack_n ),
    .BERRn(1'b1),
    .BRn(1'b1),
    .BGACKn(1'b1),

    .IPL0n(1'b1),
    .IPL1n(ipl1_n),
    .IPL2n(ipl2_n),

    // busses
    .iEdb(cpu_din),
    .oEdb(cpu_dout),
    .eab(cpu_a[23:1])
);

always @ (posedge clk_sys) begin
    if ( clk_10M == 1 ) begin
        // tell 68k to wait for valid data. 0=ready 1=wait
        // always ack when it's not program rom
        dtack_n <= prog_rom_cs ? !prog_rom_data_valid : 0;
        // add dsp_ctrl_cs to cpu_din
        // select cpu data input based on what is active
        cpu_din <= prog_rom_cs ? prog_rom_data :
            ram_cs ? ram_dout :
            tile_palette_cs ?  tile_palette_cpu_dout :
            sprite_palette_cs ?  sprite_palette_cpu_dout :
            shared_ram_cs ? cpu_shared_dout :
            sprite_ram_cs ? rb_sprite_ram_dout :
            tile_ofs_cs ? curr_tile_ofs :
            sprite_ofs_cs ? curr_sprite_ofs :
            // Rally Bike tile-attr readback ORs in shifted copies
            // of the palette bits (va7deo rallybike)
            tile_attr_cs ? ( is_rally
                ? ( cpu_tile_dout_attr |
                    { 4'b0, cpu_tile_dout_attr[15:12],
                      cpu_tile_dout_attr[5:4], 6'b0 } )
                : cpu_tile_dout_attr ) :
            tile_num_cs ? cpu_tile_dout_num :
            sprite_0_cs ? sprite_0_dout :
            sprite_1_cs ? sprite_1_dout :
            sprite_2_cs ? sprite_2_dout :
            sprite_3_cs ? sprite_3_dout :
            sprite_size_cs ? sprite_size_cpu_dout :
            m68k_p1_cs ? { 8'h00, p1 } :
            m68k_p2_cs ? { 8'h00, p2 } :
            m68k_dswa_cs ? { 8'h00, z80_dswa } :
            m68k_dswb_cs ? { 8'h00, z80_dswb } :
            m68k_system_cs ? { 8'h00, system } :
            m68k_tjump_cs ? { 8'h00, 1'b1, z80_tjump[6:0] } : // bit 7 forced 1 by hardware
            // Fire Shark reads {15'b0,vbl} here, the other games {16{vbl}}
            frame_done_cs ? ( (pcb == pcb_fire_shark) ? { 15'b0, vbl } : { 16 { vbl } } ) : // get vblank state
            vblank_cs ? { 15'b0, vbl } :
            int_en_cs ? ( is_rally ? { 15'b0, int_en } : 16'hffff ) :
            ( is_rally ? 16'hffff : 16'd0 );
    end
end

wire [15:0] cpu_shared_dout;
wire  [7:0] z80_shared_dout;
reg  [15:0] z80_a;

wire [15:0] z80_addr;
reg   [7:0] z80_din;
wire  [7:0] z80_dout;

wire z80_wr_n;
wire z80_rd_n;
reg  z80_wait_n;

wire IORQ_n;
wire MREQ_n;

always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        z80_wait_n <= 0;
    end else if ( clk_3_5M == 1 ) begin
        z80_wait_n <= 1;
        if ( ioctl_download | ( z80_rd_n == 0 && sound_rom_1_data_valid == 0 && sound_rom_1_cs == 1 ) ) begin
            // wait if rom is selected and data is not yet available
            z80_wait_n <= 0;
        end
        if ( z80_rd_n == 0 ) begin
            if ( sound_rom_1_cs ) begin
                if ( sound_rom_1_data_valid ) begin
                    z80_din <= sound_rom_1_data;
                end else begin
                    z80_wait_n <= 0;
                end
            end else if ( sound_ram_1_cs ) begin
                z80_din <= z80_shared_dout;
            end else if ( z80_p1_cs ) begin
                z80_din <= p1;
            end else if ( z80_p2_cs ) begin
                z80_din <= p2;
            end else if ( z80_dswa_cs ) begin
                z80_din <= z80_dswa;
            end else if ( z80_dswb_cs ) begin
                // Vimana's DSWB array is wired inverted (va7deo
                // vimana / MAME vimana_dswb_invert_r)
                z80_din <= (pcb == pcb_vimana) ? ~z80_dswb : z80_dswb;
            end else if ( z80_tjump_cs ) begin
                // Vimana TJUMP likewise, top two bits always read 1
                z80_din <= (pcb == pcb_vimana) ? (8'hc0 | ~z80_tjump)
                                               : z80_tjump;
            end else if ( z80_system_cs ) begin
                z80_din <= system;
            end else if ( z80_sound_latch_r_cs ) begin
                z80_din <= sound_latch;
            end else if ( z80_sound_status_cs ) begin
                z80_din <= sound_latch_set ? 8'hff : 8'h00;
            end else if ( z80_sound0_cs ) begin
                z80_din <= opl_dout;
            end else begin
                z80_din <= 8'h00;
            end
        end
    end
end

wire [7:0] opl_dout;
wire opl_irq_n;

reg signed [15:0] opl_sample;
wire opl_sv;

opl2_fpga opl2_fpga (
    .clk(clk_sys),
    .clk_host(clk_sys),
    .clk_dac(clk_sys), // unused: INSTANTIATE_SAMPLE_DAC_CDC=0 in the extract's opl2_pkg copy
    .ic_n(reset_n),
    .cs_n(!(z80_sound0_cs || z80_sound1_cs)),
    .rd_n(z80_rd_n),
    .wr_n(z80_wr_n),
    .address(z80_sound1_cs),
    .din(z80_dout),
    .dout(opl_dout),
    .sample_valid(opl_sv),
    .sample(opl_sample),
    .led(),
    .irq_n(opl_irq_n)
);

logic  [7:0] opl2_mult;

// set the multiplier for each channel from menu
// (gain stage moved to the clk_sys domain -- see SIM.md)
always_ff @(posedge clk_sys)
    unique case (opl2_volume)
    0: opl2_mult <= 8'h0c;    // 75%
    1: opl2_mult <= 8'h08;    // 50%
    2: opl2_mult <= 8'h04;    // 25%
    3: opl2_mult <= 8'h00;    // 0%
    endcase

logic signed [15:0] mono;

// Single-channel equivalent of the jtframe_mixer gain stage that was
// here (only ch0 was ever driven): mono = saturate16(sample * mult / 16),
// with mult in 4.4 fixed point. The mixer's combinational
// multiply-add-saturate chain was the worst remaining timing path on
// the Pocket part (-3.2 ns at 70 MHz), so the product is registered
// and saturation happens in the following cycle. That adds one
// clk_sys cycle of audio latency; sample_valid is delayed by the same
// two cycles so audio_out still latches the gained value belonging to
// each OPL2 sample.
logic signed [23:0] opl_prod;
logic               opl_sv_d1, opl_sv_d2;

always_ff @(posedge clk_sys) begin
    opl_prod  <= opl_sample * $signed({1'b0, opl2_mult});
    opl_sv_d1 <= opl_sv;
    opl_sv_d2 <= opl_sv_d1;
    if (reset) begin
        mono <= mono >>> 1;
    end else if (opl_prod[23:19] == {5{opl_prod[23]}}) begin
        mono <= opl_prod[19:4];
    end else begin
        mono <= opl_prod[23] ? -16'sd32768 : 16'sd32767;
    end
end

// Final sample register: latches the gained sample on each OPL2
// sample_valid (clk_sys domain), mirroring the original's AUDIO_L
// sampling convention.
always @ (posedge clk_sys) begin
    if ( opl_sv_d2 ) begin
        audio_out <= mono;
    end
end

T80pa u_cpu(
    .RESET_n    ( reset_n ),
    .CLK        ( clk_sys ),
    .CEN_p      ( clk_3_5M ),
    .CEN_n      ( ~clk_3_5M ),

    .WAIT_n     ( z80_wait_n ), // don't wait if data is valid or rom access isn't selected
    .INT_n      ( opl_irq_n ),  // opl timer
    .NMI_n      ( 1'b1 ),
    .BUSRQ_n    ( 1'b1 ),
    .RD_n       ( z80_rd_n ),
    .WR_n       ( z80_wr_n ),
    .A          ( z80_addr ),
    .DI         ( z80_din  ),
    .DO         ( z80_dout ),
    // unused
    .DIRSET     ( 1'b0     ),
    .DIR        ( 212'b0   ),
    .OUT0       ( 1'b0     ),
    .RFSH_n     (),
    .IORQ_n     ( IORQ_n ),
    .M1_n       (),
    .BUSAK_n    (),
    .HALT_n     ( ), // BENCH ADAPTATION (SIM.md): was ( 1'b1 ); Verilator rejects an output tied to a constant (PORTSHORT, unwaivable). HALT_n has no consumer in emu.
    .MREQ_n     ( MREQ_n ),
    .Stop       (),
    .REG        ()
);

// Chip select mux
wire prog_rom_cs;
wire scroll_ofs_x_cs;
wire scroll_ofs_y_cs;
wire ram_cs;
wire vblank_cs;
wire int_en_cs;
wire crtc_cs;
wire tile_ofs_cs;
wire tile_attr_cs;
wire tile_num_cs;
wire scroll_cs;
wire shared_ram_cs;
wire frame_done_cs; // word
wire tile_palette_cs;
wire sprite_palette_cs;
wire sprite_ofs_cs;
wire sprite_cs; // *** offset needs to be auto-incremented
wire sprite_size_cs; // *** offset needs to be auto-incremented
wire sprite_ram_cs;
wire dsp_ctrl_cs;

wire z80_p1_cs;
wire z80_p2_cs;
wire z80_dswa_cs;
wire z80_dswb_cs;
wire z80_system_cs;
wire z80_tjump_cs;
wire z80_sound0_cs;
wire z80_sound1_cs;

// Fire Shark (TP-017) selects; 0 for every other pcb
wire m68k_p1_cs;
wire m68k_p2_cs;
wire m68k_dswa_cs;
wire m68k_dswb_cs;
wire m68k_system_cs;
wire m68k_tjump_cs;
wire sound_latch_w_cs;
wire z80_sound_status_cs;
wire z80_sound_latch_r_cs;
wire z80_sound_done_cs;

// Sound command latch (Fire Shark): written by the 68k, read and
// cleared ("done") by the sound CPU. Both writes live in the 68k
// write block below so the reg has a single driver.
reg [7:0] sound_latch;
reg       sound_latch_set;

chip_select cs (.*);

wire sprite_0_cs      = ( curr_sprite_ofs[1:0] == 2'b00 ) & sprite_cs;
wire sprite_1_cs      = ( curr_sprite_ofs[1:0] == 2'b01 ) & sprite_cs;
wire sprite_2_cs      = ( curr_sprite_ofs[1:0] == 2'b10 ) & sprite_cs;
wire sprite_3_cs      = ( curr_sprite_ofs[1:0] == 2'b11 ) & sprite_cs;

reg reset_z80_n;
reg [7:0] rb_reset_counter; // Rally Bike Z80 reset pulse
wire reset_z80_cs;
wire sound_rom_1_cs   = ( MREQ_n == 0 && z80_addr <= 16'h7fff );
// Fire Shark's and Vimana's sound CPU (HD647180) gets the
// full 32 KB window 0x8000-0xffff
// (covering the HD647180's internal RAM); the other games use
// 0x8000-0x87ff as shared RAM.
wire sound_ram_1_cs   = ( MREQ_n == 0 && z80_addr >= 16'h8000 &&
                          ( (pcb == pcb_fire_shark || pcb == pcb_vimana)
                            ? 1'b1 : (z80_addr <= 16'h87ff) ) );

reg int_en;
reg int_ack;

reg [1:0] vbl_sr;

// vblank interrupt on rising vbl
always @ (posedge clk_sys ) begin
    if ( reset == 1 ) begin
        ipl2_n <= 1;
        ipl1_n <= 1;
        int_ack <= 0;
    end else begin
        vbl_sr <= { vbl_sr[0], vbl };
        if ( clk_10M == 1 ) begin
            int_ack <= ( cpu_as_n == 0 ) && ( cpu_fc == 3'b111 ); // cpu acknowledged the interrupt
        end
        if ( dw8 ) begin
            // Demon's World: IPL2 is held until software clears
            // int_en; no IACK or vblank-end release.
            ipl1_n <= 1;
            if ( !int_en ) begin
                ipl2_n <= 1;
            end else if ( vbl_sr == 2'b01 ) begin
                ipl2_n <= 0;
            end
        end else if ( vbl_sr == 2'b01 ) begin// rising edge
            ipl2_n <= ~int_en;
        end else if ( vbl_sr == 2'b10 && pcb == pcb_fire_shark ) begin// falling edge, Fire Shark level-1
            ipl1_n <= 0;
        end else if ( int_ack == 1 || vbl_sr == 2'b10 ) begin
            ipl2_n <= 1;
            ipl1_n <= 1;
        end
    end
end

reg [15:0] scroll_x [3:0];
reg [15:0] scroll_y [3:0];

// Zero Wing red kill flash (Syl, 2026-12-25): the vblank
// routine copies the scroll shadows, then on a kill adds
// 0x8000 (0x0680 flipped) to layer 1's Y scroll; the scroll
// block reads back as 0 here, so the flash write lands as that
// absolute value. With Disable Red Flash on, zerowing_flash
// replaces the standalone flash write with the remembered
// shadow copy, so the red half is never shown; off (default)
// is the original behaviour. See zerowing_flash.v for why
// forcing bit 15 either way failed on hardware.
wire [15:0] scroll_value;
zerowing_flash u_zerowing_flash(
    .clk           ( clk_sys           ),
    .reset         ( reset             ),
    .wr_en         ( scroll_cs & clk_10M & ~cpu_rw ),
    .disable_flash ( disable_red_flash ),
    .pcb           ( pcb               ),
    .layer         ( cpu_a[3:2]        ),
    .is_y          ( cpu_a[1]          ),
    .scroll_value  ( cpu_dout          ),
    .filtered      ( scroll_value      )
);

reg [15:0] scroll_x_latch [3:0];
reg [15:0] scroll_y_latch [3:0];

reg inc_sprite_ofs;

reg [15:0] crtc[4];

always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        // Fire Shark and Vimana reset with interrupts enabled
        // (va7deo vimana); MOD is written before reset release,
        // so pcb is stable here.
        int_en <= (pcb == pcb_fire_shark || pcb == pcb_vimana);
        // Rally Bike's Z80 reset latch resets deasserted; a 68k
        // write of 0 pulses it low for 0x3f clk_sys cycles
        // (va7deo rallybike reset_counter)
        reset_z80_n <= dw8 | is_rally; // Demon's World and Rally Bike reset released
        rb_reset_counter <= 0;
        // vimana leaves sound_latch_set unreset; clearing it is
        // strictly safer and invisible once the first command is
        // written (deliberate deviation).
        sound_latch_set <= 0;
    end else begin
        if ( is_rally ) begin
            if ( rb_reset_counter > 0 ) begin
                rb_reset_counter <= rb_reset_counter - 1;
            end else begin
                reset_z80_n <= 1;
            end
        end else if ( pcb != 3 && pcb != 4 && !dw8 ) begin
            // if the pcb uses the 68k reset pin to drive the reset line
            reset_z80_n <= cpu_reset_n_o;
        end
        // write asserted and rising cpu clock; withheld during a
        // Demon's DSP hold so the frozen control-register write does
        // not repeatedly execute register writes.
        if (  clk_10M == 1 && cpu_rw == 0 && !(dw8 && cpu_halt_by_dsp) ) begin
            if ( tile_ofs_cs ) begin
                curr_tile_ofs <= cpu_dout;
            end
            if ( int_en_cs ) begin
                int_en <= cpu_dout[0];
            end
            if ( crtc_cs ) begin
                crtc[ cpu_a[2:1] ] <= cpu_dout;
            end
            if ( bcu_flip_cs ) begin
                tile_flip <= cpu_dout[0];
            end
            if ( fcu_flip_cs ) begin
                sprite_flip <= cpu_dout[15];
            end
            if ( sprite_ofs_cs ) begin
                // mask out valid range
                curr_sprite_ofs <= { 6'b0, cpu_dout[9:0] };
            end
            if ( scroll_ofs_x_cs ) begin
                scroll_ofs_x <= cpu_dout;
            end
            if ( scroll_ofs_y_cs ) begin
                scroll_ofs_y <= cpu_dout;
            end
            // x layer values are even addresses
            if ( scroll_cs ) begin
                if ( cpu_a[1] == 0 ) begin
                    scroll_x[ cpu_a[3:2] ] <= scroll_value[15:7];
                end else begin
                    scroll_y[ cpu_a[3:2] ] <= scroll_value[15:7];
                end
            end
            // offset needs to be auto-incremented
            if ( sprite_cs | sprite_size_cs ) begin
                inc_sprite_ofs <= 1;
            end
            if ( reset_z80_cs ) begin
                if ( is_rally ) begin
                    if ( cpu_dout == 0 ) begin
                        reset_z80_n <= 0;
                        rb_reset_counter <= 8'h3f;
                    end
                end else begin
                    // the pcb writes to a latch to control the reset
                    reset_z80_n <= cpu_dout[0];
                end
            end
            if ( sound_latch_w_cs ) begin
                // Fire Shark sound command from the 68k
                sound_latch <= cpu_dout[7:0];
                sound_latch_set <= 1;
            end
        end
        // Fire Shark sound "done" write from the sound CPU (port
        // 0xb0): same always block as the 68k latch write above,
        // 68k section first, so a same-cycle done wins (vimana
        // order). cs is 0 for every other pcb.
        if ( clk_3_5M == 1 && z80_wr_n == 0 && z80_sound_done_cs ) begin
            sound_latch <= z80_dout;
            sound_latch_set <= 0;
        end
        // write lasts multiple cpu clocks so limit to one increment per write signal
        if ( inc_sprite_ofs == 1 && cpu_rw == 1 ) begin
            curr_sprite_ofs <= curr_sprite_ofs + 1;
            inc_sprite_ofs <= 0;
        end
    end
end

reg [15:0] scroll_x_total [3:0];
reg [15:0] scroll_y_total [3:0];

wire [15:0] ram_dout;
wire [9:0]  tile_palette_addr;
wire [15:0] tile_palette_cpu_dout;
wire [15:0] tile_palette_dout;

wire [9:0]  sprite_palette_addr;
wire [15:0] sprite_palette_cpu_dout;
wire [15:0] sprite_palette_dout;

reg [15:0] curr_tile_ofs;
reg [15:0] curr_sprite_ofs;

reg [15:0] scroll_ofs_x;
reg [15:0] scroll_ofs_y;

wire [15:0] cpu_tile_dout_attr;
wire [15:0] cpu_tile_dout_num;

wire [15:0] sprite_0_dout;
wire [15:0] sprite_1_dout;
wire [15:0] sprite_2_dout;
wire [15:0] sprite_3_dout;
wire [15:0] sprite_size_dout;
wire [15:0] sprite_size_cpu_dout;

// ===============================================================
// Demon's World TMS32010 protection DSP (pcb 8)
// ===============================================================
//
// Behaviour follows the consolidated Toaplan1 board-8 bridge,
// adapted to this core's enable-pulse architecture:
//  - IKA32010 runs from clk_sys with a 14 MHz CLKIN enable; its
//    internal divide-by-four gives 3.5M instructions/sec.
//  - A 68000 write of 0 to 0xe0000a starts the DSP and holds the
//    68000 (cpu_clk pulses withheld above) until the DSP releases
//    it through port 3. A write of 1 inhibits the DSP.
//  - DSP port 0 selects a host segment/address, port 1 reads or
//    writes host memory, port 3 drives BIO and releases the hold.
//  - Segments: 3 = 68000 work RAM, 4 = sprite RAM, 5 = palette RAM.
//  - If no DSP ROM was downloaded (patched ROM), the DSP never
//    activates and the 68000 is never held.

reg         tms_reset;
reg   [7:0] tms_reset_count;
reg         dsp_rom_loaded = 1'b0;
reg         dsp_active;

always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        tms_reset_count <= 0;
        tms_reset <= 1;
    end else if ( tms_reset_count < 50 ) begin
        tms_reset_count <= tms_reset_count + 1;
    end else begin
        tms_reset <= 0;
    end
end

wire [11:0] tms_addr;
reg  [15:0] tms_din;
wire [15:0] tms_dout;
wire        tms_we_n;
wire        tms_den_n;
wire        tms_men_n;
reg         tms_bio;
reg         tms_int_n;
wire [11:0] tms_rom_addr;
wire [15:0] tms_rom_dout;

wire        dsp_en = dw8 && dsp_rom_loaded && dsp_active && !pause_cpu;

demonwld_dsp dsp
(
    .CLK(clk_sys),
    .RST_N(~reset),
    .EN(dsp_en),
    .CE_F(clk_14M),
    .RS_N(~tms_reset),
    .INT_N(tms_int_n),
    .BIO_N(tms_bio),
    .A(tms_addr),
    .DI(tms_din),
    .DO(tms_dout),
    .PC(tms_rom_addr),
    .ROM_Q(tms_rom_dout),
    .WE_N(tms_we_n),
    .DEN_N(tms_den_n),
    .MEN_N(tms_men_n)
);

reg  [2:0]  dsp_host_seg;
reg         dsp_execute;
reg         dsp_halt_released;
reg  [2:0]  dsp_int_delay;
wire [15:0] shared_dsp_ram_dout;
reg  [15:0] shared_dsp_ram_din;
reg  [13:0] shared_dsp_ram_addr;
reg         shared_dsp_ram_w;
reg         shared_dsp_sprite_w;
reg         shared_dsp_palette_w;

wire        dsp_host_main_selected    = (dsp_host_seg == 3'h3);
wire        dsp_host_sprite_selected  = (dsp_host_seg == 3'h4);
wire        dsp_host_palette_selected = (dsp_host_seg == 3'h5);
wire [7:0]  shared_dsp_sprite_slot    = shared_dsp_ram_addr[9:2];
wire [1:0]  shared_dsp_sprite_word    = shared_dsp_ram_addr[1:0];
wire [9:0]  shared_dsp_palette_addr   = shared_dsp_ram_addr[9:0];
wire        shared_dsp_palette_tile   = shared_dsp_ram_addr[10];
wire [15:0] shared_dsp_sprite_dout =
    (shared_dsp_sprite_word == 2'd0) ? sprite_0_dout :
    (shared_dsp_sprite_word == 2'd1) ? sprite_1_dout :
    (shared_dsp_sprite_word == 2'd2) ? sprite_2_dout :
                                       sprite_3_dout;
wire [15:0] shared_dsp_palette_dout =
    shared_dsp_palette_tile ? tile_palette_cpu_dout :
                              sprite_palette_cpu_dout;
wire [15:0] demon_dsp_port1_din_mux =
    dsp_host_main_selected    ? shared_dsp_ram_dout :
    dsp_host_sprite_selected  ? shared_dsp_sprite_dout :
    dsp_host_palette_selected ? shared_dsp_palette_dout :
                                16'd0;

wire        demon_tms_port_wr   = (tms_we_n == 1'b0);
wire        demon_tms_port_rd   = (tms_den_n == 1'b0);
wire [2:0]  demon_tms_port      = tms_addr[2:0];
wire        demon_tms_port1_wr  = demon_tms_port_wr &&
                                  (demon_tms_port == 3'h1);
wire        demon_tms_port1_rd  = demon_tms_port_rd &&
                                  (demon_tms_port == 3'h1);
wire        demon_tms_port3_wr  = demon_tms_port_wr &&
                                  (demon_tms_port == 3'h3);
wire        dsp_host_sprite_access =
    dw8 && ((dsp_active && dsp_host_sprite_selected &&
             demon_tms_port1_rd) | shared_dsp_sprite_w);
wire        dsp_host_palette_access =
    dw8 && ((dsp_active && dsp_host_palette_selected &&
             demon_tms_port1_rd) | shared_dsp_palette_w);
wire        demon_dsp_execute_set =
    demon_tms_port1_wr && dsp_host_main_selected &&
    (shared_dsp_ram_addr[12:0] <= 13'd1) && (tms_dout == 16'd0);
wire        demon_tms_bio_release =
    demon_tms_port3_wr && (tms_dout == 16'd0);
wire        demon_dsp_release_now =
    demon_tms_bio_release && dsp_execute;

wire        shared_dsp_sprite_word0_w =
    shared_dsp_sprite_w && (shared_dsp_sprite_word == 2'd0);
wire        shared_dsp_sprite_word1_w =
    shared_dsp_sprite_w && (shared_dsp_sprite_word == 2'd1);
wire        shared_dsp_sprite_word2_w =
    shared_dsp_sprite_w && (shared_dsp_sprite_word == 2'd2);
wire        shared_dsp_sprite_word3_w =
    shared_dsp_sprite_w && (shared_dsp_sprite_word == 2'd3);

// One start/inhibit event per 68000 write transaction.
wire demon_dsp_ctrl_write_active =
    dw8 && !cpu_rw && !cpu_as_n &&
    (!cpu_uds_n || !cpu_lds_n) && dsp_ctrl_cs;
reg  demon_dsp_ctrl_write_active_d;
always @(posedge clk_sys) begin
    if (reset)
        demon_dsp_ctrl_write_active_d <= 1'b0;
    else
        demon_dsp_ctrl_write_active_d <= demon_dsp_ctrl_write_active;
end
wire demon_dsp_ctrl_write =
    demon_dsp_ctrl_write_active && !demon_dsp_ctrl_write_active_d;
wire demon_dsp_start_cmd =
    demon_dsp_ctrl_write && !cpu_dout[0];
wire demon_dsp_inhibit_cmd =
    demon_dsp_ctrl_write && cpu_dout[0];

always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        tms_int_n <= 1;
        tms_bio <= 1;
        tms_din <= 16'd0;
        cpu_halt_by_dsp <= 1'b0;
        dsp_active <= 1'b0;
        dsp_host_seg <= 3'd0;
        dsp_execute <= 1'b0;
        dsp_halt_released <= 1'b0;
        dsp_int_delay <= 3'd0;
        shared_dsp_ram_din <= 16'd0;
        shared_dsp_ram_addr <= 14'd0;
        shared_dsp_ram_w <= 1'b0;
        shared_dsp_sprite_w <= 1'b0;
        shared_dsp_palette_w <= 1'b0;
    end else begin
        if (clk_14M_N && (dsp_int_delay != 3'd0))
            dsp_int_delay <= dsp_int_delay - 3'd1;

        shared_dsp_ram_w <= 1'b0;
        shared_dsp_sprite_w <= 1'b0;
        shared_dsp_palette_w <= 1'b0;

        if (demon_tms_port_rd) begin
            case (demon_tms_port)
                3'h1: tms_din <= demon_dsp_port1_din_mux;
                default: tms_din <= 16'd0;
            endcase
        end

        if (demon_tms_port_wr) begin
            case (demon_tms_port)
                3'h0: begin
                    dsp_host_seg <= tms_dout[15:13];
                    shared_dsp_ram_addr <= {1'b0, tms_dout[12:0]};
                end
                3'h1: begin
                    shared_dsp_ram_din <= tms_dout;
                    dsp_execute <= demon_dsp_execute_set;
                    case (dsp_host_seg)
                        3'h3: shared_dsp_ram_w <= 1'b1;
                        3'h4: shared_dsp_sprite_w <= 1'b1;
                        3'h5: shared_dsp_palette_w <= 1'b1;
                        default: ;
                    endcase
                end
                3'h3: begin
                    if (tms_dout[15]) begin
                        tms_bio <= 1'b1;
                    end else if (tms_dout == 16'd0) begin
                        tms_bio <= 1'b0;
                        if (dsp_execute) begin
                            cpu_halt_by_dsp <= 1'b0;
                            dsp_execute <= 1'b0;
                            dsp_halt_released <= 1'b1;
                        end
                    end
                end
                default: ;
            endcase
        end

        if (dw8 && dsp_rom_loaded) begin
            if (demon_dsp_inhibit_cmd) begin
                tms_int_n <= 1'b1;
                dsp_active <= 1'b0;
                dsp_int_delay <= 3'd0;
            end else if (demon_dsp_start_cmd &&
                         !demon_dsp_release_now) begin
                dsp_active <= 1'b1;
                tms_int_n <= 1'b1;
                dsp_int_delay <= (dsp_active || dsp_halt_released) ?
                                 3'd7 : 3'd3;
                cpu_halt_by_dsp <= 1'b1;
                dsp_halt_released <= 1'b0;
            end else if (dsp_active) begin
                tms_int_n <= (dsp_int_delay != 3'd0);
            end else begin
                tms_int_n <= 1'b1;
                dsp_int_delay <= 3'd0;
            end
        end else begin
            tms_int_n <= 1'b1;
            dsp_active <= 1'b0;
            dsp_int_delay <= 3'd0;
            cpu_halt_by_dsp <= 1'b0;
            dsp_halt_released <= 1'b0;
        end

        if (demon_dsp_release_now)
            cpu_halt_by_dsp <= 1'b0;
    end
end

// DSP program ROM download window, appended after the sound ROM:
// 0x208000-0x208fff in the assembled .rom. Even byte is the high
// byte; the word is written when the odd byte arrives. The loaded
// flag is deliberately not cleared by reset: reset is asserted for
// the whole download and for DIP changes, and clearing it there
// would disable the DSP after every load. It starts cleared at
// power-up/configuration, so a patched ROM without the DSP part
// leaves the DSP inactive. Instance switches reconfigure the core
// on Pocket; if that ever stops being true, this flag needs a
// download-session clear that cannot fire after the DSP window.
reg  [11:0] dsp_download_addr;
reg         tms_rom_w;
reg  [15:0] tms_rom_din;
wire        dsp_rom_download =
    dw8 && ioctl_download && ioctl_index == 16'd0 &&
    ioctl_addr >= 25'h208000 && ioctl_addr < 25'h209000;

always @ (posedge clk_sys) begin
    if (dsp_rom_download && ioctl_wr)
        dsp_rom_loaded <= 1'b1;

    tms_rom_w <= 1'b0;
    if (dsp_rom_download) begin
        dsp_download_addr <= ioctl_addr[11:1];
        tms_rom_w <= ioctl_wr & ioctl_addr[0];
        tms_rom_din[{ ~ioctl_addr[0], 3'b111 } -: 8] <= ioctl_dout;
    end
end

dual_port_ram #(.LEN(4096), .DATA_WIDTH(16)) dsp_rom
(
    .clock_a( clk_sys ),
    .address_a( dsp_download_addr ),
    .wren_a( tms_rom_w ),
    .data_a( tms_rom_din ),
    .q_a( ),

    .clock_b( clk_sys ),
    .address_b( tms_rom_addr ),
    .data_b( 16'd0 ),
    .wren_b( 1'b0 ),
    .q_b( tms_rom_dout )
);

wire [31:0] tile_attr_dout;
wire [15:0] sprite_attr_0_dout;
wire [15:0] sprite_attr_1_dout;
wire [15:0] sprite_attr_2_dout;
wire [15:0] sprite_attr_3_dout;

wire [15:0] sprite_size_buf_dout;
wire [15:0] sprite_attr_0_buf_dout;
wire [15:0] sprite_attr_1_buf_dout;
wire [15:0] sprite_attr_2_buf_dout;
wire [15:0] sprite_attr_3_buf_dout;

reg [15:0] sprite_buf_din;

reg [14:0] tile;

reg [7:0] sprite_num;
reg [7:0] sprite_num_copy;

reg [3:0] tile_draw_state;

reg [2:0] layer;    // 4 layers + 1 for initial background

wire [14:0] tile_idx         = dw8 ? {1'b0, tile_attr[13:0]} : tile_attr[14:0];
wire  [3:0] tile_priority    = tile_attr[31:28];
wire  [5:0] tile_palette_idx = tile_attr[21:16];
wire        tile_hidden      = tile_attr[15];

reg  [15:0] fb_dout;
wire [15:0] tile_fb_out;
wire [15:0] sprite_fb_out;
reg  [15:0] fb_din;
reg  [15:0] sprite_fb_din;

reg tile_fb_w;
reg sprite_fb_w;
reg sprite_buf_w;
reg sprite_size_buf_w;

dual_port_ram #(.LEN(1024), .DATA_WIDTH(16)) tile_line_buffer (
    .clock_a ( clk_sys ),
    .address_a ( tile_fb_addr_w ),
    .wren_a ( tile_fb_w ),
    .data_a ( fb_din ),
    .q_a ( ),

    .clock_b ( clk_sys ),
    .address_b ( fb_addr_r ),
    .wren_b ( 0 ),
//    .data_b ( ),
    .q_b ( tile_fb_out )
);

dual_port_ram #(.LEN(1024), .DATA_WIDTH(16)) sprite_line_buffer (
    .clock_a ( clk_sys ),
    .address_a ( sprite_fb_addr_w ),
    .wren_a ( sprite_fb_w ),
    .data_a ( sprite_fb_din ),
    .q_a ( ),

    .clock_b ( clk_sys ),
    .address_b ( fb_addr_r ),
    .wren_b ( 0 ),
//    .data_b ( ),
    .q_b ( sprite_fb_out )
);

reg [9:0] x_ofs;
reg [9:0] x;

reg [9:0] y_ofs;

// y needs to be one line ahaed of the visible line
// render the first line at the end of the previous frame
// this depends on the timing that the sprite list is valid
// sprites values are copied at the start of vblank (line 240)

// global offsets
wire [9:0] x_ofs_dx         = 495 + { ~layer[1:0], 1'b0 };
wire [9:0] y_ofs_dx         = 257;
wire [9:0] x_ofs_dx_flipped =  17 - { ~layer[1:0], 1'b0 };
wire [9:0] y_ofs_dx_flipped = 255;

// calculate scrolling (Rally Bike adds scroll_x_offset=30 and
// uses its own flipped bases, va7deo rallybike)
wire [9:0] tile_x_unflipped = scroll_x_latch[layer[1:0]] + x_ofs_dx
                              + (is_rally ? 10'd30 : 10'd0);
wire [9:0] tile_y_unflipped = scroll_y_latch[layer[1:0]] + y_ofs_dx + scroll_y_offset;
wire [9:0] tile_x_flipped   = is_rally
    ? (scroll_x_latch[layer[1:0]] + x_ofs_dx_flipped + 10'd30 - 10'd112)
    : (319 + scroll_x_latch[layer[1:0]] + x_ofs_dx_flipped);
wire [9:0] tile_y_flipped   = is_rally
    ? (scroll_y_latch[layer[1:0]] + y_ofs_dx_flipped + scroll_y_offset - 10'd40)
    : (239 + scroll_y_latch[layer[1:0]] + y_ofs_dx_flipped + scroll_y_offset);

// reverse tiles when flipped
wire [9:0] curr_x = tile_flip ? tile_x_flipped - x :  tile_x_unflipped + x;
wire [9:0] curr_y = tile_flip ? tile_y_flipped - y :  tile_y_unflipped + y;

reg  [9:0] y;
// Rally Bike: no global sprite flip (per-sprite flip bits instead),
// y is taken as-is and x folds tile_flip + per-sprite flip_x
wire [9:0] y_flipped = is_rally ? y
    : ( sprite_flip ? (240 - y ) + scroll_y_offset : y + scroll_y_offset);
wire [9:0] sprite_buf_x = is_rally
    ? ( {9'b0, tile_flip} + ( rb_sprite_flip_x
          ? (rb_sprite_pos_x + ~sprite_x)
          : (rb_sprite_pos_x + sprite_x) ) )
    : ( sprite_flip ? 320 - (sprite_x + sprite_pos_x )
                    : sprite_x + sprite_pos_x );

reg [3:0] draw_state;
reg [3:0] sprite_state;
reg [3:0] tile_copy_state;
reg [3:0] sprite_copy_state;

// pixel 4 bit colour
wire [3:0] tile_pix;
assign tile_pix = { tile_data[7-curr_x[2:0]], tile_data[15-curr_x[2:0]], tile_data[23-curr_x[2:0]], tile_data[31-curr_x[2:0]] };

wire [2:0] sprite_bit = sprite_x[2:0];
wire [3:0] sprite_pix;
// Rally Bike (SCU) sprite bitplanes are in plane order {0,1,2,3},
// unlike the FCU games' {3,2,1,0}, and the download_buffer lane
// reversal puts the first file byte in dout[31:24] (last in [7:0]).
// So Rally's plane 0 (colour bit 0) is the top byte and plane 3
// (colour bit 3) the bottom byte: assemble MSB-first from
// sprite_data[24+...] down to sprite_data[0+...], keeping the
// within-byte bit reversal (~sprite_bit) the SCU layout needs.
// The previous ascending order bit-reversed the colour index.
assign sprite_pix = is_rally
    ? { sprite_data[24+~sprite_bit], sprite_data[16+~sprite_bit],
        sprite_data[8+~sprite_bit],  sprite_data[~sprite_bit] }
    : { sprite_data[7-sprite_bit], sprite_data[15-sprite_bit],
        sprite_data[23-sprite_bit], sprite_data[31-sprite_bit] };

// two lines of buffer alternate
reg  [9:0] tile_fb_addr_w;
wire [9:0] fb_addr_r = {vc[0], 9'b0 } + hc;

reg [9:0] sprite_fb_addr_w;

reg [31:0] tile_attr;

// two lines worth for 4 layers (~8k)
// [15:14] = layer.
// [13:10] = prioity
// [9:4] = palette offset
// [3:0] = tile colour index.

reg [3:0] tile_priority_buf   [327:0];
reg [3:0] sprite_priority_buf [327:0];

reg  [9:0] sprite_x;         // offset from left side of sprite
reg  [9:0] sprite_y;

wire [14:0] sprite_index    = dw8 ? {1'b0, sprite_attr_0_buf_dout[13:0]} : sprite_attr_0_buf_dout[14:0] /* synthesis keep */;
wire        sprite_hidden   = sprite_attr_0_buf_dout[15] /* synthesis keep */;

wire [5:0] sprite_pal_addr  = sprite_attr_1_buf_dout[5:0] /* synthesis keep */;
wire [5:0] sprite_size_addr = sprite_attr_1_buf_dout[11:6] /* synthesis keep */;
wire [3:0] sprite_priority  = sprite_attr_1_buf_dout[15:12] /* synthesis keep */;

wire [9:0] sprite_pos_x  = sprite_adj_x + (( sprite_attr_2_buf_dout[15:7] < 9'h180 ) ? sprite_attr_2_buf_dout[15:7]  : ( sprite_attr_2_buf_dout[15:7] - 10'h200));
wire [9:0] sprite_pos_y  = sprite_adj_y + (( sprite_attr_3_buf_dout[15:7] < 9'h180 ) ? sprite_attr_3_buf_dout[15:7]  : ( sprite_attr_3_buf_dout[15:7] - 10'h200));

// valid 1 cycle after sprite attr ready
wire [8:0] sprite_height    = { sprite_size_buf_dout[7:4], 3'b0 } /* synthesis keep */;    // in pixels
wire [8:0] sprite_width     = { sprite_size_buf_dout[3:0], 3'b0 } /* synthesis keep */;

reg [7:0] sprite_buf_num;

// Rally Bike sprite engine state (fixed 16x16 sprites, 512
// entries in the mapped 4 KB attribute RAM, per-sprite flip)
reg  [8:0] rb_sprite_num;
reg [10:0] rb_sprite_index;
reg  [5:0] rb_sprite_pal_addr;
reg  [1:0] rb_sprite_priority;
reg  [9:0] rb_sprite_pos_x;
reg  [9:0] rb_sprite_pos_y;
reg        rb_sprite_flip_x;
reg        rb_sprite_flip_y;
reg [10:0] rb_attr_addr;
reg        rb_attr_w;
reg [10:0] rb_buf_attr_addr;
reg  [1:0] rb_copy_state;

reg [1:0] vtotal_282_flag;

always @ (posedge clk_sys) begin // Check System Vcount flag for 60Hz mode
    if ({crtc[2][7:0], 1'b1 } == 269)
        vtotal_282_flag <= 0;
    else
        vtotal_282_flag <= 1;
end

always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        sprite_state <= 0;
        draw_state <= 0;
        sprite_rom_cs <= 0;
        tile_rom_cs <= 0;
        tile_copy_state <= 0;
        sprite_copy_state <= 0;
        rb_copy_state <= 0;
        rb_sprite_flip_x <= 0;
        rb_sprite_flip_y <= 0;
        tile_draw_state <= 0;
    end else begin
        // render sprites
        // triggered when the tile rendering starts
        if ( sprite_state == 0 && draw_state > 0 ) begin
            sprite_num <= 8'h00;
            rb_sprite_num <= 9'h000;
            sprite_x <= 0;
            sprite_fb_w <= 1;
            sprite_state <= 1;
            sprite_fb_din <= 0;
            sprite_fb_addr_w <= { y[0], 9'b0 };
        end else if ( sprite_state == 1 ) begin
            // erase line buffer
            sprite_fb_addr_w <= { y[0], 9'b0 } + sprite_x;
            sprite_priority_buf[sprite_x] <= 0;
            if ( sprite_x < 320 ) begin
                sprite_x <= sprite_x + 1;
            end else begin
                sprite_x <= 0;
                sprite_fb_w <= 0;
                sprite_state <= 2;
            end
        end else if ( sprite_state == 2 ) begin
            // sprite num is valid now
            if ( is_rally ) rb_buf_attr_addr <= { rb_sprite_num, 2'b00 };
            sprite_state <= 3;
        end else if ( sprite_state == 3 ) begin
            // sprite attr valid now.
            // delay one more cycle to read sprite size
            if ( is_rally ) rb_buf_attr_addr <= { rb_sprite_num, 2'b01 };
            sprite_state <= 4;
        end else if ( sprite_state == 4 ) begin
            if ( is_rally ) begin
                // Rally Bike attr word 0 (index) is valid now;
                // pipeline words 1-3 through states 8-10
                rb_buf_attr_addr <= { rb_sprite_num, 2'b10 };
                rb_sprite_index <= rb_buf_attr_dout[10:0];
                sprite_state <= 8;
            end else begin
            // start loop
            sprite_rom_cs <= 0;
            sprite_fb_w <= 0;
            sprite_y <=  y_flipped - sprite_pos_y;
            // is sprite visible and is current y in sprite y range
            // sprite pos can be negative?
        if ( sprite_hidden == 0 && sprite_width > 0 && ( $signed(y_flipped) >= $signed(sprite_pos_y) ) && $signed(y_flipped) < ( $signed(sprite_pos_y) + $signed(sprite_height) ) ) begin
                sprite_state <= 5;
            end else if ( sprite_num < 8'hff ) begin
                sprite_num <= sprite_num + 1;
                sprite_state <= 2;
            end else begin
                sprite_state <= 15;
            end
            end
        end else if ( sprite_state == 8 ) begin
            // Rally Bike attr word 1: palette/flip/priority
            rb_buf_attr_addr <= { rb_sprite_num, 2'b11 };
            rb_sprite_pal_addr <= rb_buf_attr_dout[5:0];
            rb_sprite_flip_x   <= rb_buf_attr_dout[8];
            rb_sprite_flip_y   <= rb_buf_attr_dout[9];
            rb_sprite_priority <= rb_buf_attr_dout[11:10];
            sprite_state <= 9;
        end else if ( sprite_state == 9 ) begin
            // Rally Bike attr word 2: x position
            rb_sprite_pos_x <= rb_buf_attr_dout[15:7] - 10'd31;
            sprite_state <= 10;
        end else if ( sprite_state == 10 ) begin
            // Rally Bike attr word 3: y position; 0x100 = hidden
            rb_sprite_pos_y <= rb_buf_attr_dout[15:7] - 10'd16;
            if ( rb_buf_attr_dout[15:7] == 9'h100 ) begin
                if ( rb_sprite_num < 9'h1ff ) begin
                    rb_sprite_num <= rb_sprite_num + 1;
                    sprite_state <= 2;
                end else begin
                    sprite_state <= 15;
                end
            end else begin
                sprite_state <= 11;
            end
        end else if ( sprite_state == 11 ) begin
            // Rally Bike fixed 16x16 visibility check
            sprite_rom_cs <= 0;
            sprite_fb_w <= 0;
            sprite_y <= y_flipped - rb_sprite_pos_y;
            if ( ( $signed(y_flipped) >= $signed(rb_sprite_pos_y) ) &&
                 $signed(y_flipped) < ( $signed(rb_sprite_pos_y) + 16 ) ) begin
                sprite_state <= 5;
            end else if ( rb_sprite_num < 9'h1ff ) begin
                rb_sprite_num <= rb_sprite_num + 1;
                sprite_state <= 2;
            end else begin
                sprite_state <= 15;
            end
        end else if ( sprite_state == 5 ) begin
            if ( is_rally ) begin
                sprite_rom_addr <= rb_sprite_flip_y
                    ? { 2'b0, rb_sprite_index, ~sprite_y[3:0], sprite_x[3] }
                    : { 2'b0, rb_sprite_index, sprite_y[3:0], sprite_x[3] };
            end else begin
                sprite_rom_addr <= { sprite_index, 3'b0 } + { sprite_x[8:3], 3'b0 } + ( sprite_y[8:3] * sprite_width ) + sprite_y[2:0];
            end
            sprite_rom_cs <= 1;
            sprite_state <= 6;
        end else if ( sprite_state == 6 ) begin
            // wait for sprite bitmap ready
            if ( sprite_rom_data_valid ) begin
                // latch data and deassert cs
                sprite_data <= sprite_rom_data;
                sprite_rom_cs <= 0;
                sprite_state <= 7;
            end
        end else if ( sprite_state == 7 ) begin
            sprite_fb_w <= 0;
            if ( is_rally ) begin
                // Rally Bike: 2-bit priority, >= wins
                if ( sprite_pix > 0 &&
                     {2'b0, rb_sprite_priority} >=
                         sprite_priority_buf[sprite_buf_x] ) begin
                    sprite_fb_din <= { 2'b11, rb_sprite_priority, 2'b00,
                                       rb_sprite_pal_addr, sprite_pix };
                    sprite_fb_addr_w <= { y[0], sprite_buf_x[8:0] };
                    sprite_priority_buf[sprite_buf_x] <=
                        {2'b0, rb_sprite_priority};
                    sprite_fb_w <= 1;
                end
                if ( sprite_x < 15 ) begin
                    sprite_x <= sprite_x + 1;
                    if ( sprite_x[2:0] == 7 ) begin
                        sprite_state <= 5;
                    end
                end else if ( rb_sprite_num < 9'h1ff ) begin
                    rb_sprite_num <= rb_sprite_num + 1;
                    sprite_x <= 0;
                    sprite_state <= 2;
                end else begin
                    sprite_state <= 15; // done
                end
            end else begin
            // draw if pixel value not zero and priority >= previous sprite data
            if ( sprite_pix != 0 ) begin
                sprite_fb_din <= { 2'b11, sprite_priority, sprite_pal_addr, sprite_pix };
                sprite_fb_addr_w <= { y[0], 9'b0 } + sprite_buf_x;
                sprite_priority_buf[sprite_buf_x] <= sprite_priority;
                sprite_fb_w <= 1;
            end
            if ( sprite_x < ( sprite_width - 1 ) ) begin
                sprite_x <= sprite_x + 1;
                if ( sprite_x[2:0] == 7 ) begin
                    // do recalc bitmap address
                    sprite_state <= 5;
                end
            end else if ( sprite_num < 8'hff ) begin
                sprite_num <= sprite_num + 1;
                sprite_x <= 0;
                // need to load new attributes and size
                sprite_state <= 2;
            end else begin
                // tile state machine will reset sprite_state when line completes.
                sprite_state <= 15; // done
            end
            end
        end
        // copy tile ram and scroll info
        // not sure if this is needed. need to check to see when tile ram is updated.
        if (  tile_copy_state == 0 && vc == (is_rally ? 240 : 256)  ) begin
            tile_copy_state <= 1;
        end else begin
            // copy scroll registers
            scroll_x_latch[0] <= scroll_x[0] - scroll_ofs_x;
            scroll_x_latch[1] <= scroll_x[1] - scroll_ofs_x;
            scroll_x_latch[2] <= scroll_x[2] - scroll_ofs_x;
            scroll_x_latch[3] <= scroll_x[3] - scroll_ofs_x;
            scroll_y_latch[0] <= scroll_y[0] - scroll_ofs_y;
            scroll_y_latch[1] <= scroll_y[1] - scroll_ofs_y;
            scroll_y_latch[2] <= scroll_y[2] - scroll_ofs_y;
            scroll_y_latch[3] <= scroll_y[3] - scroll_ofs_y;
        end
        // Rally Bike: copy mapped sprite RAM to buffer at vc 240
        if ( is_rally ) begin
            if ( rb_copy_state == 0 && vc == 240 ) begin
                rb_copy_state <= 1;
                rb_attr_w <= 0;
                rb_attr_addr <= 11'h000;
            end else if ( rb_copy_state == 1 ) begin
                rb_attr_w <= 1;
                rb_copy_state <= 2;
            end else if ( rb_copy_state == 2 ) begin
                rb_attr_addr <= rb_attr_addr + 1;
                if ( rb_attr_addr == 11'h7ff ) begin
                    rb_attr_w <= 0;
                    rb_copy_state <= 3;
                end else begin
                    rb_copy_state <= 1;
                end
            end else if ( rb_copy_state == 3 ) begin
                if ( vc > 240 ) begin
                    rb_copy_state <= 0;
                end
            end
        end
        // copy sprite attr/size to buffer
        if (  sprite_copy_state == 0 && vc == 240  ) begin
            sprite_copy_state <= 1;
            sprite_buf_w <= 0;
            sprite_num_copy <= 8'h00;
        end else if ( sprite_copy_state == 1 ) begin
            sprite_num_copy <= sprite_num_copy + 1;
            sprite_buf_num <= sprite_num_copy;
            sprite_buf_w <= 1;
            // wait for read from source
            if ( sprite_num_copy == 8'hff ) begin
                sprite_copy_state <= 2;
            end
        end else if ( sprite_copy_state == 2 ) begin
            sprite_buf_w <= 0;
            sprite_copy_state <= 0;
        end
        // tile state machine
        if ( draw_state == 0 && vc == ({ crtc[2][7:0], 1'b1 } - (status19 ? (vtotal_282_flag ? 5'd19 : 4'd7) : 3'd0)) ) begin // 282 Lines standard (263 Lines for 60Hz)
            layer <= 4; // layer 4 is layer 0 but draws hidden and transparent
            y <= 0;
            draw_state <= 2;
            sprite_state <= 0;
        end else if ( draw_state == 2 ) begin
            x <= 0;
            x_ofs <= scroll_x_latch[layer[1:0]];
            y_ofs <= scroll_y_latch[layer[1:0]];
            // latch offset info
            draw_state <= 3;
            tile_draw_state <= 0;
        end else if ( draw_state == 3 ) begin
            if ( tile_draw_state == 0 ) begin
                tile <=  { layer[1:0], curr_y[8:3], curr_x[8:3] }; // works
                tile_draw_state <= 4'h1;
            end else if ( tile_draw_state == 1 ) begin
                tile_draw_state <= 2;
            end else if ( tile_draw_state == 2 ) begin
                // latch attribute
                tile_attr <= tile_attr_dout;
                if ( layer == 4 || tile_attr_dout[15] == 0 ) begin
                    tile_draw_state <= 3;
                end else begin
                    if ( x < 320 ) begin// 319
                        tile_draw_state <= 3;
                        // do we need to read another tile?
                        // last pixel of this tile changes based on flip direction
                        if ( curr_x[2:0] == ( tile_flip ? 0 : 7)  ) begin
                            draw_state <= 3;
                            tile_draw_state <= 0;
                        end
                        x <= x + 1;
                    end else if ( layer > 0 ) begin
                        layer <= layer - 1;
                        tile_fb_w <= 0;
                        draw_state <= 2;
                    end else begin
                        // done
                        tile_draw_state <= 7;
                        tile_fb_w <= 0;
                    end
                end
            end else if ( tile_draw_state == 3 ) begin
                // read bitmap info
                tile_rom_cs <= 1;
                tile_rom_addr <= { tile_idx, curr_y[2:0] };
                tile_draw_state <= 4;
            end else if ( tile_draw_state == 4 ) begin
                // wait for bitmap ram ready
                if ( tile_rom_data_valid ) begin
                    // latch data and deassert cs
                    tile_data <= tile_rom_data;
                    tile_draw_state <= 5;
                    tile_rom_cs <= 0;
                end
            end else if ( tile_draw_state == 5 ) begin
                tile_fb_w <= 0;
                tile_fb_addr_w   <= { y[0], 9'b0 } + x;
                // force render of first layer.
                // if layer == 4 then tile_pix == 0 is not transparent
                // layer 4 is really layer 0
                if ( layer == 4 ) begin
                    tile_priority_buf[x] <= 0; //tile_pix == 0 ? 0  : tile_priority;
                    //fb_din <= { layer[1:0], tile_priority, tile_palette_idx,  tile_pix };
                    fb_din <= { layer[1:0], 4'b0, tile_palette_idx,  tile_pix };
                    tile_fb_w <= 1;
                end else if (tile_hidden == 0 && tile_pix > 0 && tile_priority > 0 && tile_priority >= tile_priority_buf[x] ) begin
                    tile_priority_buf[x] <= tile_priority;
                    // if tile hidden then make the pallette index 0. ie transparent
                    fb_din <= { layer[1:0], tile_priority, tile_palette_idx,  tile_pix };
                    tile_fb_w <= 1;
                end
                if ( x < 320 ) begin// 319
                    // do we need to read another tile?
                    // last pixel of this tile changes based on flip direction
                    if ( curr_x[2:0] == ( tile_flip ? 0 : 7)  ) begin
                        draw_state <= 3;
                        tile_draw_state <= 0;
                    end
                    x <= x + 1;
                end else if ( layer > 0 ) begin
                    layer <= layer - 1;
                    tile_fb_w <= 0;
                    draw_state <= 2;
                end else begin
                    // done
                    tile_draw_state <= 7;
                    tile_fb_w <= 0;
                end
            end else if ( tile_draw_state == 7 ) begin
                // wait for next line or quit
                if ( y == 239 ) begin
                    draw_state <= 0;
                end else if ( hc ==  (status19 ? 9'd444 : 9'd449) ) begin // 450 Lines standard (445 Lines for NTSC standard 15.73kHz line freq)
                    y <= y + 1;
                    draw_state <= 2;
                    sprite_state <= 0;
                    layer <= 4;
                end
            end
        end
    end
end

// render
reg draw_sprite;

// two lines worth for 4 layers (~8k)
// [15:14] = layer.
// [13:10] = prioity
// [9:4] = palette offset
// [3:0] = tile colour index.

// there are 10 70MHz cycles per pixel. clk7_count from 0-9

// dac values based on 120 ohm driver for the resistor dac and 75 ohm output.  4.7k, 2.2k, 1k, 470, 220
// modeled in spice
reg [7:0] dac [0:31];
// BENCH ADAPTATION (SIM.md): Verilator 5.020 cannot parse the original
// unpacked-array declaration assignment `wire ... dac [0:31] = '{...}`.
// dac is a read-only constant table; initialising the identical values
// in an initial block is semantically equivalent.
initial begin dac[0] = 8'd0; dac[1] = 8'd12; dac[2] = 8'd25; dac[3] = 8'd36; dac[4] = 8'd50; dac[5] = 8'd61; dac[6] = 8'd73; dac[7] = 8'd83; dac[8] = 8'd91; dac[9] = 8'd100; dac[10] = 8'd111; dac[11] = 8'd120; dac[12] = 8'd131; dac[13] = 8'd139; dac[14] = 8'd149; dac[15] = 8'd157; dac[16] = 8'd145; dac[17] = 8'd154; dac[18] = 8'd162; dac[19] = 8'd170; dac[20] = 8'd180; dac[21] = 8'd187; dac[22] = 8'd195; dac[23] = 8'd202; dac[24] = 8'd208; dac[25] = 8'd214; dac[26] = 8'd222; dac[27] = 8'd228; dac[28] = 8'd236; dac[29] = 8'd242; dac[30] = 8'd249; dac[31] = 8'd255; end

always @ (posedge clk_sys) begin
    if ( clk7_count == 4 ) begin
        tile_palette_addr  <= tile_fb_out[9:0];
        sprite_palette_addr <= sprite_fb_out[9:0];
    end else if ( clk7_count == 6 ) begin
        // if palette index is zero then it's from layer 3 and is transparent render as blank (black).
        rgb <= { dac[tile_palette_dout[4:0]], dac[tile_palette_dout[9:5]], dac[tile_palette_dout[14:10]] };

        // if not transparent and sprite is higher priority.
        // Rally Bike (SCU) wins ties: upstream rallybike and the
        // consolidated Toaplan1 both use >= there, strict > on the
        // FCU boards. With > here, equal-priority tiles covered
        // Rally sprites -- wrong colours wherever they overlap
        // (Syl, hardware 2026-12-25).
        if ( sprite_fb_out[3:0] > 0 &&
             ( is_rally ? (sprite_fb_out[13:10] >= tile_fb_out[13:10])
                        : (sprite_fb_out[13:10] >  tile_fb_out[13:10]) ) ) begin
            // draw sprite
            rgb <= { dac[sprite_palette_dout[4:0]], dac[sprite_palette_dout[9:5]], dac[sprite_palette_dout[14:10]] };
        end
    end
end

// tile data buffer

reg tile_buf_w;
reg [31:0] tile_buf_din;
reg [31:0] tile_buf_dout;
reg [13:0] tile_buf_addr;

dual_port_ram #(.LEN(16384), .DATA_WIDTH(32)) ram_tile_buf (
    .clock_a ( clk_sys ),
    .address_a ( tile[13:0] ),
    .wren_a ( tile_buf_w ),
    .data_a ( tile_attr_dout ),

    .clock_b ( clk_sys ),
    .address_b ( tile[13:0] ),    // only read the tile # for now
    .wren_b ( 0 ),
    .q_b ( tile_buf_dout )
);

// tile attribute ram.  each tile attribute is 2 16bit words
// pppp ---- --cc cccc httt tttt tttt tttt = Tile number (0 - $7fff)
// indirect access through offset register
dual_port_ram #(.LEN(16384), .DATA_WIDTH(16)) ram_tile_h (
    .clock_a ( clk_10M ),
    .address_a ( curr_tile_ofs ),
    .wren_a ( tile_attr_cs & !cpu_rw ),
    .data_a ( cpu_dout ),
    .q_a ( cpu_tile_dout_attr ),

    .clock_b ( clk_sys ),
    .address_b ( tile[13:0] ),    // only read the tile # for now
    .wren_b ( 0 ),
    .q_b ( tile_attr_dout[31:16] )
);

dual_port_ram #(.LEN(16384), .DATA_WIDTH(16)) ram_tile_l (
    .clock_a ( clk_10M ),
    .address_a ( curr_tile_ofs ),
    .wren_a ( tile_num_cs & !cpu_rw ),
    .data_a ( cpu_dout ),
    .q_a ( cpu_tile_dout_num ),

    .clock_b ( clk_sys ),
    .address_b ( tile[13:0] ),    // only read the tile # for now
    .wren_b ( 0 ),
    .q_b ( tile_attr_dout[15:0] )
);

// sprite attribute ram.  each tile attribute is 4 16bit words
// indirect access through offset register
// split up so 64 bits can be read in a single clock
dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_0 (
    .clock_a ( dw8 ? clk_sys : clk_10M ),
    .address_a ( dsp_host_sprite_access ? shared_dsp_sprite_slot : curr_sprite_ofs[9:2] ),
    .wren_a ( (sprite_0_cs & !cpu_rw & !cpu_halt_by_dsp) | (dw8 & shared_dsp_sprite_word0_w) ),
    .data_a ( (dw8 & shared_dsp_sprite_word0_w) ? shared_dsp_ram_din : cpu_dout ),
    .q_a ( sprite_0_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_0_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_0_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_attr_0_dout[15:0] ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_0_buf_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_1 (
    .clock_a ( dw8 ? clk_sys : clk_10M ),
    .address_a ( dsp_host_sprite_access ? shared_dsp_sprite_slot : curr_sprite_ofs[9:2] ),
    .wren_a ( (sprite_1_cs & !cpu_rw & !cpu_halt_by_dsp) | (dw8 & shared_dsp_sprite_word1_w) ),
    .data_a ( (dw8 & shared_dsp_sprite_word1_w) ? shared_dsp_ram_din : cpu_dout ),
    .q_a ( sprite_1_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_1_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_1_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_attr_1_dout[15:0] ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_1_buf_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_2 (
    .clock_a ( dw8 ? clk_sys : clk_10M ),
    .address_a ( dsp_host_sprite_access ? shared_dsp_sprite_slot : curr_sprite_ofs[9:2] ),
    .wren_a ( (sprite_2_cs & !cpu_rw & !cpu_halt_by_dsp) | (dw8 & shared_dsp_sprite_word2_w) ),
    .data_a ( (dw8 & shared_dsp_sprite_word2_w) ? shared_dsp_ram_din : cpu_dout ),
    .q_a ( sprite_2_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_2_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_2_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_attr_2_dout[15:0] ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_2_buf_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_3 (
    .clock_a ( dw8 ? clk_sys : clk_10M ),
    .address_a ( dsp_host_sprite_access ? shared_dsp_sprite_slot : curr_sprite_ofs[9:2] ),
    .wren_a ( (sprite_3_cs & !cpu_rw & !cpu_halt_by_dsp) | (dw8 & shared_dsp_sprite_word3_w) ),
    .data_a ( (dw8 & shared_dsp_sprite_word3_w) ? shared_dsp_ram_din : cpu_dout ),
    .q_a ( sprite_3_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_3_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_3_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_attr_3_dout[15:0] ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_3_buf_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_size (
    .clock_a ( clk_10M ),
    .address_a ( curr_sprite_ofs ),
    .wren_a ( sprite_size_cs & !cpu_rw),
    .data_a ( cpu_dout ),
    .q_a ( sprite_size_cpu_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_size_dout )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_size_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_size_dout ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_size_addr ),
    .wren_b ( 0 ),
    .q_b ( sprite_size_buf_dout )
);

// Rally Bike mapped sprite attribute RAM (4 KB at 0x0c0000,
// 512 sprites x 4 words) + frame copy buffer (va7deo rallybike;
// sprite ROM itself stays in the SDRAM sprite segment, planes
// interleaved in the ROM layout instead of upstream's BRAM)
dual_port_ram #(.LEN(2048), .DATA_WIDTH(8)) rb_sprite_ram_l (
    .clock_a ( clk_10M ),
    .address_a ( cpu_a[11:1] ),
    .wren_a ( sprite_ram_cs & !cpu_rw & !cpu_lds_n ),
    .data_a ( cpu_dout[7:0] ),
    .q_a ( rb_sprite_ram_dout[7:0] ),

    .clock_b ( clk_sys ),
    .address_b ( rb_attr_addr ),
    .wren_b ( 0 ),
    .q_b ( rb_attr_dout[7:0] )
);

dual_port_ram #(.LEN(2048), .DATA_WIDTH(8)) rb_sprite_ram_h (
    .clock_a ( clk_10M ),
    .address_a ( cpu_a[11:1] ),
    .wren_a ( sprite_ram_cs & !cpu_rw & !cpu_uds_n ),
    .data_a ( cpu_dout[15:8] ),
    .q_a ( rb_sprite_ram_dout[15:8] ),

    .clock_b ( clk_sys ),
    .address_b ( rb_attr_addr ),
    .wren_b ( 0 ),
    .q_b ( rb_attr_dout[15:8] )
);

dual_port_ram #(.LEN(2048), .DATA_WIDTH(16)) rb_spritebuf_ram (
    .clock_a ( clk_sys ),
    .address_a ( rb_attr_addr ),
    .wren_a ( rb_attr_w ),
    .data_a ( rb_attr_dout ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( rb_buf_attr_addr ),
    .wren_b ( 0 ),
    .q_b ( rb_buf_attr_dout )
);


// tiles  1024 15 bit values.  index is ( 6 bits from tile attribute, 4 bits from bitmap )
// background palette ram low
// does this need to be byte addressable?
dual_port_ram #(.LEN(1024), .DATA_WIDTH(8)) tile_palram_l (
    .clock_a ( dw8 ? clk_sys : clk_10M ),
    .address_a ( dsp_host_palette_access ? shared_dsp_palette_addr : cpu_a[10:1] ),
    .wren_a ( (tile_palette_cs & !cpu_rw & !cpu_lds_n & !cpu_halt_by_dsp) | (dw8 & shared_dsp_palette_w & shared_dsp_palette_tile) ),
    .data_a ( (dw8 & shared_dsp_palette_w) ? shared_dsp_ram_din[7:0] : cpu_dout[7:0] ),
    .q_a ( tile_palette_cpu_dout[7:0] ),

    .clock_b ( clk_sys ),
    .address_b ( tile_palette_addr ),
    .wren_b ( 0 ),
    .q_b ( tile_palette_dout[7:0] )
);

// background palette ram high
dual_port_ram #(.LEN(1024), .DATA_WIDTH(8)) tile_palram_h (
    .clock_a ( dw8 ? clk_sys : clk_10M ),
    .address_a ( dsp_host_palette_access ? shared_dsp_palette_addr : cpu_a[10:1] ),
    .wren_a ( (tile_palette_cs & !cpu_rw & !cpu_uds_n & !cpu_halt_by_dsp) | (dw8 & shared_dsp_palette_w & shared_dsp_palette_tile) ),
    .data_a ( (dw8 & shared_dsp_palette_w) ? shared_dsp_ram_din[15:8] : cpu_dout[15:8] ),
    .q_a ( tile_palette_cpu_dout[15:8] ),

    .clock_b ( clk_sys ),
    .address_b ( tile_palette_addr ),
    .wren_b ( 0 ),
    .q_b ( tile_palette_dout[15:8] )
);

// sprite palette ram low
// does this need to be byte addressable?
dual_port_ram #(.LEN(1024), .DATA_WIDTH(8)) sprite_palram_l (
    .clock_a ( dw8 ? clk_sys : clk_10M ),
    .address_a ( dsp_host_palette_access ? shared_dsp_palette_addr : cpu_a[10:1] ),
    .wren_a ( (sprite_palette_cs & !cpu_rw & !cpu_lds_n & !cpu_halt_by_dsp) | (dw8 & shared_dsp_palette_w & !shared_dsp_palette_tile) ),
    .data_a ( (dw8 & shared_dsp_palette_w) ? shared_dsp_ram_din[7:0] : cpu_dout[7:0] ),
    .q_a ( sprite_palette_cpu_dout[7:0] ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_palette_addr ),
    .wren_b ( 0 ),
    .q_b ( sprite_palette_dout[7:0] )
);

// background palette ram high
dual_port_ram #(.LEN(1024), .DATA_WIDTH(8)) sprite_palram_h (
    .clock_a ( dw8 ? clk_sys : clk_10M ),
    .address_a ( dsp_host_palette_access ? shared_dsp_palette_addr : cpu_a[10:1] ),
    .wren_a ( (sprite_palette_cs & !cpu_rw & !cpu_uds_n & !cpu_halt_by_dsp) | (dw8 & shared_dsp_palette_w & !shared_dsp_palette_tile) ),
    .data_a ( (dw8 & shared_dsp_palette_w) ? shared_dsp_ram_din[15:8] : cpu_dout[15:8] ),
    .q_a ( sprite_palette_cpu_dout[15:8] ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_palette_addr ),
    .wren_b ( 0 ),
    .q_b ( sprite_palette_dout[15:8] )
);


// ------------------------------------------------------------------
// Truxton Start Stage / Start Loop (Syl, 2026-12-25).
//
// Program facts (disassembly of Syl's truxton.rom, 2026-12-25):
//  - 0x081d1c = current area (1-99, wraps to 1), 0x081d1a = saved
//    checkpoint area, 0x081d1e = loop count (0 = first loop),
//    0x081d22 / 0x081d64 = rank P1/P2 (capped 0x18).
//  - Stage music starts at areas 2/20/42/61/80 (table at ROM
//    0x1e6a, music in bits 2:0; boss music 6 at 16/38/57/76/99).
//    Stage 2-5 start directly at their music area (20/42/61/80).
//    Rank and scroll setup read the area table at task init, so
//    they are correct for the music area; the door/intro/music
//    handling is at the launch substitution below. Stage 1
//    keeps the original 0.
//  - New game (start pressed, ROM 0x0f5a) sets state 0x081cfe=5,
//    swaps the two player structs twice in the score init
//    (0x7cc -> 0x2828, writing area 0 each time), waits out the
//    intro, then clr.l 0x081d1a, clearing checkpoint+area.
//    Simulation (2026-12-25) showed the first zero area write is
//    only the struct swap, ~80 frames before the real clear, so
//    the arm stays up through every zero area write and only a
//    nonzero area write (checkpoint init / area increment, demo
//    area 38/16/25, continue restore) or leaving state 5 disarms
//    it. The last substitution is the real clear; attract demo
//    init then overwrites area/checkpoint/loop/rank with its own
//    values, so attract stays original, and continue (inside
//    state 5, arm already down) is untouched.
//  - The loop word is not cleared by the new-game handler (only
//    by the title struct clear), so loop and, for Loop 2+, the
//    capped rank a played-through game would carry are written
//    through RAM port B a few cycles after the area substitution,
//    while the CPU is still in the start handler.
// ------------------------------------------------------------------
wire truxton_stage_en = (pcb == pcb_truxton) &&
                        (start_stage[2:0] != 3'd0 || start_loop != 2'd0);
wire [15:0] start_area = (start_stage[2:0] == 3'd1) ? 16'd20 :
                         (start_stage[2:0] == 3'd2) ? 16'd42 :
                         (start_stage[2:0] == 3'd3) ? 16'd61 :
                         (start_stage[2:0] == 3'd4) ? 16'd80 : 16'd0;
// Stage music ids from the area table (music in bits 2:0):
// Stage 1 = 1, Stage 2 = 2, Stage 3 = 5, Stage 4 = 4, Stage 5 = 3.
wire [15:0] start_music = (start_stage[2:0] == 3'd1) ? 16'd2 :
                          (start_stage[2:0] == 3'd2) ? 16'd5 :
                          (start_stage[2:0] == 3'd3) ? 16'd4 :
                          (start_stage[2:0] == 3'd4) ? 16'd3 : 16'd0;
wire ram_word_wr = ram_cs & !cpu_rw & !cpu_lds_n & !cpu_uds_n;
// Truxton Invincibility (Syl, 2026-12-25): snoop the same state
// word the Start Stage arm watches, plus the flag word before
// it. State 5 alone also covers the attract demo gameplay, and
// forcing Test Mode through the demo dropped idle attract into
// the service menu at the next attract re-init (Syl, hardware
// 2026-12-25). The flag low byte 0x081cfd bit 7 is the demo
// flag (attract init writes 0x0080/0x00a0 at 0x081cfc, a real
// start writes 0x0002), so the force needs state 5 with the
// demo flag clear. A persistent On then never boots into the
// service menu, never forces the demo, and DIP Display stays
// a separate switch.
truxton_invincible u_truxton_invincible(
    .clk           ( clk_sys                  ),
    .rst           ( reset                    ),
    .en            ( pcb == pcb_truxton       ),
    .setting       ( truxton_invincible       ),
    .state_wr      ( clk_10M && ram_word_wr &&
                     cpu_a[23:1] == 23'h040e7f ),
    .state_data    ( cpu_dout                 ),
    .flag_wr       ( clk_10M && ram_cs && !cpu_rw && !cpu_lds_n &&
                     cpu_a[23:1] == 23'h040e7e ),
    .flag_data     ( cpu_dout[7:0]            ),
    .force_service ( invincible_force         ),
    .in_game_real  ( truxton_in_game          )
);
// Truxton Weapon (Syl, 2026-12-26): live pending-weapon
// write through RAM port B (arbitrated below with the Start
// Stage sequencer) plus template-copy substitution at each
// life. Gated on the same real-game signal as Invincibility,
// so the attract demo keeps its random weapon.
wire        weapon_subst;
wire [15:0] weapon_subst_data;
wire        weapon_live_req;
wire [15:0] weapon_live_data;
wire        weapon_live_ack;
truxton_weapon u_truxton_weapon(
    .clk           ( clk_sys                  ),
    .rst           ( reset                    ),
    .en            ( pcb == pcb_truxton       ),
    .setting       ( truxton_weapon           ),
    .in_game       ( truxton_in_game          ),
    .cpu_cen       ( clk_10M                  ),
    .ram_word_wr   ( ram_word_wr              ),
    .cpu_a         ( cpu_a[23:1]              ),
    .cpu_dout      ( cpu_dout                 ),
    .subst         ( weapon_subst             ),
    .subst_data    ( weapon_subst_data        ),
    .live_req      ( weapon_live_req          ),
    .live_data     ( weapon_live_data         ),
    .live_ack      ( weapon_live_ack          )
);
// Smart-Turbo weapon snoops (see the fs_1p/turbo_suspend
// ports above and fireshark_red / truxton_blue in
// hdl/truxton_turbo.v). Observation only: nothing here feeds
// back into the game logic.
wire fs_red_p1, fs_red_p2, truxton_blue_w;
assign turbo_suspend_p1 = fs_red_p1 | truxton_blue_w;
assign turbo_suspend_p2 = fs_red_p2 | truxton_blue_w;
fireshark_red u_fireshark_red(
    .clk      ( clk_sys                  ),
    .rst      ( reset                    ),
    .en       ( pcb == pcb_fire_shark    ),
    .fs_1p    ( fs_1p                    ),
    .cpu_cen  ( clk_10M                  ),
    .ram_wr   ( ram_cs & !cpu_rw & !cpu_lds_n ),
    .cpu_a    ( cpu_a[23:1]              ),
    .cpu_dout ( cpu_dout[7:0]            ),
    .vbl      ( vbl                      ),
    .red_p1   ( fs_red_p1                ),
    .red_p2   ( fs_red_p2                )
);
truxton_blue u_truxton_blue(
    .clk      ( clk_sys                  ),
    .rst      ( reset                    ),
    .en       ( pcb == pcb_truxton       ),
    .cpu_cen  ( clk_10M                  ),
    .ram_wr   ( ram_cs & !cpu_rw & !cpu_lds_n ),
    .cpu_a    ( cpu_a[23:1]              ),
    .cpu_dout ( cpu_dout[7:0]            ),
    .blue     ( truxton_blue_w           )
);
reg  stage_arm;
reg  [2:0] stage_bseq;   // port-B write sequencer, 0 = idle
always @(posedge clk_sys) begin
    if (reset) begin
        stage_arm  <= 1'b0;
        stage_bseq <= 3'd0;
    end else begin
        if (clk_10M && ram_word_wr && cpu_a[23:1] == 23'h040e7f)
            // Arm on entering the in-game state; any other state
            // (title, game over, demo transitions) disarms, so a
            // later title struct clear cannot substitute.
            stage_arm <= truxton_stage_en && cpu_dout == 16'd5;
        else if (clk_10M && ram_word_wr &&
                 cpu_a[23:1] == 23'h040e8e && cpu_dout != 16'd0)
            stage_arm <= 1'b0;   // demo/checkpoint area write
        else if (clk_10M && ram_word_wr &&
                 cpu_a[23:1] == 23'h040e8e && cpu_dout == 16'd0 &&
                 stage_arm)
            // Stay armed: struct-swap zero writes precede the
            // real clear (see above); re-trigger the port-B
            // loop/rank writes on each substitution so the last
            // one wins.
            stage_bseq <= 3'd1;
        else if (stage_bseq != 3'd0)
            stage_bseq <= (stage_bseq == 3'd5) ? 3'd0 :
                          stage_bseq + 3'd1;
    end
end
wire stage_subst = stage_arm && ram_word_wr &&
                   cpu_a[23:1] == 23'h040e8e && cpu_dout == 16'd0;
// Stage 2+ launch sequence (Syl, hardware 2026-12-25, second
// round): starting at the music area alone still showed the
// left door leaf and played the Stage 1 intro, and respawn
// then played Stage 1 music on every stage. Disassembly: both
// come from the first-launch task (ROM 0x5966). Its flag is
// 0x081d2f bit 0; while clear, the task draws the opening door
// tiles, sets the current-music word 0x081d30 to 1 (Stage 1),
// and the new-game handler's queued sound commands e4/e8 at
// 0x081b96/98 play the Stage 1 intro. Respawn re-queues the
// current-music word, so the overwritten 1 made every respawn
// play Stage 1 music; before, the area-1 start masked this
// because the increment into the music area re-queued the
// stage track. Substituting only e8 with the stage music id
// (first attempt) did not stop the intro either: e4/e8 are a
// command pair and both must go.
//
// Fix, while armed on a Stage 2+ start only: zero both intro
// queue words, and turn the handler's clr.w 0x081d2e into
// 0x0001 so the launch task takes its respawn branch -- no
// door drawn, current-music not overwritten. The port-B
// sequencer seeds current-music with the stage track, the
// launch task queues it, and respawn re-queues it correctly.
// Stage 1 (even Loop 2+) keeps the original door and intro;
// death/respawn and continue run with the arm down, untouched.
wire intro_subst = stage_arm && start_stage[2:0] != 3'd0 &&
                   ram_word_wr &&
                   ((cpu_a[23:1] == 23'h040dcb &&
                     cpu_dout == 16'h00e4) ||
                    (cpu_a[23:1] == 23'h040dcc &&
                     cpu_dout == 16'h00e8));
wire launch_subst = stage_arm && start_stage[2:0] != 3'd0 &&
                    ram_word_wr &&
                    cpu_a[23:1] == 23'h040e97 &&
                    cpu_dout == 16'd0;
// Zero Wing Start Stage / Start Loop (Syl, 2026-12-26): the
// stage counter (unbounded, &7 per stage table, rank derived
// from it at stage init) is substituted in the new-game
// handler only; attract, continue and join are untouched.
// See zerowing_stage.v for the program facts.
wire zw_subst;
wire [15:0] zw_subst_data;
zerowing_stage u_zerowing_stage(
    .clk           ( clk_sys                  ),
    .rst           ( reset                    ),
    .en            ( pcb == pcb_zero_wing     ),
    .is_1p         ( zw_1p                    ),
    .stage         ( start_stage[2:0]         ),
    .loop_sel      ( start_loop               ),
    .cpu_cen       ( clk_10M                  ),
    .ram_wr        ( ram_cs & !cpu_rw & !cpu_lds_n ),
    .ram_word_wr   ( ram_word_wr              ),
    .cpu_a         ( cpu_a[23:1]              ),
    .cpu_dout      ( cpu_dout                 ),
    .subst         ( zw_subst                 ),
    .subst_data    ( zw_subst_data            ),
    .in_game       ( zerowing_in_game         )
);
// Hellfire Start Stage / Start Loop (Syl, 2026-12-26): the
// stage and loop words are substituted in the new-game
// handler only; attract, continue and join are untouched,
// and rank/music derive from the substituted words in the
// program itself. See hellfire_stage.v.
wire hf_subst;
wire [15:0] hf_subst_data;
hellfire_stage u_hellfire_stage(
    .clk           ( clk_sys                  ),
    .rst           ( reset                    ),
    .en            ( pcb == pcb_hellfire      ),
    .is_1p         ( hf_1p                    ),
    .stage         ( start_stage[2:0]         ),
    .loop_sel      ( start_loop               ),
    .cpu_cen       ( clk_10M                  ),
    .ram_wr        ( ram_cs & !cpu_rw & !cpu_lds_n ),
    .ram_word_wr   ( ram_word_wr              ),
    .cpu_a         ( cpu_a[23:1]              ),
    .cpu_dout      ( cpu_dout                 ),
    .subst         ( hf_subst                 ),
    .subst_data    ( hf_subst_data            ),
    .in_game       ( hellfire_in_game         )
);
// Out Zone Start Stage / Start Loop (Syl, 2026-12-26):
// checkpoint/stage/loop/music are seeded through RAM port
// B on the start handler's state write (no debug word to
// substitute in this program), and the state-5 intro
// music write is substituted; attract, continue and join
// are untouched, and rank derives from the seeded words
// in the program itself. See outzone_stage.v.
wire oz_subst;
wire [15:0] oz_subst_data;
wire oz_b_req;
wire [13:0] oz_b_addr;
wire [15:0] oz_b_data;
wire oz_b_ack;
outzone_stage u_outzone_stage(
    .clk           ( clk_sys                  ),
    .rst           ( reset                    ),
    .en            ( pcb == pcb_out_zone      ),
    .stage         ( start_stage[2:0]         ),
    .loop_sel      ( start_loop               ),
    .cpu_cen       ( clk_10M                  ),
    .ram_wr        ( ram_cs & !cpu_rw & !cpu_lds_n ),
    .ram_word_wr   ( ram_word_wr              ),
    .cpu_a         ( cpu_a[23:1]              ),
    .cpu_dout      ( cpu_dout                 ),
    .subst         ( oz_subst                 ),
    .subst_data    ( oz_subst_data            ),
    .b_req         ( oz_b_req                 ),
    .b_addr        ( oz_b_addr                ),
    .b_data        ( oz_b_data                ),
    .b_ack         ( oz_b_ack                 ),
    .in_game       ( outzone_in_game          )
);
// Fire Shark Start Stage / Start Loop (Syl, 2026-12-26):
// checkpoint/area substitution in the start handler, loop
// seed through RAM port B, first music id + queue command
// substituted; attract, continue and join are untouched,
// and rank derives from the seeded area/loop in the
// program itself. See fireshark_stage.v.
wire fs_subst;
wire [15:0] fs_subst_data;
wire fs_b_req;
wire [13:0] fs_b_addr;
wire [15:0] fs_b_data;
fireshark_stage u_fireshark_stage(
    .clk           ( clk_sys                  ),
    .rst           ( reset                    ),
    .en            ( pcb == pcb_fire_shark    ),
    .fs_1p         ( fs_1p                    ),
    .stage         ( start_stage              ),
    .loop_sel      ( start_loop               ),
    .cpu_a         ( cpu_a[23:1]              ),
    .cpu_cen       ( clk_10M                  ),
    .ram_word_wr   ( ram_word_wr              ),
    .cpu_din       ( cpu_dout                 ),
    .subst         ( fs_subst                 ),
    .subst_data    ( fs_subst_data            ),
    .in_game       ( fireshark_in_game        ),
    .b_req         ( fs_b_req                 ),
    .b_addr        ( fs_b_addr                ),
    .b_data        ( fs_b_data                )
);
// Vimana Start Stage / Start Loop (Syl, 2026-12-26):
// scroll boundary + loop seeded through RAM port B on
// the start handler's flag write; attract, continue and
// join are untouched, rank/music derive from the seeded
// words in the program itself. See vimana_stage.v.
wire vm_b_req;
wire [13:0] vm_b_addr;
wire [15:0] vm_b_data;
wire vm_b_ack;
vimana_stage u_vimana_stage(
    .clk           ( clk_sys                  ),
    .rst           ( reset                    ),
    .en            ( pcb == pcb_vimana        ),
    .stage         ( start_stage[2:0]         ),
    .loop_sel      ( start_loop               ),
    .cpu_cen       ( clk_10M                  ),
    .ram_word_wr   ( ram_word_wr              ),
    .cpu_a         ( cpu_a[23:1]              ),
    .cpu_dout      ( cpu_dout                 ),
    .b_req         ( vm_b_req                 ),
    .b_addr        ( vm_b_addr                ),
    .b_data        ( vm_b_data                ),
    .b_ack         ( vm_b_ack                 ),
    .in_game       ( vimana_in_game           )
);
// Demon's World Start Stage (Syl, 2026-12-26): handler
// store substitution (Sets 3-5 checkpoint/area/music,
// Sets 1-2 music) plus a port-B checkpoint seed on
// Sets 1-2; attract, continue and join are untouched.
// See demonsworld_stage.v.
wire dw_subst;
wire [15:0] dw_subst_data;
wire dw_b_req;
wire [13:0] dw_b_addr;
wire [15:0] dw_b_data;
wire dw_b_ack;
demonsworld_stage u_demonsworld_stage(
    .clk           ( clk_sys                  ),
    .rst           ( reset                    ),
    .en            ( pcb == pcb_demons_world  ),
    .is_345        ( dw_345                   ),
    .stage         ( start_stage              ),
    .cpu_cen       ( clk_10M                  ),
    .ram_wr        ( ram_cs & !cpu_rw & !cpu_lds_n ),
    .ram_word_wr   ( ram_word_wr              ),
    .cpu_a         ( cpu_a[23:1]              ),
    .cpu_dout      ( cpu_dout                 ),
    .subst         ( dw_subst                 ),
    .subst_data    ( dw_subst_data            ),
    .b_req         ( dw_b_req                 ),
    .b_addr        ( dw_b_addr                ),
    .b_data        ( dw_b_data                ),
    .b_ack         ( dw_b_ack                 ),
    .in_game       ( demonsworld_in_game      )
);
wire [15:0] ram_data_in = dw_subst ? dw_subst_data :
                          fs_subst ? fs_subst_data :
                          oz_subst ? oz_subst_data :
                          hf_subst ? hf_subst_data :
                          zw_subst ? zw_subst_data :
                          weapon_subst ? weapon_subst_data :
                          stage_subst ? start_area :
                          intro_subst ? 16'd0 :
                          launch_subst ? 16'h0001 : cpu_dout;
// Port B: 1 = loop word, 2 = rank P1, 3 = rank P2 (Loop 2+ only),
// 4 = current music 0x081d30 (Stage 2+ only, see intro above).
// The Weapon live switch shares port B for its one pending-
// weapon write (0x081840, RAM offset word 0x0c20); the Stage
// sequencer keeps priority and the weapon request waits.
wire        stage_b_wr = (stage_bseq == 3'd1) ||
                         ((stage_bseq == 3'd2 || stage_bseq == 3'd3) &&
                          start_loop != 2'd0) ||
                         (stage_bseq == 3'd4 && start_stage[2:0] != 3'd0);
wire [13:0] stage_b_addr = (stage_bseq == 3'd1) ? 14'h0e8f :
                           (stage_bseq == 3'd2) ? 14'h0e91 :
                           (stage_bseq == 3'd4) ? 14'h0e98 : 14'h0eb2;
wire [15:0] stage_b_data = (stage_bseq == 3'd1) ?
                           {14'd0, start_loop} :
                           (stage_bseq == 3'd4) ? start_music :
                           16'h0018;
assign      weapon_live_ack = weapon_live_req && !stage_b_wr &&
                              stage_bseq == 3'd0;
// Out Zone's port-B seed sequence shares the port the same
// way; it only ever runs on pcb 2, where neither Truxton
// sequencer can be active, but the priority is explicit.
assign      oz_b_ack    = oz_b_req && !stage_b_wr &&
                          stage_bseq == 3'd0 && !weapon_live_ack;
// Fire Shark's loop seed shares port B the same way; it
// only ever runs on pcb 5, where no other sequencer can be
// active, but the priority is explicit. Its request is a
// fixed one/two-cycle pulse after the area substitution,
// while the CPU is still in the start handler, so it does
// not wait for an ack.
// Vimana's seed sequence and Demon's World's Sets 1-2
// checkpoint seed share port B the same way; each only
// runs on its own pcb. The Demon's World seed also needs
// the DSP inactive, since port B is muxed to the DSP host
// segment on that board (below); the DSP is boot
// protection only, so by title time it is always idle,
// and the request simply waits if it ever were not.
assign      vm_b_ack    = vm_b_req && !stage_b_wr &&
                          stage_bseq == 3'd0 && !weapon_live_ack &&
                          !oz_b_ack && !fs_b_req;
assign      dw_b_ack    = dw_b_req && !dsp_active &&
                          !stage_b_wr && stage_bseq == 3'd0 &&
                          !weapon_live_ack && !oz_b_ack &&
                          !fs_b_req && !vm_b_ack;
wire        port_b_wr   = stage_b_wr || weapon_live_ack ||
                          oz_b_ack || fs_b_req || vm_b_ack ||
                          dw_b_ack;
wire [13:0] port_b_addr = weapon_live_ack ? 14'h0c20 :
                          oz_b_ack ? oz_b_addr :
                          fs_b_req ? fs_b_addr :
                          vm_b_ack ? vm_b_addr :
                          dw_b_ack ? dw_b_addr :
                          stage_b_addr;
wire [15:0] port_b_data = weapon_live_ack ? weapon_live_data :
                          oz_b_ack ? oz_b_data :
                          fs_b_req ? fs_b_data :
                          vm_b_ack ? vm_b_data :
                          dw_b_ack ? dw_b_data :
                          stage_b_data;

// main 68k ram low
dual_port_ram #(.LEN(16384), .DATA_WIDTH(8))    ram16kx8_L (
    .clock_a ( clk_10M ),
    .address_a ( cpu_a[14:1] ),
    .wren_a ( !cpu_rw & ram_cs & !cpu_lds_n & !cpu_halt_by_dsp ),
    .data_a ( ram_data_in[7:0] ),
    .q_a (  ram_dout[7:0] ),
    // Port B is shared: Truxton Stage Select loop/rank/music
    // and Weapon live writes, or the Demon's World DSP host
    // segment 3 (dw8).
    // The two never run on the same board.
    .clock_b ( clk_sys ),
    .address_b ( (dw8 && !dw_b_ack) ? shared_dsp_ram_addr : port_b_addr ),
    .wren_b ( (dw8 && !dw_b_ack) ? shared_dsp_ram_w : port_b_wr ),
    .data_b ( (dw8 && !dw_b_ack) ? shared_dsp_ram_din[7:0] : port_b_data[7:0] ),
    .q_b ( shared_dsp_ram_dout[7:0] )
    );

// main 68k ram high
dual_port_ram #(.LEN(16384), .DATA_WIDTH(8))     ram16kx8_H (
    .clock_a ( clk_10M ),
    .address_a ( cpu_a[14:1] ),
    .wren_a ( !cpu_rw & ram_cs & !cpu_uds_n & !cpu_halt_by_dsp ),
    .data_a ( ram_data_in[15:8] ),
    .q_a (  ram_dout[15:8] ),
    .clock_b ( clk_sys ),
    .address_b ( (dw8 && !dw_b_ack) ? shared_dsp_ram_addr : port_b_addr ),
    .wren_b ( (dw8 && !dw_b_ack) ? shared_dsp_ram_w : port_b_wr ),
    .data_b ( (dw8 && !dw_b_ack) ? shared_dsp_ram_din[15:8] : port_b_data[15:8] ),
    .q_b ( shared_dsp_ram_dout[15:8] )
);


//wire [15:0] z80_shared_addr = z80_addr - 16'h8000;
//wire [23:0] m68k_shard_addr = cpu_a    - 24'h040000;

// z80 and 68k shared ram; on Fire Shark (no shared RAM, the 68k
// side is dead) this is purely the sound CPU's 32 KB work RAM.
// 32k: for the other games the z80 window 0x8000-0x87ff maps to
// addresses 0x000-0x7ff under both [11:0] and [14:0], and the 68k
// side addressing is unchanged, so enlarging it is inert there.
dual_port_ram #(.LEN(32768), .DATA_WIDTH(8))  shared_ram (
    .clock_a ( clk_10M ),
    .address_a ( cpu_a[12:1] ),
    .wren_a ( shared_ram_cs & !cpu_rw & !cpu_lds_n),
    .data_a ( cpu_dout[7:0] ),
    .q_a ( cpu_shared_dout[7:0] ),

    .clock_b ( clk_3_5M ),  // z80 clock is 3.5M
    .address_b ( z80_addr[14:0] ),
    .data_b ( z80_dout ),
    .wren_b ( sound_ram_1_cs & ~z80_wr_n ),
    .q_b ( z80_shared_dout )
);

reg [11:0] sprite_rb_addr;
wire [15:0] sprite_rb_dout;

dual_port_ram #(.LEN(4096), .DATA_WIDTH(8)) sprite_ram_rb_l (
    .clock_a ( clk_10M ),
    .address_a ( cpu_a[12:1] ),
    .wren_a ( sprite_ram_cs & !cpu_rw & !cpu_lds_n),
    .data_a ( cpu_dout[7:0] ),
    .q_a ( sprite_rb_dout[7:0] ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_rb_addr ),
    .wren_b ( 0 ),
    .q_b ( sprite_rb_dout[7:0] )
);

dual_port_ram #(.LEN(4096), .DATA_WIDTH(8)) sprite_ram_rb_h (
    .clock_a ( clk_10M ),
    .address_a ( cpu_a[12:1] ),
    .wren_a ( sprite_ram_cs & !cpu_rw & !cpu_uds_n),
    .data_a ( cpu_dout[15:8] ),
    .q_a ( cpu_shared_dout[15:8] ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_rb_addr ),
    .wren_b ( 0 ),
    .q_b ( sprite_rb_dout[15:8] )
);

// The SDRAM controller (sdram.vhd) sits OUTSIDE this module; the
// sdram_* signals below are the module ports (Mission 3 section 7.1).

wire        prog_cache_rom_cs;
wire [22:0] prog_cache_addr;
wire [15:0] prog_cache_data;
wire        prog_cache_valid;

wire [15:0] prog_rom_data;
wire        prog_rom_data_valid;

reg         tile_rom_cs;
reg  [17:0] tile_rom_addr;
wire [31:0] tile_rom_data;
wire        tile_rom_data_valid;

wire        tile_cache_cs;
wire [17:0] tile_cache_addr;
wire [31:0] tile_cache_data;
wire        tile_cache_valid;

reg  [31:0] tile_data;

wire        sprite_rom_cs;
// 18 bits (vimana uses 19): valid sprite word addresses are
// <0x20000 on every game incl. Fire Shark (gfx2 = 512 KB), so
// bit 18 only matters for garbage indices >=0x4000, which wrap
// into real gfx instead of reading the FF pad. Documented
// prototype deviation; widening would also change the parity
// bench's segment_sprite netlist geometry.
wire [17:0] sprite_rom_addr;
wire [31:0] sprite_rom_data;
wire        sprite_rom_data_valid;

reg  [31:0] sprite_data;

wire [15:0] sound_rom_1_addr;
wire  [7:0] sound_rom_1_data;
wire        sound_rom_1_data_valid;

// sdram priority based rom controller
// is a oe needed?
rom_controller rom_controller
(
    .reset(reset),
    .pcb(pcb),

    // clock
    .clk(clk_sys),

    // program ROM interface
    .prog_rom_cs(prog_cache_rom_cs),
    .prog_rom_oe(1),
    .prog_rom_addr(prog_cache_addr),
    .prog_rom_data(prog_cache_data),
    .prog_rom_data_valid(prog_cache_valid),

    // character ROM interface
    .tile_rom_cs(tile_cache_cs),
    .tile_rom_oe(1),
    .tile_rom_addr(tile_cache_addr),
    .tile_rom_data(tile_cache_data),
    .tile_rom_data_valid(tile_cache_valid),


    // sprite ROM interface
    .sprite_rom_cs(sprite_rom_cs),
    .sprite_rom_oe(1),
    .sprite_rom_addr(sprite_rom_addr),
    .sprite_rom_data(sprite_rom_data),
    .sprite_rom_data_valid(sprite_rom_data_valid),

    // sound ROM #1 interface
    .sound_rom_1_cs(sound_rom_1_cs),
    .sound_rom_1_oe(1),
    .sound_rom_1_addr(z80_addr),
    .sound_rom_1_data(sound_rom_1_data),
    .sound_rom_1_data_valid(sound_rom_1_data_valid),

    // IOCTL interface
    .ioctl_addr(ioctl_addr),
    .ioctl_data(ioctl_dout),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_download(ioctl_download),

    // SDRAM interface
    .sdram_addr(sdram_addr),
    .sdram_data(sdram_data),
    .sdram_we(sdram_we),
    .sdram_req(sdram_req),
    .sdram_ack(sdram_ack),
    .sdram_valid(sdram_valid),
    .sdram_q(sdram_q)
);


cache prog_cache
(
    .reset(reset),
    .clk(clk_sys),

    // client
    .cache_req(prog_rom_cs),
    .cache_addr(cpu_a[23:1]),
    .cache_valid(prog_rom_data_valid),
    .cache_data(prog_rom_data),

    // to rom controller
    .rom_req(prog_cache_rom_cs),
    .rom_addr(prog_cache_addr),
    .rom_valid(prog_cache_valid),
    .rom_data(prog_cache_data)
);

tile_cache tile_cache
(
    .reset(reset),
    .clk(clk_sys),

    // client
    .cache_req(tile_rom_cs),
    .cache_addr(tile_rom_addr),
    .cache_data(tile_rom_data),
    .cache_valid(tile_rom_data_valid),

    // to rom controller
    .rom_req(tile_cache_cs),
    .rom_addr(tile_cache_addr),
    .rom_data(tile_cache_data),
    .rom_valid(tile_cache_valid)
);

endmodule


module cc_shifter
(
    input clk_out,
    input i,
    output o
);

// We use a two-stages shift-register to synchronize SignalIn_clkA to the clkB clock domain
reg [1:0] r;

assign o = r[1];    // new signal synchronized to (=ready to be used in) clkB domain

always @(posedge clk_out) begin
    r[0] <= i;
    r[1] <= r[0];    // notice that we use clkB
end

endmodule


