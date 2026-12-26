//============================================================================
// truxton_adapter -- glue between jtframe_pocket_base and toaplan_v1.
//
// Jalon 2 state: SKELETON WIRING ONLY. The connections below follow the
// Mission 7 architecture (sections 3.4 and 3.7) but nothing here is
// functionally validated yet:
//  - the ioctl index translation (slot 1 -> index 0) and the
//    prog_rdy = sdram_ack wiring are in place; prog_we in the top is
//    the SDRAM write-request pulse (core_sdram_we & core_sdram_req),
//    not the ROM-session level -- the level deadlocked the download
//    serializer on hardware (2026-12-24, stale previous-core frame);
//  - the input/DIP/status routing follows the MRA bit layout, but the
//    input matrix and DIP behaviour are validated at Jalon 6.
//
// Syl's Jalon 2 decisions applied here: Swap P1/P2, Turbo 68k and
// Scroll-debug are NOT exposed in v1 (tied to 0, the parity scenario);
// status19 and the sync offsets/widths are tied to 0 as well.
//============================================================================
module truxton_adapter(
    // ---- from jtframe_pocket_base ----
    input  wire [25:0] base_ioctl_addr,
    input  wire [ 7:0] base_ioctl_dout,
    input  wire        base_ioctl_wr,
    input  wire        base_ioctl_rom,    // dataslot id == 1 (ROM)
    input  wire        base_ioctl_ram,    // dataslot id == 2 (NVRAM)
    input  wire        base_ioctl_cart,   // dataslot id == 4
    input  wire        base_ioctl_lock,   // dataslot id == 17
    input  wire        base_ioctl_cheat,  // dataslot id == 16
    input  wire        base_rst_req,      // host/DIP-change reset request
    input  wire [31:0] dipsw,
    input  wire [63:0] status,
    input  wire [17:0] core_mod,
    input  wire [15:0] joystick1,
    input  wire [15:0] joystick2,
    input  wire [ 3:0] but_start,
    input  wire [ 3:0] but_coin,
    // ---- from the SDRAM controller ----
    input  wire        sdram_ack,
    // ---- to jtframe_pocket_base ----
    output wire        prog_rdy,
    // ---- to toaplan_v1 ----
    output wire        core_reset,
    output wire        core_ioctl_download,
    output wire        core_ioctl_wr,
    output wire [24:0] core_ioctl_addr,
    output wire [ 7:0] core_ioctl_dout,
    output wire [15:0] core_ioctl_index,
    output wire [15:0] joy0,
    output wire [15:0] joy1,
    output wire [ 7:0] sw0,
    output wire [ 7:0] sw1,
    output wire [ 7:0] sw2,
    output wire [ 3:0] pcb,
    output wire        samesame_1p,
    output wire        zw_1p,
    output wire        hf_1p,
    output wire        dw_345,
    output wire        turbo_68k,
    output wire [ 1:0] opl2_volume,
    output wire        swap_p1p2,
    output wire        scroll_debug,
    output wire        status19,
    output wire [ 3:0] hs_offset,
    output wire [ 3:0] vs_offset,
    output wire [ 3:0] hs_width,
    output wire [ 3:0] vs_width
);

// --- Download path -----------------------------------------------------
// base presents the ROM dataslot (id 1); rom_controller inside
// toaplan_v1 expects the MiSTer convention, index 0. The index is only
// sampled while ioctl_download is high, so it is simply tied to 0.
assign core_ioctl_download = base_ioctl_rom;
assign core_ioctl_wr       = base_ioctl_wr;
assign core_ioctl_addr     = base_ioctl_addr[24:0];
assign core_ioctl_dout     = base_ioctl_dout;
assign core_ioctl_index    = 16'd0;

// prog_rdy: the controller's ack pulse answers the prog_we write
// request pulse from the top (see truxton_top.v); bytes 0-2 of each
// host word advance on base's serializer timeout meanwhile.
assign prog_rdy = sdram_ack;

// --- Reset composition -------------------------------------------------
// Mirrors the original emu composition RESET | status[0] |
// (ioctl_download & !ioctl_index): base's rst_req covers the host
// reset request and DIP-change resets (jtframe_pocket_cfg), the ROM
// dataslot session itself holds the game in reset exactly like the
// original download term (base_ioctl_rom clears when the host ends
// the session, down_index=8'hff in jtframe_pocket_cmd), and any other
// dataslot session does too. status[0] has no Pocket source in v1.
// The download term was missing in the first prototype: the CPU could
// run on a partial ROM and the segment caches were never invalidated
// after the load.
assign core_reset = base_rst_req | base_ioctl_rom | base_ioctl_ram |
                    base_ioctl_cart | base_ioctl_lock | base_ioctl_cheat;

