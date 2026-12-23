//
// L1 Data Cache
// Physically indexed, physically tagged data cache with a store queue
//
`include "z486_platform.svh"
module l1_cache #(
    // Four ways, 16 bytes per line. SET_BITS=7 gives the default 8KB data
    // cache (128 sets x 4 ways x 16 B); use 8 for 16KB.
    parameter integer SET_BITS = 7,
    parameter PROTECT_UMA_ROM = 0,
    parameter ENABLE_SHARED_MAILBOX = 0,
    // 1: a line fill requests the missing dword first and memory returns the
    // line's dwords in wrapping order from it (critical word first).
    parameter LINE_WRAP = 0
) (
    input         clk,
    input         reset,
    input   [2:0] ramin,       // P2i Lab (ramin): {1, the installed RAM: 16, 32, 64, 128 MB}: no line beyond it is kept (z486_pkg.sv)

    // CPU side — physical address request/response.
    input  [31:0] cpu_addr,    // physical byte address; the cache indexes off the
                               // page-offset bits [11:2] (translation-invariant,
                               // so available without the TLB result) and tags off
                               // [31:12], exactly like l1_icache
    input  [11:0] cpu_preread_offset, // untranslated low address for RAM preread
    input         cpu_preread_priority,// demand intent owns preread over VIPT probe
    input         cpu_store_yield,     // P2i Lab (spre): this store yields its preread to the probe
    input  [31:0] cpu_din,
    input  [31:0] cpu_din_live,        // P2i Lab (stdat): the late store data, taken with cpu_din_sel in place of cpu_din
    input         cpu_din_sel,
    input   [1:0] cpu_din_off,         // P2i Lab (stdat): the byte offset at which the data are placed, behind the register
    output [31:0] cpu_dout,
    input   [3:0] cpu_be,
    input         cpu_valid,
    input         cpu_valid_nf,        // P2i Lab (fsnf): cpu_valid, and a direct store that its segment check refuses (data_access.sv)
    input         cpu_write,
    input         cpu_uncacheable,
    output        cpu_ready,      // a read may be presented (registered)
    output        cpu_wr_ready,   // a write may be presented (registered)
    output        cpu_resp_valid,
    output        stores_drained,
    // P2i Lab (fline): the instruction cache's fill line (address bits 11:4); ifill_store_hit: a
    // store not yet in memory (queued, or in S_SPRE / S_LOOKUP) has the same bits
    input   [7:0] ifill_idx,
    output        ifill_store_hit,

    // Accepted CPU stores are registered before S_LOOKUP.  Export that
    // registered payload for the instruction-cache coherence patch.
    output [31:0] store_patch_addr,
    output [31:0] store_patch_data,
    output  [3:0] store_patch_be,
    // The coherence patch consumer cannot take a store this cycle; holds off
    // a store accepted behind another store's S_LOOKUP.
    input         store_patch_busy,
    output        store_patch_valid,

    // Side-effect-free hardwired-load path. D2 selects the RAM word; EX
    // supplies the physical tag exactly one cycle later. The cache does not
    // retain request ownership and a miss retries through the CPU interface.
    input  [11:0] vipt_probe_offset,
    input         vipt_probe_valid,
    input         vipt_probe_d2,       // P2i Lab (probesel): the probe is a direct load's at its issue (S_SPRE takes only these)
    output        vipt_probe_ready,
    output        vipt_probe_accepted,
    output        vipt_probe_direct_accepted,
    // P2i Lab (pshare): the sharing arm of vipt_probe_accepted in two parts, for data_access's D2 probed
    // flags: its address-free conditions in this clock, the set/word equality registered (next clock)
    output        vipt_probe_share_cand,
    output        vipt_share_eq_q,
    input  [31:0] vipt_resolve_phys_addr,
    // P2i Lab (tlbsel): the two addresses vipt_resolve_phys_addr is selected from, and the select
    // (vipt_resolve_phys_addr == (vipt_resolve_sel_a ? vipt_resolve_phys_a : vipt_resolve_phys_b));
    // see the tlbsel block before shared_resolve.
    input  [31:0] vipt_resolve_phys_a,
    input  [31:0] vipt_resolve_phys_b,
    input         vipt_resolve_sel_a,
    input         vipt_resolve_valid,
    output [31:0] vipt_resolve_data,
    output        vipt_resolve_hit,
    output        vipt_resolve_hit_core,  // P2i Lab: vipt_resolve_hit without vipt_resolve_valid
    // A missing resolve that may fill at once (a cacheable direct load): the
    // cache starts the line fill in the resolve cycle (vipt_fill_start) and
    // returns the missing dword on vipt_fill_resp_* instead of the CPU port.
    input         vipt_resolve_fill,
    output        vipt_fill_start,
    output        vipt_miss_retry,       // P2i Lab (fillrp): a miss of this cycle may be tried again
    output        vipt_fill_resp_valid,
    output [31:0] vipt_fill_resp_data,
    // P2i Lab (dinmem, timing only, 2026-12-17): what vipt_fill_resp_data is made of, but for mem_dout, all from registers: the
    // dword that memory gives in this clock (fill_now) with the store queue's bytes over it (fill_sq_*), or the kept one
    // (fill_dout_r). data_access.sv puts them together with the memory's own output for the register that the next instruction
    // reads: the data crossed the chip twice on the way through the system's selects and this unit's.
    output        fill_now,
    output  [3:0] fill_sq_be,
    output [31:0] fill_sq_data,
    output [31:0] fill_dout_r,

    // Memory side.
    output [31:0] mem_addr,
    output [31:0] mem_din,
    input  [31:0] mem_dout,
    input [127:0] mem_line_dout,
    output  [3:0] mem_be,
    output  [7:0] mem_burstcount,
    input         mem_busy,
    output        mem_valid,
    output        mem_write,
    input         mem_ready,
    input         mem_resp_valid,
    input         mem_line_resp_valid,

    // Physical-address snoop.  The first implementation invalidates a whole
    // set; this is conservative and keeps snoop matching off the read hit path.
    input  [31:0] snoop_addr,
    input         snoop_valid,

    input         cache_enable
);

localparam integer WORD_OFFSET_BITS = 2;
localparam integer BYTE_OFFSET_BITS = 2;
localparam integer LINE_OFFSET_BITS = WORD_OFFSET_BITS + BYTE_OFFSET_BITS;
localparam integer NUM_SETS = 1 << SET_BITS;
localparam integer BRAM_ADDR_BITS = SET_BITS + WORD_OFFSET_BITS;
localparam integer PHYS_ADDR_BITS = 27; // maximum supported RAM is 128MB
localparam integer TAG_BITS = PHYS_ADDR_BITS - LINE_OFFSET_BITS - SET_BITS;
localparam integer SET_LSB = LINE_OFFSET_BITS;
localparam integer SET_MSB = SET_LSB + SET_BITS - 1;
localparam integer TAG_LSB = SET_MSB + 1;
localparam integer TAG_MSB = PHYS_ADDR_BITS - 1;
localparam integer TAG_RAM_BITS = (TAG_BITS < 16) ? 16 : (TAG_BITS + 1);
localparam integer TAG_VALID_BIT = TAG_BITS;
// P2i Lab: 8 entries (was 4). The queue drains one dword at a time to the memory behind the
// cache (6 to 7 cycles per dword on the MiSTer SDRAM); with 4 entries a burst of pushes filled
// it (an interrupt handler's prologue, PUSHA, 32-bit pushes on a misaligned stack: two entries
// each) and the following stores, and the reads behind them, waited. 16 measured no better.
localparam integer STOREQ_DEPTH = `ifdef STOREQ_DEPTH_OVERRIDE `STOREQ_DEPTH_OVERRIDE `else 8 `endif;
localparam integer STOREQ_IDX_BITS = $clog2(STOREQ_DEPTH);
localparam integer STOREQ_CNT_BITS = $clog2(STOREQ_DEPTH + 1);
localparam [STOREQ_CNT_BITS-1:0] STOREQ_DEPTH_VALUE = STOREQ_CNT_BITS'(STOREQ_DEPTH);
localparam [STOREQ_IDX_BITS-1:0] STOREQ_LAST_IDX = STOREQ_IDX_BITS'(STOREQ_DEPTH - 1);
localparam [SET_BITS-1:0] LAST_SET = SET_BITS'(NUM_SETS - 1);

// Address decomposition. Include the complete physical tag so larger SDRAM
// configurations cannot alias cache lines at 32MB boundaries.
wire [TAG_BITS-1:0] cpu_tag = cpu_addr[TAG_MSB:TAG_LSB];
// Set/word array index from the physical address page-offset bits
// (cpu_addr[11:2], translation-invariant -- available without the TLB result).
wire [SET_BITS-1:0] cpu_set = cpu_addr[SET_MSB:SET_LSB];
wire [WORD_OFFSET_BITS-1:0] cpu_word = cpu_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];
wire [BRAM_ADDR_BITS-1:0] cpu_bram_addr = {cpu_set, cpu_word};
wire [SET_BITS-1:0] cpu_preread_set =
    cpu_preread_offset[SET_MSB:SET_LSB];
wire [WORD_OFFSET_BITS-1:0] cpu_preread_word =
    cpu_preread_offset[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];
wire [SET_BITS-1:0] vipt_probe_set = vipt_probe_offset[SET_MSB:SET_LSB];
wire [WORD_OFFSET_BITS-1:0] vipt_probe_word =
    vipt_probe_offset[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];
wire [SET_BITS-1:0] snoop_set = snoop_addr[SET_MSB:SET_LSB];
// These addresses are already translated and A20-gated by cache_unit. Never
// use a linear-address test: paged aliases must see host updates as well.
wire shared_request = ENABLE_SHARED_MAILBOX && (cpu_addr[31:13] == 19'h67);
// P2i Lab (tlbsel, timing only, 2026-12-06): the probe's resolve address is either A, the TLB
// entry's page frame with the page offset ({PFN, vipt_linear_r[11:0]}, used when paging is on and
// the TLB matches), or B, the address without translation (paging off: the linear address; paging
// on and no TLB match: vipt_linear_r; since resolvq, 2026-12-07, B is vipt_linear_r with paging off
// too, the linear address in every clock that reads a resolve). data_access used to select between them with the TLB match
// before the tag compares, so the match (TLB RAM output, epoch and page-number compare) came before
// the four tag compares on the paths to OPR_R, load_wb_forward_data_r and the pace debt. The tag
// compares, the shared-mailbox and device-page tests and the store match now run on both
// addresses, and the match selects their results last (vipt_sel_a). Values are unchanged:
// simulation checks every clock out of reset that the selected terms equal the terms of
// vipt_resolve_phys_addr ("P2I TLBSEL", block before endmodule). +p2i_tlbsel_break=1 (simulation
// only, a broken version for that check): B is taken where A should be.
logic [3:0] tlbsel_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_tlbsel_break=%d", tlbsel_break_sim)) tlbsel_break_sim = 4'd0;
// synthesis translate_on
wire vipt_sel_a = vipt_resolve_sel_a && (tlbsel_break_sim != 4'd1);
wire shared_resolve_a = ENABLE_SHARED_MAILBOX && (vipt_resolve_phys_a[31:13] == 19'h67);
wire shared_resolve_b = ENABLE_SHARED_MAILBOX && (vipt_resolve_phys_b[31:13] == 19'h67);
wire shared_resolve = vipt_sel_a ? shared_resolve_a : shared_resolve_b;
// Device pages (z486_pkg::is_device_page): VGA window A0000-BFFFF and the SVGA linear
// framebuffer 0F800000. P2i Lab (ramin): and all that is beyond the installed RAM, where the framebuffer
// lies too. A probe's miss there starts no line fill either (vipt_fill_start_now; it tested the VGA window alone).
function automatic logic beyond_ram(input logic [31:22] a, input logic [2:0] r);       // (z486_pkg::page_beyond_ram)
    beyond_ram = r[2] ? ((|a[31:27]) || (a[26] && !(&r[1:0])) || (a[25] && !r[1]) || (a[24] && !(|r[1:0]))) : (a == 10'h03E);
endfunction
wire vipt_vga_a = (vipt_resolve_phys_a[31:17] == 15'h5);
wire vipt_vga_b = (vipt_resolve_phys_b[31:17] == 15'h5);
wire vipt_out_a = beyond_ram(vipt_resolve_phys_a[31:22], ramin);
wire vipt_out_b = beyond_ram(vipt_resolve_phys_b[31:22], ramin);
// P2i Lab (a20vga, 2026-12-23): the class of a page is told from its address before the A20 mask: with A20 off, 001A0000h to 001BFFFFh passed for RAM,
// while the memory was asked for the VGA window, and the line was kept (all ones, instead of the picture's bytes). The address here is behind
// the mask. No other request is changed: the window's own pages are devices already. +p2i_a20vga_off (simulation): as before.
logic a20vga_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_a20vga_off")) a20vga_off_sim = 1'b1;
// synthesis translate_on
wire vga_request = (cpu_addr[31:17] == 15'h5) && !a20vga_off_sim;
wire request_uncacheable = !cache_enable || cpu_uncacheable || shared_request || vga_request;
`ifdef VERILATOR
// Simulation harness switch: a loaded snapshot whose BIOS keeps state in its
// shadow (SeaBIOS runs interrupt handlers on a stack at 0xE0000-0xEFFFF)
// needs the UMA ROM window writable.
reg sim_uma_rom_writable /* verilator public_flat_rw */ = 1'b0;
`else
wire sim_uma_rom_writable = 1'b0;
`endif
// Decode the full address: a partial compare also protects the 32MB aliases
// (0x20C0000-0x20FFFFF, ...) and silently drops writes to that RAM.
wire cpu_protect_write = PROTECT_UMA_ROM && !sim_uma_rom_writable && cpu_write &&
                         (cpu_addr[31:18] == 14'h0003) && !shared_request;

// Tag/data storage.
// Keep validity in the otherwise under-filled tag RAM word. This removes four
// asynchronously indexed 256-bit register arrays from the preread address
// path without changing the synchronous lookup boundary.
`Z486_BLOCK_RAM reg [TAG_RAM_BITS-1:0] tag_way0 [0:NUM_SETS-1];
`Z486_BLOCK_RAM reg [TAG_RAM_BITS-1:0] tag_way1 [0:NUM_SETS-1];
`Z486_BLOCK_RAM reg [TAG_RAM_BITS-1:0] tag_way2 [0:NUM_SETS-1];
`Z486_BLOCK_RAM reg [TAG_RAM_BITS-1:0] tag_way3 [0:NUM_SETS-1];
reg [2:0] plru_set [0:NUM_SETS-1];

`Z486_BLOCK_RAM reg [31:0] data_way0 [0:(NUM_SETS << WORD_OFFSET_BITS)-1];
`Z486_BLOCK_RAM reg [31:0] data_way1 [0:(NUM_SETS << WORD_OFFSET_BITS)-1];
`Z486_BLOCK_RAM reg [31:0] data_way2 [0:(NUM_SETS << WORD_OFFSET_BITS)-1];
`Z486_BLOCK_RAM reg [31:0] data_way3 [0:(NUM_SETS << WORD_OFFSET_BITS)-1];

// Synchronous cache read result for the request accepted in the previous cycle.
// Register each complete tag word as one RAM read; Quartus 17 otherwise treats
// separate tag and valid slices as independent read ports and implements the
// arrays in logic.
reg [TAG_RAM_BITS-1:0] rd_tag_entry0_r, rd_tag_entry1_r;
reg [TAG_RAM_BITS-1:0] rd_tag_entry2_r, rd_tag_entry3_r;
wire [TAG_BITS-1:0] rd_tag0_r = rd_tag_entry0_r[TAG_BITS-1:0];
wire [TAG_BITS-1:0] rd_tag1_r = rd_tag_entry1_r[TAG_BITS-1:0];
wire [TAG_BITS-1:0] rd_tag2_r = rd_tag_entry2_r[TAG_BITS-1:0];
wire [TAG_BITS-1:0] rd_tag3_r = rd_tag_entry3_r[TAG_BITS-1:0];
wire rd_valid0_r = rd_tag_entry0_r[TAG_VALID_BIT];
wire rd_valid1_r = rd_tag_entry1_r[TAG_VALID_BIT];
wire rd_valid2_r = rd_tag_entry2_r[TAG_VALID_BIT];
wire rd_valid3_r = rd_tag_entry3_r[TAG_VALID_BIT];
reg [31:0] rd_data0_r, rd_data1_r, rd_data2_r, rd_data3_r;
reg [2:0] rd_plru_r;

// Accepted request register.
reg        req_valid_r;
reg [31:0] req_addr_r;
// P2i Lab (patchcopy, timing only, 2026-12-06; timing study dcache-fwd-3): a copy of
// req_addr_r[31:2] for the instruction cache's store patch (store_patch_addr), loaded by the same
// three statements and kept apart by synthesis (preserve, dont_merge), so that the fitter can place
// it by the icache: req_addr_r sits by the store-queue forwarding logic, and its long first route
// was on the store patch -> icache hit -> prefetch -> k1q paths. Simulation checks the copy equals
// req_addr_r[31:2] every clock once loaded ("P2I PATCHCOPY"); +p2i_patchcopy_break=1 (simulation
// only, broken versions for that check): 1 = the copy misses the fill start's load, 2 = it misses
// the back-to-back load of an open lookup (lookup_wr_open).
(* preserve, dont_merge *) reg [31:2] req_addr_patch_r;
logic [3:0] patchcopy_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_patchcopy_break=%d", patchcopy_break_sim)) patchcopy_break_sim = 4'd0;
// synthesis translate_on
// P2i Lab (sqfcopy, timing only, 2026-12-06): a copy of req_addr_r[31:4] for the store-queue
// forwarding compares (sqf_m_req, sqf_m_fill, sqf_m_line), loaded by the same three statements as
// req_addr_r and kept apart by synthesis (preserve, dont_merge), so that the fitter can place it by
// those compares: req_addr_r has many other readers (the tag compares, the merge lookup, the fill
// address), and the OPR_R paths of zp-s2 (-6.599 ns) and zt-s1 (-5.721 ns) began with a long route
// from it to them (req_addr_r[22] -> sqf_m_fill[5] -> sqf_m_req[5] -> win -> lookup_forward_data
// -> bus_unit dcache_rdata_normal -> paging OPR_R). Check SQFCOPY (below the PATCHCOPY check): the
// copy equals req_addr_r[31:4] every clock once loaded. +p2i_sqfcopy_break=1 / 2 (simulation only,
// broken versions for that check): the copy misses the fill start's load / the back-to-back load of
// an open lookup (lookup_wr_open).
(* preserve, dont_merge *) reg [31:4] req_addr_sqf_r;
logic [3:0] sqfcopy_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sqfcopy_break=%d", sqfcopy_break_sim)) sqfcopy_break_sim = 4'd0;
// synthesis translate_on
// P2i Lab (stdat, timing only, 2026-12-17): the store's data as they came, and their byte offset; placed here. A byte that is not
// enabled may hold anything: the merges, the store queue and the instruction cache's patch use req_be_r.
reg [31:0] req_raw_r;
reg  [1:0] req_off_r;
wire [31:0] req_din_r = (req_off_r == 2'd0) ? req_raw_r :
                        (req_off_r == 2'd1) ? {req_raw_r[23:0], 8'd0} :
                        (req_off_r == 2'd2) ? {req_raw_r[15:0], 16'd0} : {req_raw_r[7:0], 24'd0};
reg  [3:0] req_be_r;
reg        req_write_r;
reg        req_uncacheable_r;
// P2i Lab (reqcap, timing only, 2026-12-17): these five are loaded by the same two statements of the state machine,
// now with one enable in an always block of their own (below it), so no hold multiplexer stands in front of them; and
// the BIOS area's decode (cpu_addr[31:18] == 14'h0003, behind the live translation) is registered in three parts and
// ANDed behind the registers. Check "P2I REQCAP" (simulation, with that block).
reg        req_pw_a_r, req_pw_b_r, req_pw_c_r;
wire       req_protect_write_r = req_pw_a_r && req_pw_b_r && req_pw_c_r;
reg [TAG_BITS-1:0] req_tag_r;
reg [SET_BITS-1:0] req_set_r;
reg [WORD_OFFSET_BITS-1:0] req_word_r;

// Write-through store queue.
reg [29:0] storeq_addr [0:STOREQ_DEPTH-1];
reg [31:0] storeq_data [0:STOREQ_DEPTH-1];
reg  [3:0] storeq_be   [0:STOREQ_DEPTH-1];
reg        storeq_valid[0:STOREQ_DEPTH-1];
reg [STOREQ_IDX_BITS-1:0] storeq_head;
reg [STOREQ_IDX_BITS-1:0] storeq_tail;
reg [STOREQ_CNT_BITS-1:0] storeq_count;
// P2i Lab: storeq_own_be_r[i][b] = slot i has byte b enabled and no younger valid slot of the
// same dword has it (see the forwarding below)
logic [3:0] storeq_own_be_r [0:STOREQ_DEPTH-1];
reg        storeq_draining;

wire storeq_full = (storeq_count == STOREQ_DEPTH_VALUE);
wire storeq_empty = (storeq_count == {STOREQ_CNT_BITS{1'b0}});
wire storeq_can_accept = !storeq_full || (storeq_draining && mem_ready);
// Device transactions are serializing.  The memory fabric uses this status to
// keep I/O and other direct accesses behind every older posted store.
assign stores_drained = storeq_empty && !storeq_draining &&
                        !(req_valid_r && req_write_r && !req_protect_write_r);
// P2i Lab (fline, 2026-12-05): a store not yet in memory whose address bits 11:4 are the
// instruction cache's fill line's (cache_unit holds the fill's memory read behind it). A slot
// stays valid until its write is taken (storeq_dequeuing).
logic ifill_store_hit_c;
always_comb begin
    ifill_store_hit_c = req_valid_r && req_write_r && !req_protect_write_r &&
                        (req_addr_r[11:4] == ifill_idx);
    for (int i = 0; i < STOREQ_DEPTH; i++)
        if (storeq_valid[i] && (storeq_addr[i][9:2] == ifill_idx))
            ifill_store_hit_c = 1'b1;
end
assign ifill_store_hit = ifill_store_hit_c;

// Memory-side registers.
reg        mem_valid_r;
reg        mem_write_r;
reg [31:0] mem_addr_r;
reg [31:0] mem_din_r;
reg  [3:0] mem_be_r;
reg  [7:0] mem_burstcount_r;

assign mem_valid = mem_valid_r;
assign mem_write = mem_write_r;
assign mem_addr = mem_addr_r;
assign mem_din = mem_din_r;
assign mem_be = mem_be_r;
assign mem_burstcount = mem_burstcount_r;

// Cache FSM.
localparam [2:0] S_RESET_INIT  = 3'd0;
localparam [2:0] S_IDLE        = 3'd1;
localparam [2:0] S_LOOKUP      = 3'd2;
localparam [2:0] S_FILL        = 3'd3;
localparam [2:0] S_BYPASS_WAIT = 3'd4;
// P2i Lab (spre): a store accepted while the next load's D2 probe took the RAM read port reads
// its own set and word here, a cycle later, then goes to S_LOOKUP.
localparam [2:0] S_SPRE        = 3'd5;

reg [2:0] state;
reg [SET_BITS-1:0] init_set;
reg [SET_BITS-1:0] snoop_set_r;
reg snoop_valid_r;
reg [WORD_OFFSET_BITS-1:0] fill_count;
reg [WORD_OFFSET_BITS-1:0] fill_target_word;
// P2i Lab (fillhit, the Fast core only, 2026-12-15): a load of the line being filled hits on its
// dwords that have come. The line's tag used to be written with its last dword, and a probe made
// during the fill never saw the way being filled: a load of the same line, often the next one, went
// through paging and waited for the whole line. The tag is now written with the first dword (a DMA
// snoop during the rest of the fill clears it as any other), and such a probe hides the way only
// while its dword has not come (fill_word_here); one made in the cycle a dword is written takes it
// from the register that serves a store's patch (patch_fwd_*). +p2i_fillhit_off (simulation): as
// before. +p2i_fillhit_break=N (simulation only, broken versions for the tests): 1, the way is
// never hidden; 2, the dword written in the probe's own cycle is not forwarded.
`ifdef P2I_CORE_FAST
localparam bit FILLHIT = 1'b1;
`else
localparam bit FILLHIT = 1'b0;
`endif
logic       fillhit_off_sim = 1'b0;
logic [3:0] fillhit_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_fillhit_off")) fillhit_off_sim = 1'b1;
    if (!$value$plusargs("p2i_fillhit_break=%d", fillhit_break_sim)) fillhit_break_sim = 4'd0;
end
// synthesis translate_on
wire fillhit = FILLHIT && !fillhit_off_sim;
reg [SET_BITS-1:0] fill_set;
reg [TAG_BITS-1:0] fill_tag;
// P2i Lab (fillown, timing only, 2026-12-17): the line being filled, by the fill's own registers: its set and tag, loaded in the clock in
// which the fill starts whoever asks for it, and the address bits above the tag, which only the memory looks at. The request's
// address register and its two copies served the fill too: they took the probe's address when no request stood at the port, and
// whether one stands (a direct store taken, behind every stall, or the paging unit's) chose in front of 90 registers. They hold
// the port's address alone now, loaded as before in the idle state and in a store's open lookup.
// Checks "P2I PAYFREE MISMATCH (fill)" (the line against the former register's) and "P2I STOREQ FORWARD MISMATCH".
// +p2i_fillown_break=N (simulation only, broken versions for them): 1, the line of the last request; 2, a probe's fill leaves the high bits.
reg [31:PHYS_ADDR_BITS] fill_hi_r;
logic [1:0] fillown_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fillown_break=%d", fillown_break_sim)) fillown_break_sim = 2'd0;
// synthesis translate_on
wire [31:4] fill_line = (fillown_break_sim == 2'd1) ? req_addr_sqf_r : {fill_hi_r, fill_tag, fill_set};
reg [1:0] fill_way;
reg [2:0] fill_plru_r;
reg fill_requested;
reg fill_target_returned;
reg [127:0] wide_fill_line;
reg wide_fill_install;
reg fill_direct_r;          // the fill answers vipt_fill_resp, not the CPU port
// P2i Lab (dmafill, 2026-12-15): a DMA write that memory takes after a line's request, before the
// line's last dword is in, clears tags that are not written yet; the line, read before that write,
// was then made valid with the old bytes (tests/tb_l1_cache.sv; the DMA snoop lasts until memory
// takes the write). A snoop of the fill's set during the fill now leaves the line out of the cache:
// its tag is written not valid. The waiting load keeps its dword, which memory gave before the DMA
// write. A snoop in the last dword's clock is seen a clock later (snoop_valid_r clears the set).
// +p2i_dmafill_off (simulation): as before.
reg fill_snooped_r;
logic dmafill_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dmafill_off")) dmafill_off_sim = 1'b1;
// synthesis translate_on
reg fill_resp_valid_r;
reg probe_in_fill_r;        // the resolving probe preread during a fill

reg [31:0] dout_r;
reg resp_valid_r;
reg ready_r;

assign cpu_ready = ready_r;
assign store_patch_addr = {req_addr_patch_r, req_addr_r[1:0]};   // P2i Lab (patchcopy)
assign store_patch_data = req_din_r;
assign store_patch_be = req_be_r;
assign store_patch_valid = (state == S_LOOKUP) && req_valid_r &&
                           req_write_r && !req_protect_write_r;

function automatic [31:0] be_mask(input [3:0] be);
begin
    be_mask = {{8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};
end
endfunction

function automatic [31:0] merge32(input [31:0] old_data, input [31:0] new_data, input [3:0] be);
    automatic reg [31:0] mask;
begin
    mask = be_mask(be);
    merge32 = (old_data & ~mask) | (new_data & mask);
end
endfunction

function automatic [127:0] forward_storeq_line_slot(
    input [127:0] value,
    input         slot_live,
    input  [29:0] slot_addr,
    input  [31:0] slot_data,
    input   [3:0] slot_be,
    input  [27:0] line_addr
);
    automatic reg [127:0] result;
begin
    result = value;
    if (slot_live && slot_addr[29:2] == line_addr)
        result[{slot_addr[1:0], 5'b0} +: 32] =
            merge32(result[{slot_addr[1:0], 5'b0} +: 32], slot_data, slot_be);
    forward_storeq_line_slot = result;
end
endfunction

function automatic [31:0] forward_storeq_slot(
    input [31:0] value,
    input        slot_live,
    input [29:0] slot_addr,
    input [31:0] slot_data,
    input  [3:0] slot_be,
    input [29:0] addr_dw
);
begin
    forward_storeq_slot = (slot_live && slot_addr == addr_dw) ?
                          merge32(value, slot_data, slot_be) : value;
end
endfunction

function automatic [STOREQ_IDX_BITS-1:0] storeq_next_idx(input [STOREQ_IDX_BITS-1:0] idx);
begin
    storeq_next_idx = (idx == STOREQ_LAST_IDX) ? {STOREQ_IDX_BITS{1'b0}} : (idx + 1'b1);
end
endfunction

// Slot holding the k-th oldest entry.
function automatic [STOREQ_IDX_BITS-1:0] storeq_age_idx(
    input [STOREQ_IDX_BITS-1:0] tail, input integer k);
    integer i;
begin
    i = tail + k;
    storeq_age_idx = STOREQ_IDX_BITS'((i >= STOREQ_DEPTH) ? i - STOREQ_DEPTH : i);
end
endfunction

function automatic [STOREQ_IDX_BITS-1:0] storeq_prev_idx(input [STOREQ_IDX_BITS-1:0] idx);
begin
    storeq_prev_idx = (idx == {STOREQ_IDX_BITS{1'b0}}) ? STOREQ_LAST_IDX : (idx - 1'b1);
end
endfunction

function automatic [1:0] way_encode(input [3:0] hit_vec);
begin
    way_encode = hit_vec[0] ? 2'd0 :
                 hit_vec[1] ? 2'd1 :
                 hit_vec[2] ? 2'd2 : 2'd3;
end
endfunction

function automatic [31:0] way_data_mux(
    input [1:0] way,
    input [31:0] data0,
    input [31:0] data1,
    input [31:0] data2,
    input [31:0] data3
);
begin
    case (way)
        2'd0: way_data_mux = data0;
        2'd1: way_data_mux = data1;
        2'd2: way_data_mux = data2;
        default: way_data_mux = data3;
    endcase
end
endfunction

function automatic [2:0] plru_update(input [2:0] plru, input [1:0] way);
begin
    case (way)
        2'd0: plru_update = {plru[2], 1'b1, 1'b1};
        2'd1: plru_update = {plru[2], 1'b0, 1'b1};
        2'd2: plru_update = {1'b1, plru[1], 1'b0};
        default: plru_update = {1'b0, plru[1], 1'b0};
    endcase
end
endfunction

function automatic [1:0] plru_victim(input [2:0] plru);
begin
    if (!plru[0])
        plru_victim = plru[1] ? 2'd1 : 2'd0;
    else
        plru_victim = plru[2] ? 2'd3 : 2'd2;
end
endfunction

wire [3:0] lookup_hit_vec = {
    rd_valid3_r && (rd_tag3_r == req_tag_r),
    rd_valid2_r && (rd_tag2_r == req_tag_r),
    rd_valid1_r && (rd_tag1_r == req_tag_r),
    rd_valid0_r && (rd_tag0_r == req_tag_r)
};
wire lookup_hit = |lookup_hit_vec;
wire [1:0] lookup_way = way_encode(lookup_hit_vec);
wire [31:0] lookup_way_ram_data = way_data_mux(lookup_way, rd_data0_r, rd_data1_r, rd_data2_r, rd_data3_r);
// A read may preread its dword in the cycle a store patches the data RAM (a
// pipelined store, or a VIPT probe below). When both name the same dword and
// way, take the registered patch value rather than the RAM read that raced it;
// a read that came after the patch merges the same bytes harmlessly.
reg         patch_fwd_valid_r;
reg  [1:0]  patch_fwd_way_r;
reg  [31:0] patch_fwd_data_r;
reg  [SET_BITS+WORD_OFFSET_BITS-1:0] patch_fwd_addr_r;
wire patch_fwd_hit = patch_fwd_valid_r && (patch_fwd_way_r == lookup_way) &&
                     (patch_fwd_addr_r == {req_set_r, req_word_r});
// P2i Lab (oprlate, timing only, 2026-12-17): the value of a store that raced the RAM read replaces its way's word before the
// hit is known (registers), and the hit selects the ways in an AND-OR of two LUTs whose second one also takes the store
// queue's bytes (lookup_forward_data). Before, the way's number was encoded, compared with the store's and used as a select:
// two LUTs more between the tags and OPR_R. Without a hit the word is 0 (way 3's before): nobody takes it then. Check
// "P2I OPRLATE MISMATCH" (simulation, below). +p2i_oprlate_break=N (simulation only, broken versions for the checks): 1, a
// store that raced the read is not seen; 2 and 3, see paging_unit.sv.
logic [1:0] oprlate_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_oprlate_break=%d", oprlate_break_sim)) oprlate_break_sim = 2'd0;
// synthesis translate_on
wire       patch_fwd_here = patch_fwd_valid_r && (patch_fwd_addr_r == {req_set_r, req_word_r}) && (oprlate_break_sim != 2'd1);
wire [3:0] patch_fwd_ways = {4{patch_fwd_here}} & (4'b0001 << patch_fwd_way_r);
`Z486_KEEP_NODE wire [31:0] lw_d0 = patch_fwd_ways[0] ? patch_fwd_data_r : rd_data0_r;
`Z486_KEEP_NODE wire [31:0] lw_d1 = patch_fwd_ways[1] ? patch_fwd_data_r : rd_data1_r;
`Z486_KEEP_NODE wire [31:0] lw_d2 = patch_fwd_ways[2] ? patch_fwd_data_r : rd_data2_r;
`Z486_KEEP_NODE wire [31:0] lw_d3 = patch_fwd_ways[3] ? patch_fwd_data_r : rd_data3_r;
`Z486_KEEP_NODE wire [31:0] lw_01 = ({32{lookup_hit_vec[0]}} & lw_d0) | ({32{lookup_hit_vec[1]}} & lw_d1);
`Z486_KEEP_NODE wire [31:0] lw_23 = ({32{lookup_hit_vec[2]}} & lw_d2) | ({32{lookup_hit_vec[3]}} & lw_d3);
wire [31:0] lookup_way_data = lw_01 | lw_23;
// synthesis translate_off
wire [31:0] p2i_lw_old = patch_fwd_hit ? patch_fwd_data_r : lookup_way_ram_data;
integer p2i_lw_n = 0;
always @(posedge clk)
    if (!reset && (state == S_LOOKUP) && req_valid_r && lookup_hit) begin
        if ((lookup_way_data !== p2i_lw_old) || ((lookup_hit_vec & (lookup_hit_vec - 4'd1)) != 4'd0))
            $fatal(1, "P2I OPRLATE MISMATCH: the way's word %08x, before %08x (hit %b, a racing store %b way %0d)",
                   lookup_way_data, p2i_lw_old, lookup_hit_vec, patch_fwd_hit, patch_fwd_way_r);
        if (patch_fwd_hit) p2i_lw_n <= p2i_lw_n + 1;
    end
final $display("[l1_cache] oprlate coverage: lookups behind a racing store %0d", p2i_lw_n);
// synthesis translate_on
wire [TAG_BITS-1:0] vipt_resolve_tag =
    vipt_resolve_phys_addr[TAG_MSB:TAG_LSB];
wire [TAG_BITS-1:0] vipt_resolve_tag_a = vipt_resolve_phys_a[TAG_MSB:TAG_LSB];   // P2i Lab (tlbsel)
wire [TAG_BITS-1:0] vipt_resolve_tag_b = vipt_resolve_phys_b[TAG_MSB:TAG_LSB];
// A probe that preread during a fill must not hit the way being refilled in
// that set: its old tag stays valid until the last dword while the data RAM
// already holds part of the new line (fill_probe_mask_r, set at the preread).
reg  [3:0] fill_probe_mask_r;
wire [3:0] vipt_hit_vec_a = ~fill_probe_mask_r & {   // P2i Lab (tlbsel)
    rd_valid3_r && (rd_tag3_r == vipt_resolve_tag_a),
    rd_valid2_r && (rd_tag2_r == vipt_resolve_tag_a),
    rd_valid1_r && (rd_tag1_r == vipt_resolve_tag_a),
    rd_valid0_r && (rd_tag0_r == vipt_resolve_tag_a)
};
wire [3:0] vipt_hit_vec_b = ~fill_probe_mask_r & {
    rd_valid3_r && (rd_tag3_r == vipt_resolve_tag_b),
    rd_valid2_r && (rd_tag2_r == vipt_resolve_tag_b),
    rd_valid1_r && (rd_tag1_r == vipt_resolve_tag_b),
    rd_valid0_r && (rd_tag0_r == vipt_resolve_tag_b)
};
wire [3:0] vipt_hit_vec = vipt_sel_a ? vipt_hit_vec_a : vipt_hit_vec_b;
// A probe may preread in the cycle a store patches the same dword (the probe
// shares the read port with a store's S_LOOKUP). Take the registered patch
// value over the RAM read that raced it; set/word bits are page-offset bits.
// P2i Lab (tlbsel): those bits are taken from B, whose page offset is the resolve address's (A
// takes it from vipt_linear_r, and so does B when paging is on).
wire vipt_patch_addr_eq = (patch_fwd_addr_r == vipt_resolve_phys_b[SET_MSB:BYTE_OFFSET_BITS]);
// A younger VIPT lookup may share the preread used to capture an older store
// to the same word. The store reaches S_LOOKUP while that younger request
// finalizes, so forward its registered bytes over the RAM's old data.
// P2i Lab (spre): a probe that took the read port from an accepted store (cpu_store_yield)
// resolves while that store is in S_SPRE, its preread not yet done and its bytes not in the RAM:
// it takes them the same way (the probe is the next load's, younger than the store).
// +p2i_spre_break=1 (simulation only, a broken version for the check): not in S_SPRE.
logic [3:0] spre_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_spre_break=%d", spre_break_sim)) spre_break_sim = 4'd0;
// synthesis translate_on
// P2i Lab (tlbsel): page-offset bits compared with B's (see vipt_patch_addr_eq), page number with
// A's and B's, selected last.
wire vipt_store_addr_eq = (req_addr_r[11:2] == vipt_resolve_phys_b[11:2]) &&
    (vipt_sel_a ? (req_addr_r[31:12] == vipt_resolve_phys_a[31:12])
                : (req_addr_r[31:12] == vipt_resolve_phys_b[31:12]));
wire vipt_lookup_store_match = ((state == S_LOOKUP) ||
                                ((state == S_SPRE) && (spre_break_sim != 4'd1))) &&
    req_valid_r && req_write_r && !req_protect_write_r && vipt_store_addr_eq;
// P2i Lab (vwsel, timing only, 2026-12-18): the way that hits was encoded first (two gates), then chose the word, and the dword of a
// store that raced the probe, then the bytes of the store in S_LOOKUP, were put over it: four gates behind the tags' compare, on
// the longest way of every direct load. The hit vector now gates the four words itself, two by two, and one gate per bit takes
// the rest: the two halves; the patched dword when it is for the way that hits (that way's own bit of each vector, read beside the
// vectors); the store's bytes when it is for the same dword (the page number's two compares, beside the tags'). Without a hit the
// word is 0 (it was way 0's): nothing takes it. Check "P2I VWSEL MISMATCH" in every hit. +p2i_vwsel_break=N (simulation only,
// broken versions for it): 1, no patched dword; 2, no bytes of the store; 3, way 3 is not read.
logic [1:0] vwsel_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_vwsel_break=%d", vwsel_break_sim)) vwsel_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [3:0]  vw_hv  = {(vipt_sel_a ? vipt_hit_vec_a[3] : vipt_hit_vec_b[3]) && (vwsel_break_sim != 2'd3),
                                      vipt_sel_a ? vipt_hit_vec_a[2:0] : vipt_hit_vec_b[2:0]};
`Z486_KEEP_NODE wire [31:0] vw_01  = ({32{vw_hv[0]}} & rd_data0_r) | ({32{vw_hv[1]}} & rd_data1_r);
`Z486_KEEP_NODE wire [31:0] vw_23  = ({32{vw_hv[2]}} & rd_data2_r) | ({32{vw_hv[3]}} & rd_data3_r);
`Z486_KEEP_NODE wire        vw_pok = patch_fwd_valid_r && vipt_patch_addr_eq && (vwsel_break_sim != 2'd1);
`Z486_KEEP_NODE wire        vw_pa  = vipt_hit_vec_a[patch_fwd_way_r];
`Z486_KEEP_NODE wire        vw_pb  = vipt_hit_vec_b[patch_fwd_way_r];
`Z486_KEEP_NODE wire        vw_pf  = vw_pok && (vipt_sel_a ? vw_pa : vw_pb);
`Z486_KEEP_NODE wire [3:0]  vw_ste = {4{((state == S_LOOKUP) || ((state == S_SPRE) && (spre_break_sim != 4'd1))) && req_valid_r &&
                                        req_write_r && !req_protect_write_r && (req_addr_r[11:2] == vipt_resolve_phys_b[11:2]) &&
                                        (vwsel_break_sim != 2'd2)}} & req_be_r;
// P2i Lab (vweq, timing only, 2026-12-22): the synthesis wrote each of these two compares of twenty bits as a chain of five gates, on the
// longest way of a direct load. Three bits in a gate, then two gates more. Check "P2I VWEQ"; +p2i_vweq_break (simulation only, a broken
// version for it): the page's three highest bits are not looked at.
logic vweq_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_vweq_break")) vweq_break_sim = 1'b1;
// synthesis translate_on
wire [20:0] vq_xa = {1'b0, req_addr_r[31:12] ^ vipt_resolve_phys_a[31:12]};
wire [20:0] vq_xb = {1'b0, req_addr_r[31:12] ^ vipt_resolve_phys_b[31:12]};
`Z486_KEEP_NODE wire [6:0]  vq_a;
`Z486_KEEP_NODE wire [6:0]  vq_b;
genvar vq_g;
generate
for (vq_g = 0; vq_g < 7; vq_g = vq_g + 1) begin : g_vweq
    assign vq_a[vq_g] = (vq_xa[3*vq_g +: 3] == 3'd0) || (vweq_break_sim && (vq_g == 6));
    assign vq_b[vq_g] = (vq_xb[3*vq_g +: 3] == 3'd0) || (vweq_break_sim && (vq_g == 6));
end
endgenerate
`Z486_KEEP_NODE wire        vq_a0  = &vq_a[3:0];
`Z486_KEEP_NODE wire        vq_b0  = &vq_b[3:0];
`Z486_KEEP_NODE wire        vw_ea  = vq_a0 && (&vq_a[6:4]);
`Z486_KEEP_NODE wire        vw_eb  = vq_b0 && (&vq_b[6:4]);
// synthesis translate_off
longint p2i_vq_n [0:1] = '{default: 0};
always @(posedge clk)
    if (!reset && (^{req_addr_r[31:12], vipt_resolve_phys_a[31:12], vipt_resolve_phys_b[31:12]} !== 1'bx)) begin
        if ((vw_ea !== (req_addr_r[31:12] == vipt_resolve_phys_a[31:12])) || (vw_eb !== (req_addr_r[31:12] == vipt_resolve_phys_b[31:12])))
            $fatal(1, "P2I VWEQ MISMATCH: page %05x against %05x: %b, against %05x: %b", req_addr_r[31:12], vipt_resolve_phys_a[31:12], vw_ea,
                   vipt_resolve_phys_b[31:12], vw_eb);
        if (vw_ea) p2i_vq_n[0] <= p2i_vq_n[0] + 1;
        if (vw_eb) p2i_vq_n[1] <= p2i_vq_n[1] + 1;
    end
final $display("[l1_cache] vweq coverage: clocks with the store's page, by the sidecar %0d, by the address %0d", p2i_vq_n[0], p2i_vq_n[1]);
// synthesis translate_on
`Z486_KEEP_NODE wire [3:0]  vw_sb  = vw_ste & {4{vipt_sel_a ? vw_ea : vw_eb}};
genvar vw_g;
generate
for (vw_g = 0; vw_g < 4; vw_g = vw_g + 1) begin : g_vwsel
    assign vipt_resolve_data[8*vw_g +: 8] = vw_sb[vw_g] ? req_din_r[8*vw_g +: 8] :
                                            vw_pf       ? patch_fwd_data_r[8*vw_g +: 8] : (vw_01[8*vw_g +: 8] | vw_23[8*vw_g +: 8]);
end
endgenerate
// synthesis translate_off
wire [1:0]  vipt_hit_way = way_encode(vipt_hit_vec);
wire [31:0] vipt_way_ram_data = way_data_mux(
    vipt_hit_way, rd_data0_r, rd_data1_r, rd_data2_r, rd_data3_r);
wire        vipt_patch_fwd_hit = patch_fwd_valid_r && (patch_fwd_way_r == vipt_hit_way) &&
    vipt_patch_addr_eq;
wire [31:0] vipt_way_data = vipt_patch_fwd_hit ? patch_fwd_data_r : vipt_way_ram_data;
wire [31:0] p2i_vw_old = vipt_lookup_store_match ? merge32(vipt_way_data, req_din_r, req_be_r) : vipt_way_data;
longint     p2i_vw_n = 0, p2i_vw_p = 0, p2i_vw_s = 0;
always @(posedge clk)
    if (!reset && vipt_resolve_hit) begin
        p2i_vw_n <= p2i_vw_n + 1;
        if (vipt_patch_fwd_hit) p2i_vw_p <= p2i_vw_p + 1;
        if (vipt_lookup_store_match) p2i_vw_s <= p2i_vw_s + 1;
        if ((vipt_resolve_data !== p2i_vw_old) || ((vipt_hit_vec & (vipt_hit_vec - 4'd1)) != 4'd0))
            $fatal(1, "P2I VWSEL MISMATCH: a direct load's word %08x, by the way's number %08x (ways %b, patched %b way %0d, store %b bytes %b)",
                   vipt_resolve_data, p2i_vw_old, vipt_hit_vec, vipt_patch_fwd_hit, patch_fwd_way_r, vipt_lookup_store_match, req_be_r);
    end
final $display("[l1_cache] vwsel coverage: direct hits %0d, with a racing store's dword %0d, with the bytes of a store in look-up %0d", p2i_vw_n,
               p2i_vw_p, p2i_vw_s);
// synthesis translate_on
// P2i Lab: the hit without vipt_resolve_valid (vipt_resolve_hit_core), for the direct load's EX
// hit in data_access, whose own terms already hold the EX part of resolve_valid (the segment
// fault cone then stays off that hit). vipt_resolve_hit is the same AND, regrouped.
// P2i Lab (tlbsel): the terms of each address, selected last; device pages: vipt_vga_a/b, vipt_out_a/b.
// P2i Lab (hitfar, timing only, 2026-12-23): no line beyond the RAM is ever kept (ramin), so only an address of 128 MB or more, which the tags
// do not tell from the RAM's, can hit by mistake: the size and bits 26:24 are left to the start of a fill. Check "P2I WBTOK" (the whole test).
wire vipt_far_a = ramin[2] ? (|vipt_resolve_phys_a[31:27]) : vipt_out_a;
wire vipt_far_b = ramin[2] ? (|vipt_resolve_phys_b[31:27]) : vipt_out_b;
assign vipt_resolve_hit_core = cache_enable &&
    (vipt_sel_a ? (!shared_resolve_a && !vipt_vga_a && !vipt_far_a && (|vipt_hit_vec_a))
                : (!shared_resolve_b && !vipt_vga_b && !vipt_far_b && (|vipt_hit_vec_b)));
assign vipt_resolve_hit = vipt_resolve_valid && vipt_resolve_hit_core;
// synthesis translate_off
// P2i Lab: the old expression of vipt_resolve_hit, every cycle out of reset ("P2I WBTOK MISMATCH").
wire p2i_wbtok_l1_hit_old = vipt_resolve_valid && cache_enable &&
                            !shared_resolve &&
                            (vipt_resolve_phys_addr[31:17] != 15'h5) &&
                            !beyond_ram(vipt_resolve_phys_addr[31:22], ramin) &&
                            (|vipt_hit_vec);
always @(posedge clk)
    if (!reset && (vipt_resolve_hit !== p2i_wbtok_l1_hit_old))
        $fatal(1, "P2I WBTOK MISMATCH: L1 vipt_resolve_hit %0d old %0d (resolve_valid %0d cache_enable %0d hit core %0d)",
               vipt_resolve_hit, p2i_wbtok_l1_hit_old, vipt_resolve_valid, cache_enable,
               vipt_resolve_hit_core);
// synthesis translate_on
// Fill straight from a direct-load probe miss: the probe's preread holds the
// set's tags and PLRU and its translation is final, so the line is requested
// without a CPU-port request and its second lookup. A probe that preread
// during a fill may miss a line that fill has just installed, so it takes
// the CPU port, whose lookup sees the installed tag.
// P2i Lab (tlbsel): the terms of each address, selected last.
// P2i Lab (fillnext, the Fast core only, 2026-12-15): such a miss found in the very clock a fill
// takes its last dword starts its own fill on that edge, and its request goes out in the next clock.
// It used to find the cache busy and try again two clocks later. A probe of the set being filled
// waits as before (probe_in_fill_r: the tags and the PLRU it read are older than the new line).
// +p2i_fillnext_off (simulation): as before. +p2i_fillnext_break=N (simulation only, broken versions
// for the tests): 1, the new line keeps the former one's set; 2, a probe of the set being filled too.
`ifdef P2I_CORE_FAST
localparam bit FILLNEXT = 1'b1;
`else
localparam bit FILLNEXT = 1'b0;
`endif
logic       fillnext_off_sim = 1'b0;
logic [3:0] fillnext_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_fillnext_off")) fillnext_off_sim = 1'b1;
    if (!$value$plusargs("p2i_fillnext_break=%d", fillnext_break_sim)) fillnext_break_sim = 4'd0;
end
// synthesis translate_on
wire fill_last_word;                     // the fill's last dword (below)
wire fill_ends_now = FILLNEXT && !fillnext_off_sim && (state == S_FILL) && mem_resp_valid &&
                     fill_last_word && !wide_fill_install && !mem_line_resp_valid;
wire fill_open_now = !cpu_valid_nf && (((state == S_IDLE) && ready_r && !probe_in_fill_r) ||          // (fsnf)
                                       (fill_ends_now && (!probe_in_fill_r || (fillnext_break_sim == 4'd2))));
wire vipt_fill_start_now = vipt_resolve_valid && vipt_resolve_fill && cache_enable &&
                           (vipt_sel_a ? (!shared_resolve_a && !vipt_vga_a && !(vipt_out_a && ramin[2]) && !(|vipt_hit_vec_a))
                                       : (!shared_resolve_b && !vipt_vga_b && !(vipt_out_b && ramin[2]) && !(|vipt_hit_vec_b))) &&
                           fill_open_now;
assign vipt_fill_start = vipt_fill_start_now;
// synthesis translate_off
// "P2I RAMIN" (ramin): no line is ever filled that the RAM does not hold
longint p2i_rin_n = 0, p2i_rin_l = 0;
logic   p2i_rin_off_sim = 1'b0;            // (a name in _sim: a saved state of the whole-system simulator does not bring its own)
initial if ($test$plusargs("p2i_ramin_off")) p2i_rin_off_sim = 1'b1;
always @(posedge clk) if (!reset && !p2i_rin_off_sim) begin
    if ((state == S_FILL) && ((fill_line[31:17] == 15'h5) || ({fill_line, 4'd0} >= (32'h0100_0000 << ramin[1:0]))))     // (by arithmetic: not the function that decides)
        $fatal(1, "P2I RAMIN: a line at %08x is filled, beyond the RAM (size code %0d) or in the VGA window", {fill_line, 4'd0}, ramin[1:0]);
    if (vipt_resolve_valid && vipt_resolve_fill && beyond_ram(vipt_resolve_phys_addr[31:22], {1'b1, ramin[1:0]})) p2i_rin_n <= p2i_rin_n + 1;
    if (vipt_fill_start_now) p2i_rin_l <= p2i_rin_l + 1;
end
final $display("[l1_cache] ramin coverage: probes beyond the RAM %0d (with paging off or a class not yet told), lines filled at a probe %0d", p2i_rin_n, p2i_rin_l);
// synthesis translate_on
// synthesis translate_off
// P2I FSNF: no probe's miss resolves in the clock in which a direct store is refused by its segment check
always @(posedge clk)
    if (!reset && (cpu_valid_nf !== cpu_valid) &&
        (!cpu_valid_nf || (vipt_resolve_valid && vipt_resolve_fill && cache_enable &&
                           (((state == S_IDLE) && ready_r && !probe_in_fill_r) || (fill_ends_now && !probe_in_fill_r)))))
        $fatal(1, "P2I FSNF MISMATCH: a probe resolves beside a direct store that its segment check refuses (state %0d)", state);
// synthesis translate_on
// P2i Lab (fillrp, the Fast core only, 2026-12-15): a probe that misses while a line is being filled
// may look for a dword of that line which has not come yet, or for another line, whose fill cannot
// start yet: data_access tries a direct load's probe again from its replay slot (every other cycle)
// until it hits or starts its own fill. It used to go through paging, wait for the whole line and
// be looked up again. +p2i_fillrp_off (simulation): as before.
`ifdef P2I_CORE_FAST
localparam bit FILLRP = 1'b1;
`else
localparam bit FILLRP = 1'b0;
`endif
logic fillrp_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fillrp_off")) fillrp_off_sim = 1'b1;
// synthesis translate_on
assign vipt_miss_retry = FILLRP && !fillrp_off_sim && ((state == S_FILL) || probe_in_fill_r);
// P2i Lab (l1early, fillnow; the Fast core only, 2026-12-15): two cycles less per data cache miss.
// l1early: a miss asks memory in the cycle that finds it (a probe's resolve in S_IDLE, a read's
// S_LOOKUP) when no store is waiting in the port registers; it used to ask in S_FILL, a cycle later
// (and still does behind a store), and only once the memory bus was free: the request now waits in
// the port registers, and bus_unit lets the answers on their way come in first. The address is
// loaded in every cycle in which the port is free, so that only mem_valid_r and fill_requested wait
// for the tag compare.
// fillnow: the missing dword of a fill started by a probe goes to the data unit in the cycle it
// arrives, patched from the store queue as before; it used to pass through dout_r. A wide backend's
// line (mem_line_resp_valid) and the CPU port's reads keep their registers.
// +p2i_l1early_off, +p2i_fillnow_off (simulation): as before. Broken versions for the tests
// (simulation only): +p2i_l1early_break=1, a miss found in S_LOOKUP asks for the probe's address;
// 2, the request takes the port registers from a store; +p2i_fillnow_break=1, without the store queue's
// bytes; 2, the dword is given again a cycle later.
`ifdef P2I_CORE_FAST
localparam bit FASTMISS = 1'b1;
`else
localparam bit FASTMISS = 1'b0;
`endif
logic       l1early_off_sim = 1'b0, fillnow_off_sim = 1'b0;
logic [3:0] l1early_break_sim = 4'd0, fillnow_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_l1early_off")) l1early_off_sim = 1'b1;
    if ($test$plusargs("p2i_fillnow_off")) fillnow_off_sim = 1'b1;
    if (!$value$plusargs("p2i_l1early_break=%d", l1early_break_sim)) l1early_break_sim = 4'd0;
    if (!$value$plusargs("p2i_fillnow_break=%d", fillnow_break_sim)) fillnow_break_sim = 4'd0;
end
// synthesis translate_on
wire l1early = FASTMISS && !l1early_off_sim;
wire fillnow = FASTMISS && !fillnow_off_sim;
// the memory port is free in this cycle: a miss found now may ask (no store drain is launched in
// such a cycle: drain_block_state; checked in simulation)
wire early_port = l1early && (!mem_valid_r || (l1early_break_sim == 4'd2));
wire [31:0] early_addr = ((state != S_LOOKUP) || (l1early_break_sim == 4'd1)) ? vipt_resolve_phys_addr
                                                                              : req_addr_r;
wire fill_target_now = fillnow && (state == S_FILL) && fill_direct_r && mem_resp_valid &&
                       !wide_fill_install && !mem_line_resp_valid &&
                       (fill_count == fill_target_word) && !fill_target_returned;
logic [31:0] fill_word_data;             // the fill's current dword, with the store queue's bytes (below)
assign vipt_fill_resp_valid = fill_resp_valid_r || fill_target_now;
assign vipt_fill_resp_data = (fillnow && !fill_resp_valid_r)
                           ? ((fillnow_break_sim == 4'd1) ? mem_dout : fill_word_data) : dout_r;
assign fill_now = fillnow && !fill_resp_valid_r;                         // P2i Lab (dinmem)
assign fill_dout_r = dout_r;
wire [BRAM_ADDR_BITS-1:0] req_bram_addr = {req_set_r, req_word_r};
// P2i Lab: no store-queue factor. ready_r is only set together with S_IDLE and a store queue
// that is not full (ready_when_idle in a cycle with no enqueue, or the S_LOOKUP store's
// storeq_count_wr_next != STOREQ_DEPTH_VALUE, the count it leaves), so in arm 1 of accept_cpu
// the old factor (!cpu_write || cpu_protect_write || storeq_can_accept) was always 1. It put the
// request's address compare (cpu_protect_write) and mem_ready (storeq_can_accept) on arm 1,
// hence on state / ready_r / req_valid_r (cpu_write still reaches accept_cpu through
// lookup_wr_accept). Checked in simulation after the FSM ("P2I DC_ACCEPT MISMATCH").
wire can_accept_cpu = (state == S_IDLE) && !reset;
wire ready_when_idle = !reset && storeq_can_accept;
// Store pipelining, like the i486 write buffer taking one store per clock:
// while a store enqueues in S_LOOKUP, accept the next store and preread its
// set on the free RAM read port. lookup_wr_room_r holds the queue capacity for
// that store, computed when the current store was accepted. The opening is
// registered state only: requesters see it through cpu_wr_ready without any
// address, TLB or request-type term.
reg  lookup_wr_room_r;
wire lookup_store_busy = (state == S_LOOKUP) && req_valid_r &&
                         req_write_r && !req_protect_write_r;
wire lookup_wr_open = lookup_store_busy && lookup_wr_room_r && !store_patch_busy;
assign cpu_wr_ready = ready_r || lookup_wr_open;
wire lookup_wr_accept = cpu_valid && cpu_write && lookup_wr_open;
wire accept_cpu = (cpu_valid && ready_r && can_accept_cpu) || lookup_wr_accept;
wire [29:0] req_addr_dw = req_addr_r[31:2];
wire [29:0] fill_addr_dw = {fill_line, fill_count};                      // (fillown)
// The fill's last dword: the one before its first (word 0 unless wrapping).
assign fill_last_word = LINE_WRAP ? ((fill_count + 1'b1) == fill_target_word)
                                  : (fill_count == {WORD_OFFSET_BITS{1'b1}});
logic [31:0] lookup_forward_data;
logic [31:0] bypass_forward_data;
logic [127:0] wide_line_data;
wire lookup_read_hit_now = (state == S_LOOKUP) && req_valid_r &&
                           !req_write_r && !req_uncacheable_r && lookup_hit;

// P2i Lab (doutsel, timing only, 2026-12-17): the answer is taken with cpu_resp_valid only, so its select needs no hit:
// resp_valid_r is never set in S_LOOKUP (it comes from S_FILL or S_BYPASS_WAIT, which leave to S_IDLE).
// Check "P2I DOUTSEL" (simulation). +p2i_doutsel_break=1 (simulation only, a broken version for it): a fill's answer
// is taken from the lookup.
logic [3:0] doutsel_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_doutsel_break=%d", doutsel_break_sim)) doutsel_break_sim = 4'd0;
always @(posedge clk)
    if (!reset && cpu_resp_valid && (cpu_dout !== (lookup_read_hit_now ? lookup_forward_data : dout_r)))
        $fatal(1, "P2I DOUTSEL MISMATCH: %08x, with the hit %08x (state %0d hit %b resp %b)",
               cpu_dout, lookup_read_hit_now ? lookup_forward_data : dout_r, state, lookup_read_hit_now, resp_valid_r);
// synthesis translate_on
assign cpu_dout = ((state == S_LOOKUP) || (doutsel_break_sim == 4'd1)) ? lookup_forward_data : dout_r;
assign cpu_resp_valid = lookup_read_hit_now || resp_valid_r;

// Uncacheable reads cannot bypass posted stores.  Besides preserving normal
// memory ordering, VGA reads depend on all earlier planar writes being visible.
// Keep draining while such a read waits, then reserve the memory port once the
// queue is empty.
// A probe resolving this cycle may start a line fill (vipt_fill_start): keep
// the memory port free for it rather than posting a store ahead of the read,
// unless the store queue is full.
reg  probe_resolving_r;
wire drain_block_state = (state == S_RESET_INIT) || (state == S_FILL) ||
                         (probe_resolving_r && vipt_resolve_fill && !storeq_full) ||
                         (state == S_BYPASS_WAIT) ||
                         ((state == S_LOOKUP) && !req_protect_write_r && !req_write_r &&
                          (req_uncacheable_r ? storeq_empty : !lookup_hit));
wire drain_issue_now = !storeq_empty && !storeq_draining && !mem_valid_r &&
                       !mem_busy && !drain_block_state;

wire [STOREQ_IDX_BITS-1:0] storeq_prev = storeq_prev_idx(storeq_head);
wire storeq_merge_lookup = !storeq_empty && storeq_valid[storeq_prev] &&
                           (storeq_addr[storeq_prev] == req_addr_r[31:2]) &&
                           !req_uncacheable_r &&
                           !(storeq_prev == storeq_tail && storeq_draining);
// The S_LOOKUP write merging into the very entry the drain is launching
// this cycle: fold the incoming bytes into the launch latch too.
wire storeq_merge_wr_now = (state == S_LOOKUP) && req_write_r &&
                           !req_protect_write_r && storeq_merge_lookup;
wire drain_merge_now = storeq_merge_wr_now && (storeq_prev == storeq_tail);
// Store-queue count after this cycle's enqueue, including a simultaneously
// completing drain.  Drives the post-write ready_r so a full queue is seen
// immediately despite the one-cycle-late enqueue.
wire storeq_dequeuing = storeq_draining && mem_ready;
wire [STOREQ_CNT_BITS-1:0] storeq_count_wr_next =
     storeq_merge_lookup ? (storeq_dequeuing ? storeq_count - 1'b1 : storeq_count)
                         : (storeq_dequeuing ? storeq_count : storeq_count + 1'b1);

// P2i Lab: the forwarding from the store queue without rotating the slots by storeq_tail
// and without merging them one after the other: for each byte lane the youngest live slot
// whose dword matches and whose byte enable is set wins. That slot is the one that owns the
// byte (storeq_own_be_r), so the selection is one AND per slot.
// Same result as the age-ordered merge chain it replaces, on the same cycle.
// P2i Lab (sqfill, timing only, 2026-12-17): the line part of the compares with the fill's current dword, a clock ahead:
// in S_FILL neither the slots' addresses (no store enters the queue then) nor the request's address change, and memory
// gives the first dword in S_FILL's second clock at the earliest (the request is accepted in the first one, bus_unit's
// dcache_rd_pending counts from the clock behind it). The 30-bit compares stood in front of fill_word_data, which goes to the
// waiting load in the same clock (fillnow). Check: the fill column of "P2I STOREQ FORWARD MISMATCH" in the clocks in which
// the dword is taken. +p2i_sqfill_break=1 (simulation only, a broken version for it): the compare of two clocks ago.
logic [STOREQ_DEPTH-1:0] sqf_fl_r, sqf_fl_rr;
logic [3:0] sqfill_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sqfill_break=%d", sqfill_break_sim)) sqfill_break_sim = 4'd0;
always_ff @(posedge clk) sqf_fl_rr <= sqf_fl_r;
// synthesis translate_on
always_ff @(posedge clk)
    for (int i = 0; i < STOREQ_DEPTH; i++)
        sqf_fl_r[i] <= (storeq_addr[i][29:2] == fill_line);              // (fillown)
wire [STOREQ_DEPTH-1:0] sqf_fl = (sqfill_break_sim == 4'd1) ? sqf_fl_rr : sqf_fl_r;
// P2i Lab (sqfreg, timing only, 2026-12-20): the whole compare, the dword's number in the line too, for the dword that comes next: the
// count of the dwords moves only with a dword that memory gives, and the compare follows it in the same clock. It stood in front of
// the missing dword's way to the load that waits for it: the longest one of two compiles out of six. The same check.
// +p2i_sqfreg_break (simulation only, a broken version for it): the compare does not follow the count.
logic sqfreg_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sqfreg_break")) sqfreg_break_sim = 1'b1;
// synthesis translate_on
wire                         fill_adv = (state == S_FILL) && (wide_fill_install || (!mem_line_resp_valid && mem_resp_valid)) && !sqfreg_break_sim;
wire  [WORD_OFFSET_BITS-1:0] fill_cnt_n = fill_adv ? fill_count + 1'b1 : fill_count;
logic [STOREQ_DEPTH-1:0]     sqf_mw_r;
always_ff @(posedge clk)
    for (int i = 0; i < STOREQ_DEPTH; i++)
        sqf_mw_r[i] <= (storeq_addr[i][29:2] == fill_line) && (storeq_addr[i][1:0] == fill_cnt_n);
// P2i Lab (sqfcmp, timing only, 2026-12-17): the compares of the request with every store of the queue, in the shape that the
// FPGA needs: three address bits in one LUT, six of these in the next, the two halves and the byte's mask in the third.
// Written as one 30-bit compare, Quartus made a chain of five LUTs of it, the start of the slowest path into OPR_R.
// Check: "P2I STOREQ FORWARD" (the former merge). +p2i_sqfcmp_break=1 (simulation only): bits 9:7 are not compared.
logic sqfcmp_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sqfcmp_break")) sqfcmp_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire [10*STOREQ_DEPTH-1:0] sqf_g;     // [0]: bits 4:2, [1]: bits 7:5 .. [9]: bits 31:29
`Z486_KEEP_NODE wire [STOREQ_DEPTH-1:0]    sqf_hi;    // bits 31:14
`Z486_KEEP_NODE wire [STOREQ_DEPTH-1:0]    sqf_lo;    // bits 13:2 and the entry is there
genvar sqc;
generate
for (sqc = 0; sqc < STOREQ_DEPTH; sqc = sqc + 1) begin : sqf_cmp
    wire [29:0] sqx = storeq_addr[sqc] ^ {req_addr_sqf_r, req_addr_r[3:2]};
    assign sqf_g[10*sqc +: 10] = {~|sqx[29:27], ~|sqx[26:24], ~|sqx[23:21], ~|sqx[20:18], ~|sqx[17:15],
                                  ~|sqx[14:12], ~|sqx[11:9], ~|sqx[8:6], ~|sqx[5:3] || sqfcmp_break_sim, ~|sqx[2:0]};
    assign sqf_hi[sqc] = &sqf_g[10*sqc + 4 +: 6];
    assign sqf_lo[sqc] = storeq_valid[sqc] && (&sqf_g[10*sqc +: 4]);
end
endgenerate
logic [STOREQ_DEPTH-1:0] sqf_m_req, sqf_m_fill, sqf_m_line;
`Z486_KEEP_NODE logic [3:0]  sqf_fw_be;                                  // P2i Lab (dinmem): the fill's current dword in the queue
`Z486_KEEP_NODE logic [31:0] sqf_fw_data;
assign fill_sq_be = sqf_fw_be;
assign fill_sq_data = sqf_fw_data;
always_comb begin : sqf_forward
    logic [STOREQ_DEPTH-1:0] win;
    logic [7:0] v;
    for (int i = 0; i < STOREQ_DEPTH; i++) begin
        // P2i Lab (sqfcopy): the line part of the three compares from req_addr_r's copy
        sqf_m_req[i]  = sqf_hi[i] && sqf_lo[i];                                                // (sqfcmp)
        sqf_m_fill[i] = storeq_valid[i] && ((sqfill_break_sim == 4'd1) ? (sqf_fl[i] && (storeq_addr[i][1:0] == fill_count))   // (sqfill)
                                                                       : sqf_mw_r[i]);                                        // (sqfreg)
        sqf_m_line[i] = storeq_valid[i] && sqf_fl[i];       // (fillown) the fill's line, as sqf_m_fill: from the fill's second clock
    end
    lookup_forward_data = 32'd0;
    fill_word_data = mem_dout;
    bypass_forward_data = mem_dout;
    wide_line_data = mem_line_dout;
    for (int b = 0; b < 4; b++) begin
        // the request's dword: the cache lookup and the bypass of a fill
        for (int i = 0; i < STOREQ_DEPTH; i++) win[i] = sqf_m_req[i] && storeq_own_be_r[i][b];
        v = 8'h00;
        for (int i = 0; i < STOREQ_DEPTH; i++) if (win[i]) v = v | storeq_data[i][8*b +: 8];
        // P2i Lab (oprlate): the store queue's byte, and the way's behind its gate: one LUT (v is 0 without a match)
        lookup_forward_data[8*b +: 8] = v | ({8{!(|win)}} & (lw_01[8*b +: 8] | lw_23[8*b +: 8]));
        if (|win) bypass_forward_data[8*b +: 8] = v;
        // the fill's current dword
        for (int i = 0; i < STOREQ_DEPTH; i++) win[i] = sqf_m_fill[i] && storeq_own_be_r[i][b];
        v = 8'h00;
        for (int i = 0; i < STOREQ_DEPTH; i++) if (win[i]) v = v | storeq_data[i][8*b +: 8];
        sqf_fw_be[b] = |win;                                             // (dinmem)
        sqf_fw_data[8*b +: 8] = v;
        if (|win) fill_word_data[8*b +: 8] = v;
        // the four dwords of the request's line
        for (int d = 0; d < 4; d++) begin
            for (int i = 0; i < STOREQ_DEPTH; i++)
                win[i] = sqf_m_line[i] && (storeq_addr[i][1:0] == d[1:0]) && storeq_own_be_r[i][b];
            v = 8'h00;
            for (int i = 0; i < STOREQ_DEPTH; i++) if (win[i]) v = v | storeq_data[i][8*b +: 8];
            if (|win) wide_line_data[32*d + 8*b +: 8] = v;
        end
    end
end

// The former age-ordered merge chain, kept for the simulation check below only.
// synthesis translate_off
logic [31:0] sqf_ref_lookup, sqf_ref_fill, sqf_ref_bypass;
logic [127:0] sqf_ref_wide;
always_comb begin
    sqf_ref_lookup = lookup_way_data;
    sqf_ref_fill = mem_dout;
    sqf_ref_bypass = mem_dout;
    sqf_ref_wide = mem_line_dout;
    for (int k = 0; k < STOREQ_DEPTH; k++) begin
        if (k < storeq_count) begin
            sqf_ref_lookup = forward_storeq_slot(sqf_ref_lookup, storeq_valid[storeq_age_idx(storeq_tail, k)], storeq_addr[storeq_age_idx(storeq_tail, k)], storeq_data[storeq_age_idx(storeq_tail, k)], storeq_be[storeq_age_idx(storeq_tail, k)], req_addr_dw);
            sqf_ref_fill = forward_storeq_slot(sqf_ref_fill, storeq_valid[storeq_age_idx(storeq_tail, k)], storeq_addr[storeq_age_idx(storeq_tail, k)], storeq_data[storeq_age_idx(storeq_tail, k)], storeq_be[storeq_age_idx(storeq_tail, k)], fill_addr_dw);
            sqf_ref_bypass = forward_storeq_slot(sqf_ref_bypass, storeq_valid[storeq_age_idx(storeq_tail, k)], storeq_addr[storeq_age_idx(storeq_tail, k)], storeq_data[storeq_age_idx(storeq_tail, k)], storeq_be[storeq_age_idx(storeq_tail, k)], req_addr_dw);
            sqf_ref_wide = forward_storeq_line_slot(sqf_ref_wide, storeq_valid[storeq_age_idx(storeq_tail, k)], storeq_addr[storeq_age_idx(storeq_tail, k)], storeq_data[storeq_age_idx(storeq_tail, k)], storeq_be[storeq_age_idx(storeq_tail, k)], fill_line);      // (fillown)
        end
    end
end
logic p2i_fl2 = 1'b0;       // (fillown) the fill's line stood in the clock before too: its registered compares count
always @(posedge clk) p2i_fl2 <= !reset && (state == S_FILL) && !vipt_fill_start_now;
integer sqf_errors = 0;
always @(posedge clk) begin
    if (!reset) begin
        if (sqf_ref_lookup !== lookup_forward_data ||
            (((state == S_FILL) && mem_resp_valid && !wide_fill_install) && sqf_ref_fill !== fill_word_data) ||
            sqf_ref_bypass !== bypass_forward_data || (p2i_fl2 && (state == S_FILL) && (sqf_ref_wide !== wide_line_data))) begin
            if (sqf_errors < 8)
                $display("[l1_cache] P2I STOREQ FORWARD MISMATCH at %0t: lookup %h/%h fill %h/%h bypass %h/%h",
                         $time, sqf_ref_lookup, lookup_forward_data, sqf_ref_fill, fill_word_data,
                         sqf_ref_bypass, bypass_forward_data);
            sqf_errors = sqf_errors + 1;
        end
        for (int i = 0; i < STOREQ_DEPTH; i++) begin
            automatic int ai = (i >= storeq_tail) ? i - storeq_tail : i + STOREQ_DEPTH - storeq_tail;
            if (storeq_valid[i] !== (ai < storeq_count)) begin
                if (sqf_errors < 8)
                    $display("[l1_cache] P2I STOREQ VALID MISMATCH at %0t: slot %0d valid %b age %0d count %0d",
                             $time, i, storeq_valid[i], ai, storeq_count);
                sqf_errors = sqf_errors + 1;
            end
            // the own mask of a valid slot: its bytes minus those of every younger valid slot
            // of the same dword (ages from storeq_tail)
            if (storeq_valid[i]) begin
                automatic logic [3:0] exp_own = storeq_be[i];
                for (int j = 0; j < STOREQ_DEPTH; j++) begin
                    automatic int aj = (j >= storeq_tail) ? j - storeq_tail : j + STOREQ_DEPTH - storeq_tail;
                    if (i != j && storeq_valid[j] && aj > ai && storeq_addr[j] == storeq_addr[i])
                        exp_own = exp_own & ~storeq_be[j];
                end
                if (storeq_own_be_r[i] !== exp_own) begin
                    if (sqf_errors < 8)
                        $display("[l1_cache] P2I STOREQ OWNBE MISMATCH at %0t: slot %0d own %b expected %b",
                                 $time, i, storeq_own_be_r[i], exp_own);
                    sqf_errors = sqf_errors + 1;
                end
            end
        end
    end
end
final if (sqf_errors != 0) $display("[l1_cache] P2I STOREQ CHECK: %0d errors", sqf_errors);
// synthesis translate_on

// Preread runs on every ready idle cycle, with no cpu_valid/TLB gating: when
// no request is accepted the preread results are garbage that S_LOOKUP never
// sees (it is only entered on accept_cpu).  This keeps the TLB-hit cone off
// the wide rd_*_r register enables.
wire idle_preread = (state == S_IDLE) && ready_r;
// The store-pipelining preread, likewise ungated by the late accept.
wire lookup_wr_preread = lookup_wr_open;
// A posted store patches at most one data way during S_LOOKUP.  The inferred
// cache RAMs have an independent read port, so a VIPT lookup can preread the
// next load in that cycle, in the store's set too: a read that races the patch
// takes the registered patch value (vipt_patch_fwd_hit). Store hits change no
// tag, and a probe that misses falls back to the paging path, which chooses
// any victim from current PLRU state.
wire store_lookup_preread = (state == S_LOOKUP) && req_valid_r &&
                            req_write_r && !req_protect_write_r;
// Store hits patch the cache before it can accept another probe; store misses
// have no matching line, and later fills are patched before the tag is valid.
// Capacity is a registered-state fact. Demand arbitration must not feed back
// through D2 issue; a denied speculative probe is replayed by the CPU.
// Hit-under-fill: once a fill has returned the missing dword to its
// requester, VIPT probes may read the other lines while the rest of the line
// streams in on the write port. A probe miss retries through the CPU
// interface, which waits for the fill; demand requests and stores still do.
// P2i Lab (prbopen, timing only, 2026-12-17): that is one register, written where its two parts are, and the idle state's preread is
// ready_r alone (it is 1 only there). The port's readiness goes into the issue of nearly every instruction: five of the slowest
// families of circuits began at the state's decoding. Check "P2I PRBOPEN"; +p2i_prbopen_break=1, 2 (simulation only, broken
// versions for it): the port stays open behind a fill's last dword; it does not open during a fill.
reg  fprobe_r = 1'b0;
logic [1:0] prbopen_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_prbopen_break=%d", prbopen_break_sim)) prbopen_break_sim = 2'd0;
longint p2i_pbo_n = 0;
always @(posedge clk) if (!reset) begin
    if ((fprobe_r !== ((state == S_FILL) && fill_target_returned)) || (ready_r && (state != S_IDLE)))
        $fatal(1, "P2I PRBOPEN MISMATCH: open %b, the fill's target came %b, ready %b (state %0d)", fprobe_r, fill_target_returned, ready_r, state);
    if (fprobe_r && vipt_probe_valid) p2i_pbo_n <= p2i_pbo_n + 1;
end
final $display("[l1_cache] prbopen coverage: probes during a fill %0d", p2i_pbo_n);
// synthesis translate_on
wire fill_probe_open = fprobe_r;
// P2i Lab (fillhit): the probed dword of the line being filled is in the RAM, or is written in this
// cycle: the dwords come in order from the line's first one (fill_target_word when they wrap)
wire [WORD_OFFSET_BITS-1:0] fill_first_word = LINE_WRAP ? fill_target_word : {WORD_OFFSET_BITS{1'b0}};
wire [WORD_OFFSET_BITS-1:0] probe_word_order = vipt_probe_word - fill_first_word;
wire [WORD_OFFSET_BITS-1:0] fill_words_in = fill_count - fill_first_word;
wire fill_word_here = fillhit && ((probe_word_order < fill_words_in) ||
                                  ((vipt_probe_word == fill_count) && (mem_resp_valid || wide_fill_install)) ||
                                  (fillhit_break_sim == 4'd1));
// P2i Lab (spre2): the first S_SPRE cycle takes one more probe (data_access sends only the next
// direct load's D2 probe there, spre_c1_r): the store's own preread moves to a second S_SPRE cycle
// (spre_def_r), in which nothing else reads the RAM. A probe that resolves in either cycle on the
// store's dword takes the store's bytes (vipt_lookup_store_match). +p2i_spre2_off (simulation
// only): one S_SPRE cycle with no probe in it (the former rule).
logic spre2_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_spre2_off")) spre2_off_sim = 1'b1;
// synthesis translate_on
reg  spre_def_r;                       // the second S_SPRE cycle: the store's deferred preread
wire spre_open = (state == S_SPRE) && !spre_def_r && !spre2_off_sim;
`Z486_KEEP_NODE wire prb_other = store_lookup_preread || spre_open;                // (prbopen)
assign vipt_probe_ready = ready_r || fprobe_r || prb_other;
wire vipt_probe_fire = vipt_probe_valid &&
                       (ready_r || fprobe_r || prb_other) &&
                       !cpu_preread_priority;
// When an accepted demand store owns the preread RAM at the same page offset,
// its RAM address is also the exact VIPT lookup address. Share that read
// instead of rejecting and replaying the younger instruction. Demand reads
// retain exclusive priority and the existing replay contract.
wire vipt_probe_share = vipt_probe_valid && cpu_preread_priority &&
                        idle_preread && cpu_write &&
                        (vipt_probe_set == cpu_preread_set) &&
                        (vipt_probe_word == cpu_preread_word);
assign vipt_probe_accepted = vipt_probe_fire || vipt_probe_share;
// P2i Lab (pshare, 2026-12-07): the sharing arm in two parts. Its address-free conditions
// (vipt_probe_share_cand) go out in this clock; the set/word equality (the probe's page offset is the EA
// adder's sum, the latest input) is registered here (vipt_share_eq_r), and data_access's two D2 probed
// flags (the EX token's vipt_load_ex_probed_r, RMW_FAST's rd_fast_probed_r) take the sharing arm one clock
// later as pshare_r && vipt_share_eq_q: the same values in every clock, without the EA adder ->
// issue_mem_linear -> set/word compare -> vipt_probe_share -> vipt_probe_accepted -> data_access route into
// those flags (every worst path of both families in fast11-s1 and zl-s1). vipt_probe_accepted stays for the
// simulation checks; the check is data_access's "P2I PSHARE" (old flags kept beside the new ones).
// +p2i_pshare_break=1 (simulation only, a broken version for that check): the registered equality looks
// at the set only.
logic [3:0] pshare_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pshare_break=%d", pshare_break_sim)) pshare_break_sim = 4'd0;
// synthesis translate_on
assign vipt_probe_share_cand = vipt_probe_valid && cpu_preread_priority &&
                               idle_preread && cpu_write;
wire vipt_probe_share_eq = (vipt_probe_set == cpu_preread_set) &&
                           ((vipt_probe_word == cpu_preread_word) || (pshare_break_sim == 4'd1));
reg  vipt_share_eq_r;
always @(posedge clk)
    vipt_share_eq_r <= vipt_probe_share_eq;
assign vipt_share_eq_q = vipt_share_eq_r;
// Replay is mutually exclusive with a demand request and therefore cannot
// use the address-qualified sharing arm.  Expose the direct acceptance fact
// so its EX capture does not inherit the paging preread address cone.
assign vipt_probe_direct_accepted = vipt_probe_fire;
// P2i Lab (spre): a store presented with cpu_store_yield (a direct store beside the next load's D2
// probe, data_access fast_store_yield) does not hold cpu_preread_priority (cache_unit), so that
// probe fires; the store is accepted all the same (S_IDLE, or behind a store in S_LOOKUP) and
// reads its set and word in S_SPRE on the next cycle, from req_*_r. In S_SPRE nothing else reads
// the RAM: no CPU request (ready_r and cpu_wr_ready are 0) and no probe, but for the one of its
// first cycle (spre2, spre_open above), after which the preread is done in a second S_SPRE cycle.
// +p2i_spre_break=3 (simulation only, a broken version): S_SPRE reads the last probe's set.
// P2i Lab (spred2, timing only, 2026-12-17): a store yields only to a direct load's probe at its issue, and S_SPRE takes only these:
// vipt_probe_d2 says so without the address. Any probe's firing (vipt_probe_fire) waits for the two low bits of an x87 operand
// read's address, the end of the address adder, which stood in front of the state machine. Check "P2I SPRED2".
// +p2i_spred2_break=1 (simulation only, a broken version for it): another probe is taken for the load's.
logic       spred2_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_spred2_break=1")) spred2_break_sim = 1'b1;
// synthesis translate_on
wire vipt_probe_fire_d2 = (vipt_probe_d2 || spred2_break_sim) && !cpu_preread_priority &&
                          (ready_r || fprobe_r || prb_other);                       // (prbopen)
wire spre_go = accept_cpu && cpu_write && cpu_store_yield && vipt_probe_fire_d2;
// P2i Lab (spreq, timing only, 2026-12-20): the two places that choose S_SPRE are reached only by an accepted request: there its
// acceptance (behind the segment check) is not asked again. Check "P2I SPREQ".
wire spre_ns = cpu_write && cpu_store_yield && vipt_probe_fire_d2;
// synthesis translate_off
always @(posedge clk)
    if (!reset && (((state == S_IDLE) && cpu_valid && accept_cpu) || ((state == S_LOOKUP) && req_write_r && !req_protect_write_r && lookup_wr_accept)) &&
        (spre_go !== spre_ns))
        $fatal(1, "P2I SPREQ MISMATCH: a store yields %b, without its acceptance %b (state %0d)", spre_go, spre_ns, state);
// synthesis translate_on
// synthesis translate_off
longint p2i_sd2_n = 0;
always @(posedge clk) if (!reset) begin
    if (((cpu_valid && cpu_write && cpu_store_yield) || (state == S_SPRE)) && (vipt_probe_fire !== vipt_probe_fire_d2))
        $fatal(1, "P2I SPRED2 MISMATCH: a probe fires %b, a load's at its issue %b (state %0d, yield %b)", vipt_probe_fire, vipt_probe_fire_d2,
               state, cpu_store_yield);
    if (spre_go) p2i_sd2_n <= p2i_sd2_n + 1;
end
final $display("[l1_cache] spred2 coverage: stores that yielded the port to a load %0d", p2i_sd2_n);
// synthesis translate_on
wire spre_now = (state == S_SPRE);
reg  [SET_BITS-1:0] spre_probe_set_r;      // simulation only (+p2i_spre_break=3)
always_ff @(posedge clk)
    if (vipt_probe_fire)
        spre_probe_set_r <= vipt_probe_set;
wire [SET_BITS-1:0] spre_set = (spre_break_sim == 4'd3) ? spre_probe_set_r : req_set_r;
// P2i Lab (probesel, timing only, 2026-12-17): the RAMs read at every clock, and the probe's address is taken whenever
// no CPU request holds the port (cpu_preread_priority) and the store of S_SPRE does not read: whether a probe comes and
// is accepted (vipt_probe_fire: for an x87 operand read at its issue, behind the two low bits of the EA adder's sum) no
// longer stands in front of the address nets. A read that nobody asked for is never looked at: rd_*_r are used only in
// the clock after the read of an accepted request (S_LOOKUP) or of an accepted probe (its resolve). In S_SPRE's first
// clock only a direct load's probe comes (vipt_probe_d2, data_access spre_c1_r).
// Check "P2I PROBESEL" (simulation, below the RAMs): the address equals the former select's in every clock whose read is
// used, and what is used equals what the former enable and select left in the registers.
// +p2i_probesel_break=N (simulation only, broken versions for the check): 1, the CPU request's priority is not looked
// at; 2, S_SPRE's first clock reads the probe's address without a probe.
logic [3:0] probesel_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_probesel_break=%d", probesel_break_sim)) probesel_break_sim = 4'd0;
// synthesis translate_on
wire preread_probe = (!cpu_preread_priority || (probesel_break_sim == 4'd1)) &&
                     (!spre_now || (spre_open && (vipt_probe_d2 || (probesel_break_sim == 4'd2))));
wire [SET_BITS-1:0] preread_set =
    preread_probe ? vipt_probe_set : spre_now ? spre_set : cpu_preread_set;
wire [WORD_OFFSET_BITS-1:0] preread_word =
    preread_probe ? vipt_probe_word : spre_now ? req_word_r : cpu_preread_word;
wire [BRAM_ADDR_BITS-1:0] preread_bram_addr = {preread_set, preread_word};
// A store that hits patches the line even while the cache is disabled, so the
// cache stays coherent and can be re-enabled without a flush.
wire data_store_write = (state == S_LOOKUP) && req_valid_r && req_write_r &&
                        !req_protect_write_r && lookup_hit;
wire data_fill_write = (state == S_FILL) &&
                       (mem_resp_valid || wide_fill_install);
wire [1:0] data_write_way = data_store_write ? lookup_way : fill_way;

// P2i Lab (fillsel, timing only, 2026-12-17): whether the probed dword of the line being filled is there: the answer for each dword of
// the line, from registers and memory's answer, then one choice by the probe's address (the address adder's sum, the latest signal
// here), in place of a subtraction, a comparison and an equality behind it. Check "P2I FILLSEL". +p2i_fillsel_break (simulation
// only, a broken version for it): the dword that is written in this clock is not seen.
logic fillsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fillsel_break")) fillsel_break_sim = 1'b1;
// synthesis translate_on
localparam int FS_WORDS = 1 << WORD_OFFSET_BITS;
`Z486_KEEP_NODE wire [FS_WORDS-1:0] fs_out;                     // dword k is not there yet
genvar fs_k;
generate
for (fs_k = 0; fs_k < FS_WORDS; fs_k = fs_k + 1) begin : g_fillsel
    wire [WORD_OFFSET_BITS-1:0] fs_no = fs_k;
    wire [WORD_OFFSET_BITS-1:0] fs_order = fs_no - fill_first_word;
    assign fs_out[fs_k] = fill_probe_open &&
                          !(fillhit && ((fs_order < fill_words_in) ||
                                        ((fs_no == fill_count) && (mem_resp_valid || wide_fill_install) && !fillsel_break_sim) ||
                                        (fillhit_break_sim == 4'd1)));
end
endgenerate
`Z486_KEEP_NODE wire fs_sel = fs_out[vipt_probe_word];
// synthesis translate_off
longint p2i_fillsel_n = 0;
always @(posedge clk) if (!reset && vipt_probe_fire) begin
    if (fs_sel !== (fill_probe_open && !fill_word_here))
        $fatal(1, "P2I FILLSEL MISMATCH: dword %0d of the line being filled (first %0d, next %0d, a dword comes %b): missing %b, before %b",
               vipt_probe_word, fill_first_word, fill_count, mem_resp_valid || wide_fill_install, fs_sel, fill_probe_open && !fill_word_here);
    if (fill_probe_open && (vipt_probe_set == fill_set)) p2i_fillsel_n <= p2i_fillsel_n + 1;
end
final $display("[l1_cache] fillsel coverage: probes in the set of a line being filled %0d", p2i_fillsel_n);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (reset) begin
        fill_probe_mask_r <= 4'h0;
        probe_in_fill_r <= 1'b0;
    end else if (vipt_probe_fire) begin
        fill_probe_mask_r <= (fs_sel && (vipt_probe_set == fill_set)) ? (4'h1 << fill_way) : 4'h0;
        // (fillhit: a probe of another set read nothing that this fill changes: its miss may start its
        // own fill if this one ends in the next cycle; in the fill's set its PLRU would be stale)
        probe_in_fill_r <= fill_probe_open && (!fillhit || (vipt_probe_set == fill_set));
    end
end

always_ff @(posedge clk)
    probe_resolving_r <= !reset && vipt_probe_fire;

wire [BRAM_ADDR_BITS-1:0] data_write_addr = data_store_write ?
                                            req_bram_addr :
                                            {fill_set, fill_count};
wire [31:0] data_write_value = data_store_write ?
                               merge32(lookup_way_data, req_din_r, req_be_r) :
                               wide_fill_install ?
                               wide_fill_line[{fill_count, 5'b0} +: 32] :
                               fill_word_data;

always_ff @(posedge clk) begin
    if (reset)
        patch_fwd_valid_r <= 1'b0;
    else
        patch_fwd_valid_r <= data_store_write ||
                             (fillhit && data_fill_write && (fillhit_break_sim != 4'd2));
    patch_fwd_way_r <= fillhit ? data_write_way : lookup_way;       // P2i Lab (fillhit)
    patch_fwd_addr_r <= fillhit ? data_write_addr : {req_set_r, req_word_r};
    patch_fwd_data_r <= fillhit ? data_write_value
                                : merge32(lookup_way_data, req_din_r, req_be_r);
end

// synthesis translate_off
// A valid demand request always owns the preread, so a pipelined store never
// shares the RAM read port with a VIPT probe.
always @(posedge clk)
    if (!reset && lookup_wr_accept && !cpu_preread_priority && !cpu_store_yield)
        $fatal(1, "L1 pipelined store accepted without preread priority");
// P2i Lab (spre): S_SPRE accepts no request, and a yielding store never coincides with a probe
// that is not let through (cache_unit lowers only the store's own priority: a paging request still
// holds it and the store then prereads as before). spre2: a probe fires in its first cycle only.
always @(posedge clk)
    if (!reset && spre_now && (accept_cpu || (vipt_probe_fire && !spre_open) || vipt_probe_share ||
                               ready_r))
        $fatal(1, "P2I SPRE: S_SPRE with accept %0d probe %0d (open %0d) share %0d ready %0d",
               accept_cpu, vipt_probe_fire, spre_open, vipt_probe_share, ready_r);
// synthesis translate_on

// Keep each tag array in one conventional synchronous-read/synchronous-write
// process. Quartus 17 will not infer a block RAM when the packed valid bit is
// written from the snoop, reset-init, and fill branches of the cache FSM.
wire tag_fill_write = (state == S_FILL) &&
                      (mem_resp_valid || wide_fill_install) &&
                      (fillhit ? (fill_count == fill_first_word) : fill_last_word);
wire tag_clear_all = (state == S_RESET_INIT) || snoop_valid_r;
wire [SET_BITS-1:0] tag_clear_set = (state == S_RESET_INIT) ?
                                    init_set : snoop_set_r;
wire [TAG_RAM_BITS-1:0] tag_fill_entry =
    {{(TAG_RAM_BITS-TAG_BITS-1){1'b0}}, !fill_snooped_r, fill_tag};    // P2i Lab (dmafill)
wire tag_fill_way0 = tag_fill_write && (fill_way == 2'd0);
wire tag_fill_way1 = tag_fill_write && (fill_way == 2'd1);
wire tag_fill_way2 = tag_fill_write && (fill_way == 2'd2);
wire tag_fill_way3 = tag_fill_write && (fill_way == 2'd3);

// synthesis translate_off
// P2i Lab (probesel): the former enable and address, and what they left in the registers
wire p2i_ps_en = idle_preread || lookup_wr_preread || vipt_probe_fire || spre_now;
wire [SET_BITS-1:0] p2i_ps_set =
    vipt_probe_fire ? vipt_probe_set : spre_now ? spre_set : cpu_preread_set;
wire [WORD_OFFSET_BITS-1:0] p2i_ps_word =
    vipt_probe_fire ? vipt_probe_word : spre_now ? req_word_r : cpu_preread_word;
reg [4*TAG_RAM_BITS+130:0] p2i_ps_ref;
wire [4*TAG_RAM_BITS+130:0] p2i_ps_new = {rd_tag_entry3_r, rd_tag_entry2_r, rd_tag_entry1_r, rd_tag_entry0_r,
                                          rd_data3_r, rd_data2_r, rd_data1_r, rd_data0_r, rd_plru_r};
longint p2i_ps_free_n = 0, p2i_ps_spre_n = 0, p2i_ps_none_n = 0;
always @(posedge clk) begin
    if (p2i_ps_en)
        p2i_ps_ref <= {tag_way3[p2i_ps_set], tag_way2[p2i_ps_set], tag_way1[p2i_ps_set], tag_way0[p2i_ps_set],
                       data_way3[{p2i_ps_set, p2i_ps_word}], data_way2[{p2i_ps_set, p2i_ps_word}],
                       data_way1[{p2i_ps_set, p2i_ps_word}], data_way0[{p2i_ps_set, p2i_ps_word}], plru_set[p2i_ps_set]};
    if (!reset) begin
        if ((accept_cpu || vipt_probe_fire || spre_now) &&
            ((preread_set !== p2i_ps_set) || (preread_word !== p2i_ps_word)))
            $fatal(1, "P2I PROBESEL MISMATCH: set %02x word %0d read, the former select %02x %0d (state %0d accept %b fire %b spre %b priority %b)",
                   preread_set, preread_word, p2i_ps_set, p2i_ps_word, state, accept_cpu, vipt_probe_fire, spre_now, cpu_preread_priority);
        if (((state == S_LOOKUP) && req_valid_r && !req_uncacheable_r || probe_resolving_r || vipt_resolve_valid) && (p2i_ps_new !== p2i_ps_ref))
            $fatal(1, "P2I PROBESEL MISMATCH: the registers differ from the former enable's (state %0d resolving %b valid %b)", state, probe_resolving_r, vipt_resolve_valid);
        if (spre_open && (vipt_probe_valid !== vipt_probe_d2))
            $fatal(1, "P2I PROBESEL MISMATCH: in S_SPRE a probe that is not a direct load's at its issue (valid %b, issue %b)",
                   vipt_probe_valid, vipt_probe_d2);
        if (p2i_ps_en && preread_probe && !vipt_probe_fire) p2i_ps_free_n <= p2i_ps_free_n + 1;
        if (!p2i_ps_en) p2i_ps_none_n <= p2i_ps_none_n + 1;
        if (spre_open && vipt_probe_fire) p2i_ps_spre_n <= p2i_ps_spre_n + 1;
    end
end
final $display("[l1_cache] probesel coverage: probe's address without a probe %0d, reads the former enable did not do %0d, probes in S_SPRE %0d",
               p2i_ps_free_n, p2i_ps_none_n, p2i_ps_spre_n);
// synthesis translate_on
always_ff @(posedge clk) begin
    // (probesel: read at every clock)
    rd_tag_entry0_r <= tag_way0[preread_set];
    rd_tag_entry1_r <= tag_way1[preread_set];
    rd_tag_entry2_r <= tag_way2[preread_set];
    rd_tag_entry3_r <= tag_way3[preread_set];
    rd_data0_r <= data_way0[preread_bram_addr];
    rd_data1_r <= data_way1[preread_bram_addr];
    rd_data2_r <= data_way2[preread_bram_addr];
    rd_data3_r <= data_way3[preread_bram_addr];
    rd_plru_r <= plru_set[preread_set];

    // A single process for both ports is recognized as simple dual-port RAM
    // by Vivado and Quartus. The former split-process task form mapped the
    // cache storage to registers in Vivado.
    if (data_store_write || data_fill_write) begin
        case (data_write_way)
            2'd0: data_way0[data_write_addr] <= data_write_value;
            2'd1: data_way1[data_write_addr] <= data_write_value;
            2'd2: data_way2[data_write_addr] <= data_write_value;
            default: data_way3[data_write_addr] <= data_write_value;
        endcase
    end

    if (tag_clear_all || tag_fill_way0)
        tag_way0[tag_fill_way0 ? fill_set : tag_clear_set] <=
            tag_fill_way0 ? tag_fill_entry : '0;
    if (tag_clear_all || tag_fill_way1)
        tag_way1[tag_fill_way1 ? fill_set : tag_clear_set] <=
            tag_fill_way1 ? tag_fill_entry : '0;
    if (tag_clear_all || tag_fill_way2)
        tag_way2[tag_fill_way2 ? fill_set : tag_clear_set] <=
            tag_fill_way2 ? tag_fill_entry : '0;
    if (tag_clear_all || tag_fill_way3)
        tag_way3[tag_fill_way3 ? fill_set : tag_clear_set] <=
            tag_fill_way3 ? tag_fill_entry : '0;
end

// P2i Lab (payfree, timing only, 2026-12-17): the line of a probe that resolves, loaded in every clock in which a fill may start
// from it (S_IDLE, a fill's last dword), started or not; the hit, the translation and the request, which decide, were the
// clock enables of these registers. The line of a request is loaded in every clock of S_LOOKUP in the same way. Check
// "P2I PAYFREE MISMATCH (fill)" (below the state machine). +p2i_payfree_l1_break=N (simulation only, broken versions for it):
// 1, a request's address is not preferred to the probe's; 2, not in a fill's last clock.
logic [1:0] payfree_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_payfree_l1_break=%d", payfree_break_sim)) payfree_break_sim = 2'd0;
// synthesis translate_on
task automatic probe_fill_line;
begin
    if (!((state == S_FILL) && (fillnext_break_sim == 4'd1)))            // (the address: reqsel, below)
        fill_set <= vipt_resolve_phys_addr[SET_MSB:SET_LSB];
    fill_tag <= vipt_resolve_tag;
    if (fillown_break_sim != 2'd2) fill_hi_r <= vipt_resolve_phys_addr[31:PHYS_ADDR_BITS];       // (fillown)
    fill_way <= plru_victim(rd_plru_r);
    fill_plru_r <= rd_plru_r;
    fill_count <= LINE_WRAP ? vipt_resolve_phys_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS]
                            : {WORD_OFFSET_BITS{1'b0}};
    fill_target_word <= vipt_resolve_phys_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];
end
endtask
// A probe's miss starts its line fill (vipt_fill_start_now).
task automatic start_probe_fill;
begin
    ready_r <= 1'b0;
    fill_requested <= early_port;                           // P2i Lab (l1early)
    if (early_port)
        mem_valid_r <= 1'b1;
    fill_target_returned <= 1'b0;
    fprobe_r <= 1'b0;                                       // (prbopen)
    wide_fill_install <= 1'b0;
    fill_direct_r <= 1'b1;
    state <= S_FILL;
end
endtask

always_ff @(posedge clk) begin
    if (reset) begin
        state <= S_RESET_INIT;
        init_set <= {SET_BITS{1'b0}};
        req_valid_r <= 1'b0;
        ready_r <= 1'b0;
        resp_valid_r <= 1'b0;
        dout_r <= 32'h0;
        mem_valid_r <= 1'b0;
        mem_write_r <= 1'b0;
        mem_addr_r <= 32'h0;
        mem_din_r <= 32'h0;
        mem_be_r <= 4'h0;
        mem_burstcount_r <= 8'h0;
        storeq_head <= {STOREQ_IDX_BITS{1'b0}};
        storeq_tail <= {STOREQ_IDX_BITS{1'b0}};
        storeq_count <= {STOREQ_CNT_BITS{1'b0}};
        storeq_draining <= 1'b0;
        lookup_wr_room_r <= 1'b0;
        spre_def_r <= 1'b0;                // P2i Lab (spre2)
        fill_requested <= 1'b0;
        fill_target_returned <= 1'b0;
        fprobe_r <= 1'b0;                                   // (prbopen)
        wide_fill_line <= 128'd0;
        wide_fill_install <= 1'b0;
        fill_direct_r <= 1'b0;
        fill_resp_valid_r <= 1'b0;
        snoop_set_r <= {SET_BITS{1'b0}};
        snoop_valid_r <= 1'b0;
        fill_snooped_r <= 1'b0;
        for (integer i = 0; i < STOREQ_DEPTH; i = i + 1)
            storeq_valid[i] <= 1'b0;
        for (integer i = 0; i < STOREQ_DEPTH; i = i + 1)
            storeq_own_be_r[i] <= 4'h0;
    end else begin
        ready_r <= (state == S_IDLE) && ready_when_idle;
        resp_valid_r <= 1'b0;
        fill_resp_valid_r <= 1'b0;
        snoop_valid_r <= snoop_valid;
        if (snoop_valid)
            snoop_set_r <= snoop_set;
        // P2i Lab (dmafill)
        fill_snooped_r <= (state == S_FILL) && !dmafill_off_sim &&
                          !fill_ends_now &&             // P2i Lab (fillnext): the next line's starts at 0
                          (fill_snooped_r || (snoop_valid && (snoop_set == fill_set)));

        if (mem_valid_r && mem_ready)
            mem_valid_r <= 1'b0;

        if (storeq_draining && mem_ready) begin
            storeq_valid[storeq_tail] <= 1'b0;
            storeq_tail <= storeq_next_idx(storeq_tail);
            storeq_count <= storeq_count - 1'b1;
            storeq_draining <= 1'b0;
        end

        // P2i Lab (l1early): the line a miss of this cycle would ask for; a store drain launched
        // below, an uncacheable read and S_FILL's own request load the registers after it
        if (early_port && ((state == S_IDLE) || (state == S_LOOKUP) || fill_ends_now)) begin
            mem_write_r <= 1'b0;
            mem_addr_r <= LINE_WRAP ? {early_addr[31:2], 2'b00} : {early_addr[31:4], 4'b0000};
            mem_be_r <= 4'hF;
            mem_burstcount_r <= 8'd4;
        end

        // FSM-independent store-queue drain launch (see drain_issue_now).
        if (drain_issue_now) begin
            mem_valid_r <= 1'b1;
            mem_write_r <= 1'b1;
            mem_addr_r <= {storeq_addr[storeq_tail], 2'b00};
            // A same-cycle merge into this very entry (drain_merge_now) must
            // reach memory: latch the merged data/be, matching what the
            // storeq entry itself is updated to this cycle.
            mem_din_r <= drain_merge_now
                       ? merge32(storeq_data[storeq_tail], req_din_r, req_be_r)
                       : storeq_data[storeq_tail];
            mem_be_r <= drain_merge_now ? (storeq_be[storeq_tail] | req_be_r)
                                        : storeq_be[storeq_tail];
            mem_burstcount_r <= 8'd1;
            storeq_draining <= 1'b1;
        end

        case (state)
            S_RESET_INIT: begin
                plru_set[init_set] <= 3'b000;
                if (init_set == LAST_SET) begin
                    state <= S_IDLE;
                    ready_r <= ready_when_idle;
                end else begin
                    init_set <= init_set + 1'b1;
                end
            end

            S_IDLE: begin
                // Wide request captures run on every ready cycle, with no
                // cpu_valid/TLB gating: garbage is captured when nothing is
                // accepted, but S_LOOKUP (the only consumer) is entered on
                // accept_cpu alone.  Keeps the TLB cone off these enables.
                probe_fill_line();                         // P2i Lab (payfree)
                if (ready_r) begin
                    // (reqcap: req_raw_r, req_off_r, req_be_r, req_write_r, req_uncacheable_r, req_pw_* below)
                    req_tag_r <= cpu_tag;
                    req_set_r <= cpu_set;
                    req_word_r <= cpu_word;
                end
                // P2i Lab: accept_cpu needs cpu_valid (both of its arms) and vipt_fill_start_now
                // needs !cpu_valid, so testing cpu_valid first takes the same branch as the old
                // "if (accept_cpu) ... else if (vipt_fill_start_now)": the S_FILL entry and the
                // fill_* / req_addr_r captures below no longer wait for accept_cpu.
                if (cpu_valid) begin
                    if (accept_cpu) begin
                        ready_r <= 1'b0;
                        req_valid_r <= 1'b1;
                        state <= spre_ns ? S_SPRE : S_LOOKUP;   // P2i Lab (spre; spreq)
                    end
                end else if (vipt_fill_start_now) begin
                    start_probe_fill();
                end
                lookup_wr_room_r <= (storeq_count <= STOREQ_CNT_BITS'(STOREQ_DEPTH - 2));
            end

            S_LOOKUP: begin
                req_valid_r <= 1'b0;
                // P2i Lab (payfree): the request's line, for the fill of its miss below
                fill_set <= req_set_r;
                fill_tag <= req_tag_r;
                fill_hi_r <= req_addr_r[31:PHYS_ADDR_BITS];        // (fillown)
                fill_way <= plru_victim(rd_plru_r);
                fill_plru_r <= rd_plru_r;
                fill_count <= LINE_WRAP ? req_word_r : {WORD_OFFSET_BITS{1'b0}};
                fill_target_word <= req_word_r;

                if (req_protect_write_r) begin
                    state <= S_IDLE;
                    ready_r <= ready_when_idle;
                end else if (req_write_r) begin
                    // Store-queue enqueue, moved here from the accept cycle so
                    // its enables come from registered request state instead of
                    // the TLB-gated accept.  All inputs are req_*_r registers.
                    // P2i Lab: the older slots of this dword lose the store's bytes (the
                    // merged or new slot below, written last, takes them).
                    for (integer i = 0; i < STOREQ_DEPTH; i = i + 1)
                        if (sqf_m_req[i])
                            storeq_own_be_r[i] <= storeq_own_be_r[i] & ~req_be_r;
                    if (storeq_merge_lookup) begin
                        // Same-DWORD coalescing: fold into the newest entry.
                        storeq_data[storeq_prev] <= merge32(storeq_data[storeq_prev], req_din_r, req_be_r);
                        storeq_be[storeq_prev] <= storeq_be[storeq_prev] | req_be_r;
                        storeq_own_be_r[storeq_prev] <= storeq_own_be_r[storeq_prev] | req_be_r;
                    end else begin
                        storeq_addr[storeq_head] <= req_addr_r[31:2];
                        storeq_data[storeq_head] <= req_din_r;
                        storeq_be[storeq_head] <= req_be_r;
                        storeq_own_be_r[storeq_head] <= req_be_r;
                        storeq_valid[storeq_head] <= 1'b1;
                        storeq_head <= storeq_next_idx(storeq_head);
                    end
                    storeq_count <= storeq_count_wr_next;
                    if (lookup_hit && !req_uncacheable_r) begin
                        plru_set[req_set_r] <= plru_update(rd_plru_r, lookup_way);
                    end
                    // Capture the pipelined store like S_IDLE does: on the
                    // registered opening, not on the TLB-qualified accept.
                    if (lookup_wr_open) begin
                        // (reqcap; the address: reqsel, below)
                        req_tag_r <= cpu_tag;
                        req_set_r <= cpu_set;
                        req_word_r <= cpu_word;
                    end
                    lookup_wr_room_r <= (storeq_count_wr_next <=
                                         STOREQ_CNT_BITS'(STOREQ_DEPTH - 2));
                    if (lookup_wr_accept) begin
                        req_valid_r <= 1'b1;
                        ready_r <= 1'b0;
                        if (spre_ns)                    // P2i Lab (spre; spreq)
                            state <= S_SPRE;
                    end else begin
                        state <= S_IDLE;
                        ready_r <= (storeq_count_wr_next != STOREQ_DEPTH_VALUE);
                    end
                end else if (req_uncacheable_r) begin
                    if (storeq_empty && !storeq_draining && !mem_valid_r && !mem_busy) begin
                        mem_valid_r <= 1'b1;
                        mem_write_r <= 1'b0;
                        mem_addr_r <= req_addr_r;
                        mem_din_r <= 32'h0;
                        mem_be_r <= req_be_r;
                        mem_burstcount_r <= 8'd1;
                        state <= S_BYPASS_WAIT;
                    end
                end else if (lookup_hit) begin
                    plru_set[req_set_r] <= plru_update(rd_plru_r, lookup_way);
                    state <= S_IDLE;
                    ready_r <= ready_when_idle;
                end else begin
                    fill_requested <= early_port;           // P2i Lab (l1early)
                    if (early_port)
                        mem_valid_r <= 1'b1;
                    fill_target_returned <= 1'b0;
                    wide_fill_install <= 1'b0;
                    fill_direct_r <= 1'b0;
                    state <= S_FILL;
                end
            end

            S_FILL: begin
                if (!fill_requested && !mem_valid_r && (!mem_busy || l1early)) begin
                    mem_valid_r <= 1'b1;
                    mem_write_r <= 1'b0;
                    mem_addr_r <= LINE_WRAP ? {fill_line, fill_target_word, 2'b00}       // (fillown)
                                            : {fill_line, 4'b0000};
                    mem_din_r <= 32'h0;
                    mem_be_r <= 4'hF;
                    mem_burstcount_r <= 8'd4;
                    fill_requested <= 1'b1;
                end

                if (wide_fill_install) begin
                    if (fill_last_word) begin
                        plru_set[fill_set] <= plru_update(fill_plru_r, fill_way);
                        wide_fill_install <= 1'b0;
                        state <= S_IDLE;
                        if (prbopen_break_sim != 2'd1) fprobe_r <= 1'b0;                  // (prbopen)
                        ready_r <= ready_when_idle;
                    end
                    fill_count <= fill_count + 1'b1;
                end else if (mem_line_resp_valid) begin
                    wide_fill_line <= wide_line_data;
                    wide_fill_install <= 1'b1;
                    dout_r <= wide_line_data[{fill_target_word, 5'b0} +: 32];
                    if (fill_direct_r)
                        fill_resp_valid_r <= 1'b1;
                    else
                        resp_valid_r <= 1'b1;
                    fill_target_returned <= 1'b1;
                    if (prbopen_break_sim != 2'd2) fprobe_r <= 1'b1;                      // (prbopen)
                end else if (mem_resp_valid) begin
                    if (fill_count == fill_target_word && !fill_target_returned) begin
                        dout_r <= fill_word_data;
                        if (fill_direct_r)
                            // P2i Lab (fillnow): given in this cycle (fill_target_now)
                            fill_resp_valid_r <= !fillnow || (fillnow_break_sim == 4'd2);
                        else
                            resp_valid_r <= 1'b1;
                        fill_target_returned <= 1'b1;
                        if (prbopen_break_sim != 2'd2) fprobe_r <= 1'b1;                  // (prbopen)
                    end

                    if (fill_last_word) begin
                        // Do NOT restore the other ways' valid bits from the
                        // fill-START snapshot -- a snoop invalidation landing
                        // DURING this fill must survive (same bug as l1_icache).
                        plru_set[fill_set] <= plru_update(fill_plru_r, fill_way);
                        state <= S_IDLE;
                        if (prbopen_break_sim != 2'd1) fprobe_r <= 1'b0;                  // (prbopen)
                        ready_r <= ready_when_idle;
                    end
                    fill_count <= fill_count + 1'b1;
                end
                if (FILLNEXT && fill_ends_now && (payfree_break_sim != 2'd2))
                    probe_fill_line();                      // P2i Lab (payfree)
                if (FILLNEXT && vipt_fill_start_now)        // P2i Lab (fillnext): with the last dword
                    start_probe_fill();
            end

            S_BYPASS_WAIT: begin
                if (mem_resp_valid) begin
                    dout_r <= bypass_forward_data;
                    resp_valid_r <= 1'b1;
                    state <= S_IDLE;
                    ready_r <= ready_when_idle;
                end
            end

            // P2i Lab (spre): the deferred preread of the accepted store (the rd_* registers
            // load from req_set_r / req_word_r this cycle); req_valid_r and req_*_r are kept for
            // S_LOOKUP, ready_r stays 0 (default above). lookup_wr_room_r is worked out again
            // from this cycle's count, as at an accept: nothing enqueues between here and the
            // store's own S_LOOKUP, so room for two now is room for it and the next store there.
            // spre2: a probe that fires in the first S_SPRE cycle has the RAM in it (spre_open):
            // the preread is done in a second one. +p2i_spre_break=5 (simulation only, a broken
            // version for the check): the store goes on to S_LOOKUP with that probe's read.
            S_SPRE: begin
                if (vipt_probe_fire_d2 && (spre_break_sim != 4'd5)) begin       // (spred2)
                    spre_def_r <= 1'b1;
                end else begin
                    state <= S_LOOKUP;
                    spre_def_r <= 1'b0;
                    lookup_wr_room_r <= (storeq_count <= STOREQ_CNT_BITS'(STOREQ_DEPTH - 2));
                end
            end

            default: state <= S_IDLE;
        endcase
    end
end

// P2i Lab (reqsel, fillown, timing only, 2026-12-17): the request's address and its two copies: the CPU port's, in every clock of the
// idle state and in a store's open lookup. A request that stands is accepted with it; without one nobody looks at it: a fill
// that a probe's miss starts has its own address (fill_line).
// Check "P2I PAYFREE MISMATCH (fill)". Broken versions: +p2i_payfree_l1_break=1, the idle state takes the resolving probe's address;
// +p2i_patchcopy_break / +p2i_sqfcopy_break=1, the copy misses the idle state's load while a probe resolves, =2, the open lookup's.
wire req_adr_ce = (state == S_IDLE) || ((state == S_LOOKUP) && !req_protect_write_r && req_write_r && lookup_wr_open);
wire [31:0] req_adr_d = ((payfree_break_sim == 2'd1) && (state == S_IDLE)) ? vipt_resolve_phys_addr : cpu_addr;
always_ff @(posedge clk)
    if (req_adr_ce && !reset) begin
        req_addr_r <= req_adr_d;
        if (!((patchcopy_break_sim == 4'd1) && (state == S_IDLE) && vipt_resolve_valid) && !((patchcopy_break_sim == 4'd2) && (state == S_LOOKUP)))
            req_addr_patch_r <= req_adr_d[31:2];                    // P2i Lab (patchcopy)
        if (!((sqfcopy_break_sim == 4'd1) && (state == S_IDLE) && vipt_resolve_valid) && !((sqfcopy_break_sim == 4'd2) && (state == S_LOOKUP)))
            req_addr_sqf_r <= req_adr_d[31:4];                      // P2i Lab (sqfcopy)
    end

// synthesis translate_off
// P2i Lab (payfree): "P2I PAYFREE MISMATCH (fill)": the registers as the former statements loaded them, compared while they count
reg [SET_BITS-1:0] p2i_pf_set;
reg [TAG_BITS-1:0] p2i_pf_tag;
reg [1:0] p2i_pf_way;
reg [2:0] p2i_pf_plru;
reg [WORD_OFFSET_BITS-1:0] p2i_pf_count, p2i_pf_word;
reg [31:0] p2i_pf_addr;
logic p2i_pf_on = 1'b0;
int p2i_pf_f_n = 0, p2i_pf_l_n = 0, p2i_pf_r_n = 0;
always @(posedge clk) begin
    if (reset) p2i_pf_on <= 1'b0;
    else begin
        if ((state == S_IDLE) && ready_r) p2i_pf_on <= 1'b1;
        if (p2i_pf_on && (state == S_FILL) &&
            ({fill_set, fill_tag, fill_way, fill_plru_r, fill_count, fill_target_word} !==
             {p2i_pf_set, p2i_pf_tag, p2i_pf_way, p2i_pf_plru, p2i_pf_count, p2i_pf_word}))
            $fatal(1, "P2I PAYFREE MISMATCH (fill): set %h tag %h way %0d plru %b count %0d word %0d, before %h %h %0d %b %0d %0d", fill_set,
                   fill_tag, fill_way, fill_plru_r, fill_count, fill_target_word, p2i_pf_set, p2i_pf_tag, p2i_pf_way, p2i_pf_plru,
                   p2i_pf_count, p2i_pf_word);
        if (p2i_pf_on && ((state == S_LOOKUP) || (state == S_BYPASS_WAIT) || (state == S_SPRE)) &&
            (req_addr_r !== p2i_pf_addr))
            $fatal(1, "P2I PAYFREE MISMATCH (fill): the request's address %08x, before %08x (state %0d)", req_addr_r, p2i_pf_addr, state);
        if (p2i_pf_on && (state == S_FILL) && (fill_line !== p2i_pf_addr[31:4]))          // (fillown)
            $fatal(1, "P2I PAYFREE MISMATCH (fill): the line %07x0, before %08x", fill_line, p2i_pf_addr);
        if ((state == S_FILL) && (wide_fill_install || (mem_resp_valid && !mem_line_resp_valid))) p2i_pf_count <= p2i_pf_count + 1'b1;
        if ((state == S_IDLE) && ready_r) p2i_pf_addr <= cpu_addr;
        if ((state == S_LOOKUP) && !req_protect_write_r && req_write_r && lookup_wr_open) p2i_pf_addr <= cpu_addr;
        if ((state == S_LOOKUP) && !req_protect_write_r && !req_write_r && !req_uncacheable_r && !lookup_hit) begin
            p2i_pf_set <= req_set_r; p2i_pf_tag <= req_tag_r; p2i_pf_way <= plru_victim(rd_plru_r); p2i_pf_plru <= rd_plru_r;
            p2i_pf_count <= LINE_WRAP ? req_word_r : {WORD_OFFSET_BITS{1'b0}}; p2i_pf_word <= req_word_r;
            p2i_pf_r_n <= p2i_pf_r_n + 1;
        end
        if (((state == S_IDLE) && !cpu_valid && vipt_fill_start_now) || ((state == S_FILL) && FILLNEXT && vipt_fill_start_now)) begin
            p2i_pf_set <= vipt_resolve_phys_addr[SET_MSB:SET_LSB]; p2i_pf_tag <= vipt_resolve_tag; p2i_pf_way <= plru_victim(rd_plru_r);
            p2i_pf_plru <= rd_plru_r; p2i_pf_word <= vipt_resolve_phys_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];
            p2i_pf_count <= LINE_WRAP ? vipt_resolve_phys_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS] : {WORD_OFFSET_BITS{1'b0}};
            p2i_pf_addr <= vipt_resolve_phys_addr;
            if (state == S_IDLE) p2i_pf_f_n <= p2i_pf_f_n + 1; else p2i_pf_l_n <= p2i_pf_l_n + 1;
        end
    end
end
final $display("[l1_cache] payfree coverage: fills from a probe %0d, of them in a fill's last clock %0d, from a request %0d",
               p2i_pf_f_n + p2i_pf_l_n, p2i_pf_l_n, p2i_pf_r_n);
// synthesis translate_on

// P2i Lab (reqcap): the request registers that only a CPU request loads: in S_IDLE in every clock in which a request may
// come, and in the open lookup of a store (lookup_wr_open: S_LOOKUP, a store that writes).
// +p2i_reqcap_break=N (simulation only, broken versions for the check): 1, the second load is missing; 2, the middle
// part of the BIOS area's decode is left out.
logic [3:0] reqcap_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_reqcap_break=%d", reqcap_break_sim)) reqcap_break_sim = 4'd0;
// synthesis translate_on
wire req_capture = ((state == S_IDLE) && ready_r) || (lookup_wr_open && (reqcap_break_sim != 4'd1));
always_ff @(posedge clk)
    if (req_capture) begin
        req_raw_r <= cpu_din_sel ? cpu_din_live : cpu_din;     // (stdat)
        req_off_r <= cpu_din_off;
        req_be_r <= cpu_be;
        req_write_r <= cpu_write;
        req_uncacheable_r <= request_uncacheable;
        req_pw_a_r <= PROTECT_UMA_ROM && !sim_uma_rom_writable && cpu_write && !shared_request &&
                      (cpu_addr[31:28] == 4'd0);
        req_pw_b_r <= (cpu_addr[27:22] == 6'd0) || (reqcap_break_sim == 4'd2);
        req_pw_c_r <= (cpu_addr[21:18] == 4'b0011);
    end
// synthesis translate_off
logic [38:0] p2i_rqc_ref;
logic        p2i_rqc_on = 1'b0;
always @(posedge clk) begin
    if (reset) p2i_rqc_on <= 1'b0;      // a reset clock in S_IDLE loads the registers; nothing uses them before a request
    if (!reset && (((state == S_IDLE) && ready_r) ||
                   ((state == S_LOOKUP) && !req_protect_write_r && req_write_r && lookup_wr_open))) begin
        p2i_rqc_ref <= {cpu_protect_write, request_uncacheable, cpu_write, cpu_be,
                        (cpu_din_sel ? cpu_din_live : cpu_din) << {cpu_din_off, 3'b000}};      // (stdat)
        p2i_rqc_on <= 1'b1;
    end
    if (!reset && p2i_rqc_on &&
        ({req_protect_write_r, req_uncacheable_r, req_write_r, req_be_r, req_din_r} !== p2i_rqc_ref))
        $fatal(1, "P2I REQCAP MISMATCH: protect/uncacheable/write/be/data %b %b %b %b %08x, the old registers %h (address %08x state %0d)",
               req_protect_write_r, req_uncacheable_r, req_write_r, req_be_r, req_din_r, p2i_rqc_ref, req_addr_r, state);
end
// synthesis translate_on

// synthesis translate_off
// P2i Lab: check of can_accept_cpu without the store-queue factor and of the S_IDLE branch
// tested on cpu_valid first ("P2I DC_ACCEPT MISMATCH"), every cycle with reset low from the
// first clock edge with reset high on (nothing is checked before the first reset):
// - ready_r in S_IDLE never sees a full store queue (the invariant that makes the factor
//   redundant; stronger than storeq_can_accept, which also passes a full queue whose drain
//   completes this cycle);
// - the old accept expression, evaluated on the current state and inputs, equals accept_cpu;
// - accept_cpu and vipt_fill_start_now are never both true;
// - after an S_IDLE cycle the state is S_LOOKUP exactly when the old accept was true, and
//   S_FILL exactly when the old priority (!old accept && vipt_fill_start_now) started the fill.
wire p2i_acc_old_can = (state == S_IDLE) && !reset &&
                       (!cpu_write || cpu_protect_write || storeq_can_accept);
wire p2i_acc_old = (cpu_valid && ready_r && p2i_acc_old_can) || lookup_wr_accept;
logic p2i_acc_on = 1'b0;
logic p2i_acc_idle_r = 1'b0;
logic p2i_acc_lookup_r = 1'b0;
logic p2i_acc_fill_r = 1'b0;
always @(posedge clk) begin
    if (reset)
        p2i_acc_on <= 1'b1;
    p2i_acc_idle_r <= !reset && (state == S_IDLE);
    p2i_acc_lookup_r <= p2i_acc_old;
    p2i_acc_fill_r <= !p2i_acc_old && vipt_fill_start_now;
    if (p2i_acc_on && !reset) begin
        if (ready_r && (state == S_IDLE) && (storeq_count >= STOREQ_DEPTH_VALUE))
            $fatal(1, "P2I DC_ACCEPT MISMATCH: ready_r in S_IDLE with the store queue full (count %0d draining %0d mem_ready %0d)",
                   storeq_count, storeq_draining, mem_ready);
        if (accept_cpu !== p2i_acc_old)
            $fatal(1, "P2I DC_ACCEPT MISMATCH: accept_cpu %0d old %0d (state %0d ready_r %0d write %0d protect %0d count %0d)",
                   accept_cpu, p2i_acc_old, state, ready_r, cpu_write, cpu_protect_write, storeq_count);
        if (accept_cpu && vipt_fill_start_now)
            $fatal(1, "P2I DC_ACCEPT MISMATCH: accept_cpu and vipt_fill_start_now both set");
        if (p2i_acc_idle_r && ((((state == S_LOOKUP) || (state == S_SPRE)) !== p2i_acc_lookup_r) ||
                               ((state == S_FILL) !== p2i_acc_fill_r)))
            $fatal(1, "P2I DC_ACCEPT MISMATCH: state %0d after S_IDLE, old accept %0d, old fill start %0d",
                   state, p2i_acc_lookup_r, p2i_acc_fill_r);
    end
end
// synthesis translate_on

// synthesis translate_off
always_ff @(posedge clk) begin
    if (!reset && state != S_RESET_INIT && cpu_valid && !cpu_ready && !(state == S_IDLE))
        ;
    // A VIPT probe sharing an accepted store's preread resolves while that
    // registered store is in S_LOOKUP. vipt_lookup_store_match forwards the
    // store payload over the preread result, so this is an intentional second
    // legal finalize state rather than a cache ownership collision. A
    // protected (ROM-window) store leaves S_LOOKUP without touching the RAM
    // and is not forwarded, so the probe reads the unchanged data.
    // A probe that preread during a fill resolves in the fill or just after.
    // P2i Lab (spre): or while the store whose preread it took is in S_SPRE.
    if (!reset && vipt_resolve_valid && state != S_IDLE && state != S_FILL &&
        !((state == S_LOOKUP || state == S_SPRE) && req_valid_r && req_write_r))
        $fatal(1, "VIPT resolve while cache is not idle");
end
// synthesis translate_on

// synthesis translate_off
// P2i Lab (l1early, fillnow): "P2I L1EARLY MISMATCH". No store drain is launched in the cycle of a
// fill's early request; a line request is for the line being filled, its missing dword first; a
// fill's missing dword is given once.
longint p2i_l1e_probe = 0, p2i_l1e_lookup = 0, p2i_l1e_late = 0, p2i_l1e_now = 0, p2i_fnx_n = 0;
logic   p2i_l1e_given = 1'b0;
wire    p2i_l1e_lkmiss = (state == S_LOOKUP) && !req_protect_write_r && !req_write_r &&
                         !req_uncacheable_r && !lookup_hit;
always @(posedge clk) begin
    if (!reset) begin
        if (drain_issue_now && early_port &&
            (vipt_fill_start_now || p2i_l1e_lkmiss))
            $fatal(1, "P2I L1EARLY MISMATCH: a store drain in the cycle of a fill's request");
        if ((state == S_FILL) && mem_valid_r && !mem_write_r &&
            (mem_addr_r !== (LINE_WRAP ? {fill_line, fill_target_word, 2'b00} : {fill_line, 4'b0000}) ||      // (fillown)
             mem_be_r !== 4'hF || mem_burstcount_r !== 8'd4))
            $fatal(1, "P2I L1EARLY MISMATCH: line request %08x be %x burst %0d, the fill is %08x word %0d",
                   mem_addr_r, mem_be_r, mem_burstcount_r, req_addr_r, fill_target_word);
        if (vipt_fill_resp_valid) begin
            if (p2i_l1e_given)
                $fatal(1, "P2I L1EARLY MISMATCH: a fill's missing dword given twice (%08x)", req_addr_r);
            p2i_l1e_given <= 1'b1;
        end
        if (vipt_fill_start_now) p2i_l1e_given <= 1'b0;
        if (vipt_fill_start_now) begin
            if (early_port) p2i_l1e_probe <= p2i_l1e_probe + 1; else p2i_l1e_late <= p2i_l1e_late + 1;
        end
        // P2i Lab (fillnext): a fill started in another one's last clock: no read of the CPU port waits
        // for a dword of the former (a probe is taken only after its missing dword), its request has gone
        if (vipt_fill_start_now && (state != S_IDLE)) begin
            p2i_fnx_n <= p2i_fnx_n + 1;
            if (!fill_target_returned || !fill_requested || mem_valid_r || cpu_valid)
                $fatal(1, "P2I FILLNEXT MISMATCH: a fill started over another: missing dword given %0d, requested %0d, port %0d, CPU port %0d",
                       fill_target_returned, fill_requested, mem_valid_r, cpu_valid);
        end
        if (p2i_l1e_lkmiss) begin
            if (early_port) p2i_l1e_lookup <= p2i_l1e_lookup + 1; else p2i_l1e_late <= p2i_l1e_late + 1;
        end
        if (fill_target_now) p2i_l1e_now <= p2i_l1e_now + 1;
    end
end
final $display("[l1_cache] l1early coverage: requests in a probe's resolve %0d, in a read's lookup %0d, later %0d; missing dwords given at once %0d",
               p2i_l1e_probe, p2i_l1e_lookup, p2i_l1e_late, p2i_l1e_now);
final $display("[l1_cache] fillnext coverage: fills started in the last clock of another %0d", p2i_fnx_n);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (patchcopy): the copy equals req_addr_r[31:2] every clock once req_addr_r was loaded
// (its first load is an idle ready clock's capture)
reg     p2i_pc_loaded = 1'b0;
integer p2i_pc_fill_n = 0;
always @(posedge clk) begin
    if (!reset && state == S_IDLE && ready_r) p2i_pc_loaded <= 1'b1;
    if (!reset && vipt_fill_start_now) p2i_pc_fill_n <= p2i_pc_fill_n + 1;
    if (p2i_pc_loaded && (req_addr_patch_r != req_addr_r[31:2]))
        $fatal(1, "P2I PATCHCOPY: copy %08x, req_addr_r %08x", {req_addr_patch_r, 2'b00}, req_addr_r);
end
final $display("[l1_cache] patchcopy coverage: fill starts from a probe %0d", p2i_pc_fill_n);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (sqfcopy): the copy equals req_addr_r[31:4] every clock once req_addr_r was loaded (as
// the PATCHCOPY check). Coverage: clocks in which a live store-queue slot is on the request's line
// (sqf_m_line, the compares the copy feeds).
integer p2i_sqc_n = 0;
always @(posedge clk) begin
    if (p2i_pc_loaded && (req_addr_sqf_r != req_addr_r[31:4]))
        $fatal(1, "P2I SQFCOPY: copy %08x, req_addr_r %08x", {req_addr_sqf_r, 4'b0000}, req_addr_r);
    if (!reset && (|sqf_m_line)) p2i_sqc_n <= p2i_sqc_n + 1;
end
final $display("[l1_cache] sqfcopy coverage: clocks with a store-queue slot on the request's line %0d", p2i_sqc_n);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (tlbsel): every clock out of reset, the selected terms equal those of
// vipt_resolve_phys_addr (the address itself, the hit vector, hit core, fill start, the store and
// patch address matches); coverage counts the resolves through a page whose frame tag differs from
// the untranslated one (the case the late select decides).
wire [TAG_BITS-1:0] p2i_ts_tag = vipt_resolve_phys_addr[TAG_MSB:TAG_LSB];
wire [3:0] p2i_ts_hit_vec = ~fill_probe_mask_r & {
    rd_valid3_r && (rd_tag3_r == p2i_ts_tag),
    rd_valid2_r && (rd_tag2_r == p2i_ts_tag),
    rd_valid1_r && (rd_tag1_r == p2i_ts_tag),
    rd_valid0_r && (rd_tag0_r == p2i_ts_tag)
};
wire p2i_ts_shared = ENABLE_SHARED_MAILBOX && (vipt_resolve_phys_addr[31:13] == 19'h67);
wire p2i_ts_hit_core = cache_enable && !p2i_ts_shared &&
                       (vipt_resolve_phys_addr[31:17] != 15'h5) &&
                       !beyond_ram(vipt_resolve_phys_addr[31:22], ramin) && (|p2i_ts_hit_vec);
wire p2i_ts_fill_start = vipt_resolve_valid && vipt_resolve_fill && cache_enable && !p2i_ts_shared &&
                         (vipt_resolve_phys_addr[31:17] != 15'h5) &&
                         !(ramin[2] && beyond_ram(vipt_resolve_phys_addr[31:22], ramin)) &&
                         !(|p2i_ts_hit_vec) && fill_open_now;
wire p2i_ts_store_eq = (req_addr_r[31:2] == vipt_resolve_phys_addr[31:2]);
wire p2i_ts_patch_eq = (patch_fwd_addr_r == vipt_resolve_phys_addr[SET_MSB:BYTE_OFFSET_BITS]);
wire [31:0] p2i_ts_sel_addr = vipt_resolve_sel_a ? vipt_resolve_phys_a : vipt_resolve_phys_b;
integer p2i_ts_remap_n = 0;
// P2i Lab (resolvq, 2026-12-07): with paging off B is now the TLB's preread address, the resolve address in
// every clock in which the resolve outputs are read (data_access's "P2I RESOLVQ" checks that); in another
// clock it may differ from vipt_resolve_phys_addr, and this check then skips the clock (counted below).
wire p2i_ts_on = vipt_resolve_sel_a || (vipt_resolve_phys_b == vipt_resolve_phys_addr);
integer p2i_ts_skip_n = 0;
always @(posedge clk) begin
    if (!reset && p2i_ts_on &&
                  ((p2i_ts_sel_addr != vipt_resolve_phys_addr) ||
                   ({vipt_hit_vec, vipt_resolve_hit_core, vipt_fill_start_now, vipt_store_addr_eq,
                     vipt_patch_addr_eq} !=
                    {p2i_ts_hit_vec, p2i_ts_hit_core, p2i_ts_fill_start, p2i_ts_store_eq,
                     p2i_ts_patch_eq})))
        $fatal(1, "P2I TLBSEL: address %08x/%08x (sel_a %0d a %08x b %08x) hit %x/%x core %0d/%0d fill %0d/%0d store %0d/%0d patch %0d/%0d",
               p2i_ts_sel_addr, vipt_resolve_phys_addr, vipt_resolve_sel_a, vipt_resolve_phys_a,
               vipt_resolve_phys_b, vipt_hit_vec, p2i_ts_hit_vec, vipt_resolve_hit_core, p2i_ts_hit_core,
               vipt_fill_start_now, p2i_ts_fill_start, vipt_store_addr_eq, p2i_ts_store_eq,
               vipt_patch_addr_eq, p2i_ts_patch_eq);
    if (!reset && vipt_resolve_valid && vipt_resolve_sel_a && (vipt_resolve_tag_a != vipt_resolve_tag_b))
        p2i_ts_remap_n <= p2i_ts_remap_n + 1;
    if (!reset && !p2i_ts_on) p2i_ts_skip_n <= p2i_ts_skip_n + 1;
end
final $display("[l1_cache] tlbsel coverage: resolves through a remapped page %0d, clocks skipped (resolvq) %0d",
               p2i_ts_remap_n, p2i_ts_skip_n);
// synthesis translate_on

endmodule
