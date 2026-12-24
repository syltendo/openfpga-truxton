///----------------------------------------------------------------------------
//
//  Copyright 2022 Darren Olafson
//
//  MiSTer Copyright (C) 2017 Sorgelig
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
//----------------------------------------------------------------------------


//    input tile_rom_cs,
//    input tile_rom_oe,
//    input  [19:0] tile_rom_addr,
//    output [31:0] tile_rom_data,
//    output tile_rom_data_valid,   
    
// Pocket fit note (2026-12-24): synchronous tag RAM, same change and
// rationale as cache.v (async-read tag array cost ~9.3k ALUTs here).
module tile_cache
(
    input reset,
    input clk,

    input cache_req,
    input [17:0] cache_addr,

    output cache_valid,
    output [31:0] cache_data,

    input  [31:0] rom_data,
    input  rom_valid,
    
    output reg rom_req,
    output reg [17:0] rom_addr
);


localparam ST_LOOKUP = 0;
localparam ST_WAIT   = 1;
localparam ST_FILL   = 2;
localparam ST_DONE   = 3;
localparam ST_SCRUB  = 4;

reg [2:0]   state = ST_SCRUB;
reg [9:0]   scrub_idx = 0;
reg [9:0]   idx_r;
reg         req_q = 0;
reg [17:0]  addr_q = 0;
reg         rom_valid_q = 0;

wire [9:0]  idx = cache_addr[9:0];
wire [8:0]  tag_dout;   // {valid, tag[17:10]}
wire        hit;

assign hit = req_q && cache_req && state == ST_LOOKUP &&
             tag_dout[8] && tag_dout[7:0] == addr_q[17:10];

// rom_valid_q pulses for one cycle after the ROM responds, then
// ST_DONE holds valid (and rom_data, via the segment's own latch)
// until the consumer drops its request. The hold matters: the 68k
// side only samples valid on clk_10M enables, so a one-cycle pulse
// at clk_sys rate can be missed entirely (found in simulation,
// CPU stuck on its first fetch). The async original held valid
// implicitly because rom_valid stayed up while rom_req was held.
assign cache_valid = hit || rom_valid_q || (state == ST_DONE && cache_req);
assign cache_data  = hit ? cache_dout : rom_data;

always @ (posedge clk) begin
    req_q  <= cache_req;
    addr_q <= cache_addr;
    rom_valid_q <= 0;
    if ( reset == 1 ) begin
        state     <= ST_SCRUB;
        scrub_idx <= 0;
        rom_req   <= 0;
    end else begin
        case ( state )
        ST_SCRUB: begin
            if ( scrub_idx == 10'd1023 ) begin
                state <= ST_LOOKUP;
            end else begin
                scrub_idx <= scrub_idx + 1'b1;
            end
        end
        ST_LOOKUP: begin
            rom_req <= 0;
            if ( req_q && cache_req && !hit ) begin
                idx_r    <= addr_q[9:0];
                rom_req  <= 1;
                rom_addr <= addr_q;
                state    <= ST_WAIT;
            end
        end
        ST_WAIT: begin
            if ( rom_valid == 1 ) begin
                cache_din   <= rom_data;
                rom_valid_q <= cache_req;
                state       <= ST_FILL;
            end
        end
        ST_FILL: begin
            state <= ST_DONE;
        end
        ST_DONE: begin
            if ( cache_req == 0 ) begin
                rom_req <= 0;
                state   <= ST_LOOKUP;
            end
        end
        default: state <= ST_SCRUB;
        endcase
    end
end

reg  [31:0] cache_din;
wire [31:0] cache_dout;

dual_port_ram #(.LEN(1024), .DATA_WIDTH(32)) cache_ram (
    .clock_a ( clk ),
    .address_a ( idx_r ),
    .wren_a ( state == ST_FILL ),
    .data_a ( cache_din ),
    .q_a (  ),

    .clock_b ( clk ),
    .address_b ( idx ),
    .wren_b ( 0 ),
    .q_b ( cache_dout )
    );

dual_port_ram #(.LEN(1024), .DATA_WIDTH(9)) tag_ram (
    .clock_a ( clk ),
    .address_a ( state == ST_SCRUB ? scrub_idx : idx_r ),
    .wren_a ( state == ST_SCRUB || state == ST_FILL ),
    .data_a ( state == ST_SCRUB ? 9'd0 : {1'b1, rom_addr[17:10]} ),
    .q_a (  ),

    .clock_b ( clk ),
    .address_b ( idx ),
    .wren_b ( 0 ),
    .q_b ( tag_dout )
    );


endmodule