// --- DIP switches and board select -------------------------------------
assign sw0 = dipsw[7:0];    // DSWA
assign sw1 = dipsw[15:8];   // DSWB
assign sw2 = dipsw[23:16];  // TJUMP (bits [3:0] used)
// Game select per instance (Syl, 2026-12-24: core renamed Toaplan
// V1, Out Zone next after Truxton). The PCB id rides in MOD bits
// 7:4, written per instance JSON (memory_writes 0xf9000000): jtframe
// reserves bits 6:4 for LVBL/LHBL black-frame removal, but this
// top ties black_frame off and drives rotation manually from MOD
// bits 0/2, so nothing here consumes 7:4 -- if a future base update
// starts consuming them, move the game id elsewhere. The vendored
// jtframe_pocket_cfg passes MOD bit 7 through for this widening;
// existing instances have bit 7 = 0, so ids 0-7 are unchanged.
// Ids: 0 Zero Wing, 1 Out Zone conversion, 2 Out Zone, 3 Hellfire,
// 4 Truxton, 5 Fire Shark, 6 Vimana, 7 Rally Bike, 8 Demon's World. MOD low byte per game: bit 0
// vertical, bit 2 rotation-sense xor, bits 7:4 pcb -- Truxton
// 0x45, Out Zone 0x25, Fire Shark 0x55, Vimana 0x65,
// Rally Bike 0x75 (all vertical, unity
// volume 0x80 above), Hellfire 0x30 and Demon's World 0x80
// and Zero Wing 0x00 (horizontal). MOD bit 3 is the Same! 1P
// flag below, not part of the pcb id.
assign pcb = core_mod[7:4];
// Same! Same! Same! 1P set (Syl, 2026-12-25): MOD bit 3 flags
// the one Fire Shark alternative whose player struct sits at a
// different RAM address, so the smart-Turbo red-weapon snoop
// (fireshark_red) watches the right word. Instance MOD 0x805d
// instead of 0x8055 (pocket/package.py); bit 3 is otherwise
// unused by this top (bits 0/2 rotation, 7:4 pcb, 15:8 volume).
assign samesame_1p = core_mod[3] & (pcb == 4'd5);
// Zero Wing 1P set (Syl, 2026-12-26): MOD bit 3 likewise
// flags the alternative whose RAM layout differs (Start
// Stage/Loop substitution addresses, zerowing_stage.v).
// Instance MOD 0x8008; the 2P set keeps 0x8000.
assign zw_1p = core_mod[3] & (pcb == 4'd0);
// Hellfire 1P set (Syl, 2026-12-26): MOD bit 3 likewise
// flags the alternative whose RAM layout differs (Start
// Stage/Loop substitution addresses, hellfire_stage.v).
// Instance MOD 0x8038; the 2P set keeps 0x8030.
assign hf_1p = core_mod[3] & (pcb == 4'd3);
// Demon's World Sets 3-5 (Syl, 2026-12-26): MOD bit 3 likewise
// flags the sets whose start handler stores its own checkpoint
// (Start Stage substitution addresses, demonsworld_stage.v).
// Instance MOD 0x8088; Sets 1-2 keep 0x8080.
assign dw_345 = core_mod[3] & (pcb == 4'd8);

// --- Reduced status -----------------------------------------------------
assign opl2_volume  = status[44:43];
assign turbo_68k    = 1'b0;   // not exposed in v1 (Syl, Jalon 2)
assign swap_p1p2    = 1'b0;   // not exposed in v1 (Syl, Jalon 2)
assign scroll_debug = 1'b0;   // not exposed in v1 (Syl, Jalon 2)
assign status19     = 1'b0;   // refresh_mod frozen at 0
assign hs_offset    = 4'd0;
assign vs_offset    = 4'd0;
assign hs_width     = 4'd0;
assign vs_width     = 4'd0;

// --- Joysticks (MiSTer layout, Mission 7 section 3.7) -------------------
// joy[7:0] = directions + buttons (identical in both formats),
// [8] Start1, [9] Start2, [10] Coin A, [11] Coin B, [12] Pause
// (tied 0 here: Pocket-menu pause is the top level's osd_shown ->
// pause_request path, not a joystick toggle).
assign joy0 = { 3'b000, 1'b0, but_coin[1], but_coin[0],
                but_start[1], but_start[0], joystick1[7:0] };
assign joy1 = { 8'b0000_0000, joystick2[7:0] };

endmodule
