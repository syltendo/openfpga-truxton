//

module chip_select
(
    input  [3:0] pcb,

    input [23:0] cpu_a,
    input        cpu_as_n,

    input [15:0] z80_addr,
    input        MREQ_n,
    input        IORQ_n,

    // M68K selects
    output       prog_rom_cs,
    output       ram_cs,
    output       scroll_ofs_x_cs,
    output       scroll_ofs_y_cs,
    output       frame_done_cs,
    output       int_en_cs,
    output       crtc_cs,
    output       tile_ofs_cs,
    output       tile_attr_cs,
    output       tile_num_cs,
    output       scroll_cs,
    output       shared_ram_cs,
    output       vblank_cs,
    output       tile_palette_cs,
    output       bcu_flip_cs,
    output       sprite_palette_cs,
    output       sprite_ofs_cs,
    output       sprite_cs,
    output       sprite_size_cs,
    output       sprite_ram_cs,
    output       fcu_flip_cs,
    output       reset_z80_cs,
    output       dsp_ctrl_cs, // Demon's World only; 0 elsewhere

    // M68K selects, Fire Shark (TP-017) only: inputs/DIPs are read
    // by the 68k, and the sound CPU is fed through a latch instead
    // of shared RAM (va7deo vimana, pcb_samesame). Tied to 0 for
    // every other pcb.
    output       m68k_p1_cs,
    output       m68k_p2_cs,
    output       m68k_dswa_cs,
    output       m68k_dswb_cs,
    output       m68k_system_cs,
    output       m68k_tjump_cs,
    output       sound_latch_w_cs,

    // Z80 selects
    output       z80_p1_cs,
    output       z80_p2_cs,
    output       z80_dswa_cs,
    output       z80_dswb_cs,
    output       z80_system_cs,
    output       z80_tjump_cs,
    output       z80_sound0_cs,
    output       z80_sound1_cs,
    // Z80 ports, Fire Shark only (sound latch handshake)
    output       z80_sound_status_cs,
    output       z80_sound_latch_r_cs,
    output       z80_sound_done_cs,

    // other params
    output reg [15:0] scroll_y_offset
);

localparam pcb_zero_wing     = 0;
localparam pcb_out_zone_conv = 1;
localparam pcb_out_zone      = 2;
localparam pcb_hellfire      = 3;
localparam pcb_truxton       = 4;
localparam pcb_fire_shark    = 5;
localparam pcb_vimana        = 6;
localparam pcb_rally_bike    = 7;
localparam pcb_demons_world  = 8;

function m68k_cs;
        input [23:0] base_address;
        input  [7:0] width;
begin
    m68k_cs = ( cpu_a >> width == base_address >> width ) & !cpu_as_n;
end
endfunction

function z80_cs;
        input [7:0] address_lo;
begin
    z80_cs = ( IORQ_n == 0 && z80_addr[7:0] == address_lo );
end
endfunction

always @(*) begin
    // Defaults first: every select is assigned for every pcb, so an
    // unimplemented/reserved id cannot latch a stale select. Cases
    // below override the selects their board actually decodes.
    prog_rom_cs          = 0;
    ram_cs               = 0;
    scroll_ofs_x_cs      = 0;
    scroll_ofs_y_cs      = 0;
    frame_done_cs        = 0;
    int_en_cs            = 0;
    crtc_cs              = 0;
    tile_ofs_cs          = 0;
    tile_attr_cs         = 0;
    tile_num_cs          = 0;
    scroll_cs            = 0;
    shared_ram_cs        = 0;
    vblank_cs            = 0;
    tile_palette_cs      = 0;
    bcu_flip_cs          = 0;
    sprite_palette_cs    = 0;
    sprite_ofs_cs        = 0;
    sprite_cs            = 0;
    sprite_size_cs       = 0;
    sprite_ram_cs        = 0;
    fcu_flip_cs          = 0;
    reset_z80_cs         = 0;
    dsp_ctrl_cs          = 0;
    m68k_p1_cs           = 0;
    m68k_p2_cs           = 0;
    m68k_dswa_cs         = 0;
    m68k_dswb_cs         = 0;
    m68k_system_cs       = 0;
    m68k_tjump_cs        = 0;
    sound_latch_w_cs     = 0;
    z80_p1_cs            = 0;
    z80_p2_cs            = 0;
    z80_dswa_cs          = 0;
    z80_dswb_cs          = 0;
    z80_system_cs        = 0;
    z80_tjump_cs         = 0;
    z80_sound0_cs        = 0;
    z80_sound1_cs        = 0;
    z80_sound_status_cs  = 0;
    z80_sound_latch_r_cs = 0;
    z80_sound_done_cs    = 0;

    if (pcb == pcb_zero_wing || pcb == pcb_hellfire ||
        pcb == pcb_demons_world || pcb == pcb_rally_bike) begin
        scroll_y_offset = 16;
    end else begin
        scroll_y_offset = 0;
    end


    // Setup lines depending on pcb
    case (pcb)
        pcb_out_zone_conv, pcb_zero_wing: begin
            prog_rom_cs       = m68k_cs( 'h000000, 19 );

            ram_cs            = m68k_cs( 'h080000, 15 );

            scroll_ofs_x_cs   = m68k_cs( 'h0c0000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h0c0002,  1 );
            fcu_flip_cs       = m68k_cs( 'h0c0006,  1 );

            vblank_cs         = m68k_cs( 'h400000,  1 );
            int_en_cs         = m68k_cs( 'h400002,  1 );
            crtc_cs           = m68k_cs( 'h400008,  3 );

            tile_palette_cs   = m68k_cs( 'h404000, 11 );
            sprite_palette_cs = m68k_cs( 'h406000, 11 );

            shared_ram_cs     = m68k_cs( 'h440000, 12 );

            bcu_flip_cs       = m68k_cs( 'h480000,  1 );
            tile_ofs_cs       = m68k_cs( 'h480002,  1 );
            tile_attr_cs      = m68k_cs( 'h480004,  1 );
            tile_num_cs       = m68k_cs( 'h480006,  1 );
            scroll_cs         = m68k_cs( 'h480010,  4 );

            frame_done_cs     = m68k_cs( 'h4c0000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h4c0002,  1 );
            sprite_cs         = m68k_cs( 'h4c0004,  1 );
            sprite_size_cs    = m68k_cs( 'h4c0006,  1 );

            reset_z80_cs      = 0;

            z80_p1_cs         = z80_cs( 8'h00 );
            z80_p2_cs         = z80_cs( 8'h08 );
            z80_dswa_cs       = z80_cs( 8'h20 );
            z80_dswb_cs       = z80_cs( 8'h28 );
            z80_system_cs     = z80_cs( 8'h80 );
            z80_tjump_cs      = z80_cs( 8'h88 );
            z80_sound0_cs     = z80_cs( 8'ha8 );
            z80_sound1_cs     = z80_cs( 8'ha9 );

            sprite_ram_cs        = 0;
            m68k_p1_cs           = 0;
            m68k_p2_cs           = 0;
            m68k_dswa_cs         = 0;
            m68k_dswb_cs         = 0;
            m68k_system_cs       = 0;
            m68k_tjump_cs        = 0;
            sound_latch_w_cs     = 0;
            z80_sound_status_cs  = 0;
            z80_sound_latch_r_cs = 0;
            z80_sound_done_cs    = 0;
        end

        pcb_out_zone: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );

            frame_done_cs     = m68k_cs( 'h100000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h100002,  1 );
            sprite_cs         = m68k_cs( 'h100004,  1 );
            sprite_size_cs    = m68k_cs( 'h100006,  1 );

            shared_ram_cs     = m68k_cs( 'h140000, 12 );

            tile_ofs_cs       = m68k_cs( 'h200002,  1 );
            tile_attr_cs      = m68k_cs( 'h200004,  1 );
            tile_num_cs       = m68k_cs( 'h200006,  1 );
            bcu_flip_cs       = m68k_cs( 'h200000,  1 );
            scroll_cs         = m68k_cs( 'h200010,  4 );

            ram_cs            = m68k_cs( 'h240000, 14 );

            vblank_cs         = m68k_cs( 'h300000,  1 );
            int_en_cs         = m68k_cs( 'h300002,  1 );
            crtc_cs           = m68k_cs( 'h300008,  3 );

            tile_palette_cs   = m68k_cs( 'h304000, 11 );
            sprite_palette_cs = m68k_cs( 'h306000, 11 );

            scroll_ofs_x_cs   = m68k_cs( 'h340000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h340002,  1 );
            fcu_flip_cs       = m68k_cs( 'h340006,  1 );

            reset_z80_cs      = 0;

            z80_p1_cs         = z80_cs( 8'h14 );
            z80_p2_cs         = z80_cs( 8'h18 );
            z80_dswa_cs       = z80_cs( 8'h08 );
            z80_dswb_cs       = z80_cs( 8'h0c );
            z80_system_cs     = z80_cs( 8'h10 );
            z80_tjump_cs      = z80_cs( 8'h1c );
            z80_sound0_cs     = z80_cs( 8'h00 );
            z80_sound1_cs     = z80_cs( 8'h01 );

            sprite_ram_cs        = 0;
            m68k_p1_cs           = 0;
            m68k_p2_cs           = 0;
            m68k_dswa_cs         = 0;
            m68k_dswb_cs         = 0;
            m68k_system_cs       = 0;
            m68k_tjump_cs        = 0;
            sound_latch_w_cs     = 0;
            z80_sound_status_cs  = 0;
            z80_sound_latch_r_cs = 0;
            z80_sound_done_cs    = 0;
        end

        pcb_hellfire: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );

            ram_cs            = m68k_cs( 'h040000, 15 );

            shared_ram_cs     = m68k_cs( 'h0c0000, 12 );

            vblank_cs         = m68k_cs( 'h080000,  1 );
            int_en_cs         = m68k_cs( 'h080002,  1 );
            crtc_cs           = m68k_cs( 'h080008,  3 );

            tile_palette_cs   = m68k_cs( 'h084000, 11 );
            sprite_palette_cs = m68k_cs( 'h086000, 11 );

            bcu_flip_cs       = m68k_cs( 'h100000,  1 );
            tile_ofs_cs       = m68k_cs( 'h100002,  1 );
            tile_attr_cs      = m68k_cs( 'h100004,  1 );
            tile_num_cs       = m68k_cs( 'h100006,  1 );
            scroll_cs         = m68k_cs( 'h100010,  4 );

            scroll_ofs_x_cs   = m68k_cs( 'h180000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h180002,  1 );
            fcu_flip_cs       = m68k_cs( 'h180006,  1 );
            reset_z80_cs      = m68k_cs( 'h180008,  1 );

            frame_done_cs     = m68k_cs( 'h140000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h140002,  1 );
            sprite_cs         = m68k_cs( 'h140004,  1 );
            sprite_size_cs    = m68k_cs( 'h140006,  1 );

            z80_p1_cs         = z80_cs( 8'h40 );
            z80_p2_cs         = z80_cs( 8'h50 );
            z80_dswa_cs       = z80_cs( 8'h00 );
            z80_dswb_cs       = z80_cs( 8'h10 );
            z80_system_cs     = z80_cs( 8'h60 );
            z80_tjump_cs      = z80_cs( 8'h20 );
            z80_sound0_cs     = z80_cs( 8'h70 );
            z80_sound1_cs     = z80_cs( 8'h71 );

            sprite_ram_cs        = 0;
            m68k_p1_cs           = 0;
            m68k_p2_cs           = 0;
            m68k_dswa_cs         = 0;
            m68k_dswb_cs         = 0;
            m68k_system_cs       = 0;
            m68k_tjump_cs        = 0;
            sound_latch_w_cs     = 0;
            z80_sound_status_cs  = 0;
            z80_sound_latch_r_cs = 0;
            z80_sound_done_cs    = 0;
        end

        pcb_truxton: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );
            ram_cs            = m68k_cs( 'h080000, 14 );

            frame_done_cs     = m68k_cs( 'h0c0000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h0c0002,  1 );
            sprite_cs         = m68k_cs( 'h0c0004,  1 );
            sprite_size_cs    = m68k_cs( 'h0c0006,  1 );

            shared_ram_cs     = m68k_cs( 'h180000, 12 );
            vblank_cs         = m68k_cs( 'h140000,  1 );
            int_en_cs         = m68k_cs( 'h140002,  1 );
            crtc_cs           = m68k_cs( 'h140008,  3 );
            tile_palette_cs   = m68k_cs( 'h144000, 11 );
            sprite_palette_cs = m68k_cs( 'h146000, 11 );

            bcu_flip_cs       = m68k_cs( 'h100000,  1 );
            tile_ofs_cs       = m68k_cs( 'h100002,  1 );
            tile_attr_cs      = m68k_cs( 'h100004,  1 );
            tile_num_cs       = m68k_cs( 'h100006,  1 );
            scroll_cs         = m68k_cs( 'h100010,  4 );

            scroll_ofs_x_cs   = m68k_cs( 'h1c0000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h1c0002,  1 );
            fcu_flip_cs       = m68k_cs( 'h1c0006,  1 );

            reset_z80_cs      = m68k_cs( 'h1d0000,  1 );

            z80_p1_cs         = z80_cs( 8'h00 );
            z80_p2_cs         = z80_cs( 8'h10 );
            z80_dswa_cs       = z80_cs( 8'h40 );
            z80_dswb_cs       = z80_cs( 8'h50 );
            z80_system_cs     = z80_cs( 8'h20 );
            z80_tjump_cs      = z80_cs( 8'h70 );
            z80_sound0_cs     = z80_cs( 8'h60 );
            z80_sound1_cs     = z80_cs( 8'h61 );

            sprite_ram_cs        = 0;
            m68k_p1_cs           = 0;
            m68k_p2_cs           = 0;
            m68k_dswa_cs         = 0;
            m68k_dswb_cs         = 0;
            m68k_system_cs       = 0;
            m68k_tjump_cs        = 0;
            sound_latch_w_cs     = 0;
            z80_sound_status_cs  = 0;
            z80_sound_latch_r_cs = 0;
            z80_sound_done_cs    = 0;
        end

        // Fire Shark / Same! Same! Same! (TP-017, from va7deo's
        // vimana core, pcb_samesame): inputs/DIPs are memory-mapped
        // for the 68k at 0x140000, there is no shared RAM, and the
        // sound CPU is fed through a latch + status/done handshake.
        // Every output is assigned in this case.
        pcb_fire_shark: begin
            prog_rom_cs       = m68k_cs( 'h000000, 19 );

            scroll_ofs_x_cs   = m68k_cs( 'h080000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h080002,  1 );
            fcu_flip_cs       = m68k_cs( 'h080006,  1 );

            ram_cs            = m68k_cs( 'h0c0000, 14 );

            vblank_cs         = m68k_cs( 'h100000,  1 );
            int_en_cs         = m68k_cs( 'h100002,  1 );
            crtc_cs           = m68k_cs( 'h100008,  3 );

            tile_palette_cs   = m68k_cs( 'h104000, 11 );
            sprite_palette_cs = m68k_cs( 'h106000, 11 );

            shared_ram_cs     = 0;

            m68k_p1_cs        = m68k_cs( 'h140000,  1 );
            m68k_p2_cs        = m68k_cs( 'h140002,  1 );
            m68k_dswa_cs      = m68k_cs( 'h140004,  1 );
            m68k_dswb_cs      = m68k_cs( 'h140006,  1 );
            m68k_system_cs    = m68k_cs( 'h140008,  1 );
            m68k_tjump_cs     = m68k_cs( 'h14000a,  1 );
            sound_latch_w_cs  = m68k_cs( 'h14000e,  1 );

            bcu_flip_cs       = m68k_cs( 'h180000,  1 );
            tile_ofs_cs       = m68k_cs( 'h180002,  1 );
            tile_attr_cs      = m68k_cs( 'h180004,  1 );
            tile_num_cs       = m68k_cs( 'h180006,  1 );
            scroll_cs         = m68k_cs( 'h180010,  4 );

            frame_done_cs     = m68k_cs( 'h1c0000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h1c0002,  1 );
            sprite_cs         = m68k_cs( 'h1c0004,  1 );
            sprite_size_cs    = m68k_cs( 'h1c0006,  1 );
            sprite_ram_cs     = 0;

            reset_z80_cs      = 0;

            z80_p1_cs         = 0;
            z80_p2_cs         = 0;
            z80_dswa_cs       = 0;
            z80_dswb_cs       = 0;
            z80_system_cs     = 0;
            z80_tjump_cs      = 0;
            z80_sound_status_cs  = z80_cs( 8'h63 );
            z80_sound0_cs     = z80_cs( 8'h80 );
            z80_sound1_cs     = z80_cs( 8'h81 );
            z80_sound_latch_r_cs = z80_cs( 8'ha0 );
            z80_sound_done_cs    = z80_cs( 8'hb0 );
        end

        // Vimana (TP-019, from va7deo's vimana core, pcb_vimana):
        // classic shared-RAM architecture like Zero Wing, but its
        // own 68k map (work RAM 32 KB at 0x480000, shared RAM
        // 0x440000, video regs 0x400000/0x4c0000) and Z80 ports
        // (inputs 0x80-0x83, DSWB 0x60 inverted, TJUMP 0x66
        // inverted with top bits set, OPL2 0x87/0x8f). No sound
        // latch: the HD647180 reads inputs itself. Every output
        // is assigned in this case.
        pcb_vimana: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );

            scroll_ofs_x_cs   = m68k_cs( 'h080000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h080002,  1 );
            fcu_flip_cs       = m68k_cs( 'h080006,  1 );

            frame_done_cs     = m68k_cs( 'h0c0000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h0c0002,  1 );
            sprite_cs         = m68k_cs( 'h0c0004,  1 );
            sprite_size_cs    = m68k_cs( 'h0c0006,  1 );

            vblank_cs         = m68k_cs( 'h400000,  1 );
            int_en_cs         = m68k_cs( 'h400002,  1 );
            crtc_cs           = m68k_cs( 'h400008,  3 );

            tile_palette_cs   = m68k_cs( 'h404000, 11 );
            sprite_palette_cs = m68k_cs( 'h406000, 11 );

            shared_ram_cs     = m68k_cs( 'h440000, 11 );

            ram_cs            = m68k_cs( 'h480000, 15 );

            bcu_flip_cs       = m68k_cs( 'h4c0000,  1 );
            tile_ofs_cs       = m68k_cs( 'h4c0002,  1 );
            tile_attr_cs      = m68k_cs( 'h4c0004,  1 );
            tile_num_cs       = m68k_cs( 'h4c0006,  1 );
            scroll_cs         = m68k_cs( 'h4c0010,  4 );

            sprite_ram_cs     = 0;
            reset_z80_cs      = 0;

            m68k_p1_cs           = 0;
            m68k_p2_cs           = 0;
            m68k_dswa_cs         = 0;
            m68k_dswb_cs         = 0;
            m68k_system_cs       = 0;
            m68k_tjump_cs        = 0;
            sound_latch_w_cs     = 0;
            z80_sound_status_cs  = 0;
            z80_sound_latch_r_cs = 0;
            z80_sound_done_cs    = 0;

            z80_dswb_cs       = z80_cs( 8'h60 );
            z80_tjump_cs      = z80_cs( 8'h66 );
            z80_p1_cs         = z80_cs( 8'h80 );
            z80_p2_cs         = z80_cs( 8'h81 );
            z80_dswa_cs       = z80_cs( 8'h82 );
            z80_system_cs     = z80_cs( 8'h83 );
            z80_sound0_cs     = z80_cs( 8'h87 );
            z80_sound1_cs     = z80_cs( 8'h8f );
        end

        // Demon's World / Horror Story (TP-016, pcb 8): horizontal,
        // Z80 inputs/DIPs, shared RAM, and the TMS32010 protection
        // DSP control register at 0xe0000a. Map follows va7deo's
        // demonswld chip select, cross-checked against the
        // consolidated Toaplan1 board-8 decode. Every output is
        // assigned (defaults above plus this case).
        pcb_demons_world: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );

            vblank_cs         = m68k_cs( 'h400000,  1 );
            int_en_cs         = m68k_cs( 'h400002,  1 );
            crtc_cs           = m68k_cs( 'h400008,  3 );

            tile_palette_cs   = m68k_cs( 'h404000, 11 );
            sprite_palette_cs = m68k_cs( 'h406000, 11 );

            shared_ram_cs     = m68k_cs( 'h600000, 12 );

            bcu_flip_cs       = m68k_cs( 'h800000,  1 );
            tile_ofs_cs       = m68k_cs( 'h800002,  1 );
            tile_attr_cs      = m68k_cs( 'h800004,  1 );
            // Upstream decodes this single address only (width 0);
            // preserve that instead of widening it silently.
            tile_num_cs       = m68k_cs( 'h800006,  0 );
            scroll_cs         = m68k_cs( 'h800010,  4 );

            frame_done_cs     = m68k_cs( 'hA00000,  1 );
            sprite_ofs_cs     = m68k_cs( 'hA00002,  1 );
            sprite_cs         = m68k_cs( 'hA00004,  1 );
            sprite_size_cs    = m68k_cs( 'hA00006,  1 );

            ram_cs            = m68k_cs( 'hC00000, 14 );

            scroll_ofs_x_cs   = m68k_cs( 'hE00000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'hE00002,  1 );
            fcu_flip_cs       = m68k_cs( 'hE00006,  1 );
            reset_z80_cs      = m68k_cs( 'hE00008,  1 );
            dsp_ctrl_cs       = m68k_cs( 'hE0000A,  1 );

            z80_p1_cs         = z80_cs( 8'h80 );
            z80_p2_cs         = z80_cs( 8'hC0 );
            z80_dswa_cs       = z80_cs( 8'hE0 );
            z80_dswb_cs       = z80_cs( 8'hA0 );
            z80_system_cs     = z80_cs( 8'h60 );
            z80_tjump_cs      = z80_cs( 8'h20 );
            z80_sound0_cs     = z80_cs( 8'h00 );
            z80_sound1_cs     = z80_cs( 8'h01 );
        end

        // Rally Bike / Dash Yarou (TP-012, from va7deo's
        // rallybike core): Truxton-like map, but sprite
        // attributes are a directly mapped 4 KB RAM at 0x0c0000
        // (no offset register, no frame_done/fcu regs), prog ROM
        // window is 512 KB and the Z80 reset latch sits at
        // 0x1c8000. Z80 ports identical to Truxton. Every output
        // is assigned in this case.
        pcb_rally_bike: begin
            prog_rom_cs       = m68k_cs( 'h000000, 19 );
            ram_cs            = m68k_cs( 'h080000, 14 );

            sprite_ram_cs     = m68k_cs( 'h0c0000, 12 );
            frame_done_cs     = 0;
            sprite_ofs_cs     = 0;
            sprite_cs         = 0;
            sprite_size_cs    = 0;
            fcu_flip_cs       = 0;

            bcu_flip_cs       = m68k_cs( 'h100000,  1 );
            tile_ofs_cs       = m68k_cs( 'h100002,  1 );
            tile_attr_cs      = m68k_cs( 'h100004,  1 );
            tile_num_cs       = m68k_cs( 'h100006,  1 );
            scroll_cs         = m68k_cs( 'h100010,  4 );

            vblank_cs         = m68k_cs( 'h140000,  1 );
            int_en_cs         = m68k_cs( 'h140002,  1 );
            crtc_cs           = m68k_cs( 'h140008,  3 );
            tile_palette_cs   = m68k_cs( 'h144000, 11 );
            sprite_palette_cs = m68k_cs( 'h146000, 11 );

            shared_ram_cs     = m68k_cs( 'h180000, 12 );

            scroll_ofs_x_cs   = m68k_cs( 'h1c0000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h1c0002,  1 );
            reset_z80_cs      = m68k_cs( 'h1c8000,  1 );

            m68k_p1_cs           = 0;
            m68k_p2_cs           = 0;
            m68k_dswa_cs         = 0;
            m68k_dswb_cs         = 0;
            m68k_system_cs       = 0;
            m68k_tjump_cs        = 0;
            sound_latch_w_cs     = 0;
            z80_sound_status_cs  = 0;
            z80_sound_latch_r_cs = 0;
            z80_sound_done_cs    = 0;

            z80_p1_cs         = z80_cs( 8'h00 );
            z80_p2_cs         = z80_cs( 8'h10 );
            z80_system_cs     = z80_cs( 8'h20 );
            z80_dswa_cs       = z80_cs( 8'h40 );
            z80_dswb_cs       = z80_cs( 8'h50 );
            z80_sound0_cs     = z80_cs( 8'h60 );
            z80_sound1_cs     = z80_cs( 8'h61 );
            z80_tjump_cs      = z80_cs( 8'h70 );
        end


        default:;
    endcase
end

endmodule
