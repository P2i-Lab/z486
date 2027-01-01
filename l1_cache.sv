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
    // line's dwords in wrapping order from it (critical word first): the Fast core's memory in a 486's order (xord, below).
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
    input         cpu_din_own,         // P2i Lab (stnear, data_access.sv): cpu_din_live by its parts: rest | (own ? dest : 0)
    input  [31:0] cpu_din_dest,
    input  [31:0] cpu_din_rest,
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
    // store not yet in memory (queued, in S_SPRE / S_LOOKUP, or held while a line fills: sthold) has the same bits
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
    output        store_waits,               // P2i Lab (spopen, sthold): a store that stands in the request registers will write, at store_patch_addr
    output        fill_wr_open,              // P2i Lab (sthold): the store that comes in this clock is held behind a line that is being filled

    // Side-effect-free hardwired-load path. D2 selects the RAM word; EX
    // supplies the physical tag exactly one cycle later. The cache does not
    // retain request ownership and a miss retries through the CPU interface.
    input  [11:0] vipt_probe_offset,
    input         vipt_probe_valid,
    input         vipt_probe_d2,       // P2i Lab (probesel): the probe is a direct load's at its issue (S_SPRE takes only these)
    // P2i Lab (prad, timing only, 2026-12-23): what vipt_probe_offset is made of ((vipt_pra_ea ? vipt_pra_sum : 0) | vipt_pra_oth: the address adder's sum, the
    // latest one, by itself), and what decides who has the memories' read port: D2's instruction issues in this clock; it is a direct load, and one behind
    // which a store gives way; a direct store (cache_unit's fast_store_vnf); a request of the paging unit
    input  [11:0] vipt_pra_sum,
    input  [11:0] vipt_pra_oth,
    input         vipt_pra_ea,
    input         vipt_pra_iss,
    input   [1:0] vipt_pra_ld,         // {the store in front of it gives way, it is a direct load}
    input         cpu_prio_st,
    input         cpu_prio_fs,         // (that store behind its own segment check: fast_store_valid)
    input         cpu_prio_pg,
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
    // P2i Lab (hvfold, timing only, 2026-12-23): the place of a direct load's first byte in its dword, and of the byte that holds its sign;
    // {the sign, the second byte, the first byte} of vipt_resolve_data, for the register's view (data_unit.sv) and for the write-back
    input   [1:0] vipt_res_lane,
    input   [1:0] vipt_res_tb,
    output [16:0] vipt_res_ba,
    output [16:0] vipt_res_bb,
    // A missing resolve that may fill at once (a cacheable direct load): the
    // cache starts the line fill in the resolve cycle (vipt_fill_start) and
    // returns the missing dword on vipt_fill_resp_* instead of the CPU port.
    input         vipt_resolve_fill,
    input         nl_on,                 // P2i Lab (nlm): REP MOVS's short loop copies to the video memory, upwards, and two lines at least are left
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
// P2i Lab (pgsel, timing only, 2026-12-24): since then B is the address of the page whenever paging is on (data_access.sv), match or not, and nobody asks
// for this cache's answer without a match. So all of these look at B alone, one compare in each way instead of two; A and the select stand for the
// checks (tlbsel_break has nothing left to break: +p2i_pgsel_break, data_access.sv).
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
// P2i Lab (adr27, space only, 2026-12-23): address bits 31:27 are 0 in every request that this port accepts and in every line that a probe's miss fills: the paging
// unit and the direct stores send a page beyond the installed RAM around this cache (is_device_page looks at the whole page number), and a probe
// starts no fill there (vipt_out_a, vipt_out_b). The request's register, the queue and its compares, the fill's registers and the memory port do
// without them: adr_full is 0 on the board (ramin[2] is 1 there) and the synthesis takes them out. With +p2i_ramin_off (simulation) they are there, as
// before. Checks "P2I ADR27" (each request taken, each line begun, against the RAM's size) and "P2I PAYFREE MISMATCH (fill)" (the whole addresses).
// +p2i_adr27_break=1 (simulation only, a broken version for them): the request's register does without bit 20 too.
wire  adr_full = !ramin[2];
logic adr27_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_adr27_break")) adr27_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (a20vga, 2026-12-23): the class of a page is told from its address before the A20 mask: with A20 off, 001A0000h to 001BFFFFh passed for RAM,
// while the memory was asked for the VGA window, and the line was kept (all ones, instead of the picture's bytes). The address here is behind
// the mask. No other request is changed: the window's own pages are devices already. +p2i_a20vga_off (simulation): as before.
logic a20vga_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_a20vga_off")) a20vga_off_sim = 1'b1;
// synthesis translate_on
wire vga_request = (cpu_addr[31:17] == 15'h5) && !a20vga_off_sim;
wire request_uncacheable = !cache_enable || cpu_uncacheable || shared_request || vga_request;
// P2i Lab (reqwin, timing only, both cores, 2026-12-24): THE WINDOWS OF A REQUEST'S ADDRESS IN TWO GATES. Whether a request is uncacheable (the mailbox CE000-CFFFF, the
// VGA window) and whether it writes the BIOS area (but for the mailbox) was decoded in a chain of five gates behind the live translation: -4.29 ns from the
// translation TLB's page number to req_uncacheable_r and req_pw_a_r. The address is split into four groups of six bits or less, each in one gate; the
// second gate is the register's. The mailbox is taken out of the BIOS area where it can be seen in few bits: in the part with address bits 21:18.
// Checks "P2I REQCAP" (the registers, as before) and "P2I REQWIN" (the decode, whatever the parameters are). +p2i_reqwin_break=N (simulation only, broken
// versions for it): 1, a window is seen in every megabyte; 2, address bit 13 is not looked at.
logic [1:0] reqwin_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_reqwin_break=%d", reqwin_break_sim)) reqwin_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire rqw_h = (cpu_addr[31:28] == 4'd0) && ((cpu_addr[21:20] == 2'b00) || (reqwin_break_sim == 2'd1));      // below 1 MB: this part,
`Z486_KEEP_NODE wire rqw_l = (cpu_addr[27:22] == 6'd0);                                                                   //   and this one
wire                 rqw_v = (cpu_addr[19:17] == 3'b101);                                                                 // A0000-BFFFF
`Z486_KEEP_NODE wire rqw_s = (cpu_addr[19:14] == 6'b110011);                                                              // CC000-CFFFF
`Z486_KEEP_NODE wire rqw_m = (cpu_addr[17:13] == 5'b00111);                                                               // the mailbox in the BIOS area
wire                 rqw_13 = cpu_addr[13] || (reqwin_break_sim == 2'd2);
wire                 rqw_unc = !cache_enable || cpu_uncacheable ||
                               (rqw_h && rqw_l && ((rqw_v && !a20vga_off_sim) || (rqw_s && rqw_13 && ENABLE_SHARED_MAILBOX)));
wire                 rqw_pwc = (cpu_addr[21:18] == 4'b0011) && !(rqw_m && ENABLE_SHARED_MAILBOX);
// synthesis translate_off
longint p2i_rqw_n [0:2] = '{default: 0};
always @(posedge clk) if (!reset && (^cpu_addr !== 1'bx)) begin
    if (({rqw_h && rqw_l && rqw_v, rqw_h && rqw_l && rqw_s && rqw_13} !== {cpu_addr[31:17] == 15'h5, cpu_addr[31:13] == 19'h67}) ||
        (rqw_unc !== request_uncacheable) || (((cpu_addr[31:22] == 10'd0) && rqw_pwc) !== ((cpu_addr[31:18] == 14'h0003) && !shared_request)) ||
        (((cpu_addr[31:18] == 14'h0003) && !rqw_m) !== ((cpu_addr[31:18] == 14'h0003) && (cpu_addr[31:13] != 19'h67))))
        $fatal(1, "P2I REQWIN MISMATCH: address %08x: by its parts %b%b %b%b%b, uncacheable %b (before %b), BIOS area %b", cpu_addr, rqw_h, rqw_l, rqw_v, rqw_s, rqw_m,
               rqw_unc, request_uncacheable, rqw_pwc);
    if (cpu_valid && cpu_ready) begin
        p2i_rqw_n[0] <= p2i_rqw_n[0] + 1;
        if (cpu_addr[31:17] == 15'h5)  p2i_rqw_n[1] <= p2i_rqw_n[1] + 1;
        if (cpu_addr[31:13] == 19'h67) p2i_rqw_n[2] <= p2i_rqw_n[2] + 1;
    end
end
final $display("[l1_cache] reqwin coverage: requests taken %0d, of the VGA window %0d, of the mailbox %0d", p2i_rqw_n[0], p2i_rqw_n[1], p2i_rqw_n[2]);
// synthesis translate_on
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
// P2i Lab (sqram, space only, 2026-12-23): the queue's data and byte enables in four small memories (MLAB), one for each byte of the dword, with a
// part of the address in their free bits. They were 8 x 36 registers with a merge in front of each bit and three selects of eight behind them. Read at
// storeq_tail for the drain, and in S_FILL, where no drain leaves, at the entry that owns the byte of the dword that comes (fw_ix_r). A merged store
// writes its own bytes alone. The memory's rule: a word is not read in the clock right behind its write; a drain that leaves then takes a copy of the
// store (sq_byp), and in simulation such a read gives the word's complement. Check "P2I SQRAM" (below the former merge chain). +p2i_sqram_break=N
// (simulation only, broken versions for it): 1, no copy; 2, a merged store writes the four bytes; 3, the fill reads at the drain's entry; 4, a refused
// store (ROM area) counts as one that entered: only a run with PROTECT_UMA_ROM, as on the board, can show it.
`Z486_DISTRIBUTED_RAM reg [15:0] sq_ram0 [0:STOREQ_DEPTH-1];        // {address 8:2,   byte 0 is enabled, byte 0}
`Z486_DISTRIBUTED_RAM reg [14:0] sq_ram1 [0:STOREQ_DEPTH-1];        // {address 14:9,  byte 1 ..}
`Z486_DISTRIBUTED_RAM reg [14:0] sq_ram2 [0:STOREQ_DEPTH-1];        // {address 20:15, byte 2 ..}
`Z486_DISTRIBUTED_RAM reg [14:0] sq_ram3 [0:STOREQ_DEPTH-1];        // {address 26:21, byte 3 ..}: no higher one (adr27)
// synthesis translate_off
reg [31:0] storeq_data [0:STOREQ_DEPTH-1];                          // the former registers: the checks and the benches look at them
reg  [3:0] storeq_be   [0:STOREQ_DEPTH-1];
// synthesis translate_on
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
reg [SET_BITS-1:0] snoop_set_r;
reg snoop_valid_r;
reg [WORD_OFFSET_BITS-1:0] fill_count;
reg [WORD_OFFSET_BITS-1:0] fill_target_word;
// P2i Lab (xord, the Fast core only, 2026-12-23): THE 486'S ORDER OF A LINE'S DWORDS. A line that starts at its missing dword came round
// the line, 1 2 3 0; a 486 reads 1 0 3 2: the n-th dword is first XOR n, the other half of the same eight bytes comes second. A program
// that reads a pair downwards ([ebx+4], then [ebx], as Quake does with its spans) waited for the whole line. The memory must give the
// dwords in the same order (sdram.v of the MiSTer core, the models in tests/). A line that starts at dword 0 (the code cache's) has
// the same order both ways. Check "P2I XORD" (tests/tb_protected_mode.sv: the address of each dword that the memory gives).
// +p2i_xord_off (simulation, for the memory too): round the line. +p2i_xord_break=N (simulation only, broken versions for the tests):
// 1, the cache alone keeps the old order; 2, the store queue's compare with the dword that comes next does.
`ifdef P2I_CORE_FAST
localparam bit XORD = (LINE_WRAP != 0);
`else
localparam bit XORD = 1'b0;
`endif
logic       xord_off_sim = 1'b0;
logic [1:0] xord_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_xord_off")) xord_off_sim = 1'b1;
    if (!$value$plusargs("p2i_xord_break=%d", xord_break_sim)) xord_break_sim = 2'd0;
end
// synthesis translate_on
wire xord = XORD && !xord_off_sim && (xord_break_sim != 2'd1);
function automatic logic [WORD_OFFSET_BITS-1:0] fill_next(input logic [WORD_OFFSET_BITS-1:0] c, input logic f0, input logic x);
    fill_next = x ? {c[1] ^ c[0] ^ f0, ~c[0]} : c + 1'b1;                // the dword behind dword c of a line that starts at one with bit 0 = f0
endfunction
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
wire [31:4] fill_line = (fillown_break_sim == 2'd1) ? req_addr_r[31:4] : {fill_hi_r & {5{adr_full}}, fill_tag, fill_set};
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
wire probe_in_fill;         // the resolving probe preread during a fill (fpmask: below)

reg [31:0] dout_r;
reg resp_valid_r;
reg ready_r;

assign cpu_ready = ready_r;
assign store_patch_addr = {req_addr_r[31:27], req_addr_patch_r[26:2], req_addr_r[1:0]};   // P2i Lab (patchcopy, adr27)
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

// P2i Lab (hvfold, timing only, 2026-12-23): THE WAY THAT HITS, AND A LOAD'S BYTES. The compare of a tag (fifteen bits, its valid bit, the mask
// of a line being filled) was built as three gates, the select between the two addresses came behind it; then the way's word, the bytes of stores
// that are not in the memory yet, the load's place in its dword, its sign, the register's view: nine gates behind the tag memories, the longest way
// of every direct load. The compares are given gate by gate here: three bits in a gate, all groups in the next one (the bit that the A20 mask
// may clear stands beside the valid bit: its mask is one input more), the select of the address in the third, which gives the way's
// enable. And the first byte of a direct load, the byte behind it and the one that holds its sign are placed in each way's word beside the
// compares, so that the third gate's answer chooses among bytes that need nothing more: six gates. Checks "P2I HVFOLD" (the former compares; the bytes and the
// sign of vipt_resolve_data), "P2I VWSEL", "P2I WBCAP", "P2I WBTOK". +p2i_hvfold_break=N (simulation only, broken versions for them): 1, the tag's highest bits are
// not looked at; 2, the second byte is the first one again; 3, the bytes of the store in look-up are not put over a load's; 4, nor those of a store that raced it.
logic [2:0] hvfold_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_hvfold_break=%d", hvfold_break_sim)) hvfold_break_sim = 3'd0;
// synthesis translate_on
localparam integer HVL = (TAG_BITS + 2) / 3;              // groups of three among all bits of the tag
localparam integer HVA = 20 - TAG_LSB;                    // address bit 20 in it
localparam integer HVG = (TAG_BITS + 1) / 3;              // groups of three among the others
wire [TAG_BITS-1:0] hv_t [0:3];
wire [3:0]          hv_v = {rd_valid3_r, rd_valid2_r, rd_valid1_r, rd_valid0_r};
assign hv_t[0] = rd_tag0_r;
assign hv_t[1] = rd_tag1_r;
assign hv_t[2] = rd_tag2_r;
assign hv_t[3] = rd_tag3_r;
`Z486_KEEP_NODE wire [3:0] lookup_hit_vec;
genvar hl_w, hl_g;
generate
for (hl_w = 0; hl_w < 4; hl_w = hl_w + 1) begin : g_hvl
    wire [3*HVL-1:0] x = hv_t[hl_w] ^ req_tag_r;
    `Z486_KEEP_NODE wire [HVL-1:0] p;
    for (hl_g = 0; hl_g < HVL; hl_g = hl_g + 1) begin : g_p
        assign p[hl_g] = (x[3*hl_g +: 3] == 3'd0);
    end
    assign lookup_hit_vec[hl_w] = hv_v[hl_w] && (&p);
end
endgenerate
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
// P2i Lab (peq, timing only, 2026-12-29): the way that the store wrote, one bit each, none without a store. For a direct load the compare of its address with the store's went
// through four gates before it met the tags (is there a store, which way, is the way valid, does its tag hit): with the way in this form it comes in at the last of them (vw_pf).
// Check "P2I PEQ"; "P2I VWSEL" sees the word. +p2i_peq_break (simulation only, a broken version for them): the way counts without a store.
reg  [3:0]  patch_fwd_oh_r;
logic       peq_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_peq_break")) peq_break_sim = 1'b1;
// synthesis translate_on
wire patch_fwd_hit = patch_fwd_valid_r && (patch_fwd_way_r == lookup_way) &&
                     (patch_fwd_addr_r == {req_set_r, req_word_r});
// P2i Lab (oprlate, timing only, 2026-12-17): the hit selects the ways in an AND-OR of two LUTs (lw_01, lw_23). Before, the way's number was
// encoded, compared with that of a store that raced the read and used as a select: two LUTs more between the tags and OPR_R.
// Without a hit the word is 0 (way 3's before): nobody takes it then. (The racing store's dword: lwsel, below.) Check
// "P2I OPRLATE MISMATCH" (simulation, below). +p2i_oprlate_break=N (simulation only, broken versions for the checks): 1, a
// store that raced the read is not seen; 2 and 3, see paging_unit.sv.
logic [1:0] oprlate_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_oprlate_break=%d", oprlate_break_sim)) oprlate_break_sim = 2'd0;
// synthesis translate_on
wire       patch_fwd_here = patch_fwd_valid_r && (patch_fwd_addr_r == {req_set_r, req_word_r}) && (oprlate_break_sim != 2'd1);
// P2i Lab (lwsel, space only, 2026-12-23): the hit gates the ways' words as they come from the RAM. The dword of a store that raced the read is needed for a
// store's merge alone: a read is accepted, and reads the RAM, in S_IDLE, where nothing writes the RAM (that is in S_LOOKUP or in S_FILL), so
// patch_fwd_valid_r is 0 in its look-up: it takes lookup_read_data. For a merge, registers say whether the racing store wrote this store's line (lw_pf): it
// stood in S_LOOKUP in the clock before, which left its tag in fill_tag, and of two stores that hit in one set the ways are the same exactly when the
// tags are (without a hit nobody takes the word). So the hit has lw_01 and lw_23 and one gate behind them before the RAM, as before: data_write_value.
// Check "P2I LWSEL": the former words and the former choice, in every look-up. +p2i_lwsel_break=N (simulation only, broken versions for it): 1, a racing
// store is not seen; 2, the tags are not compared: a store to the same place of another line counts too.
logic [1:0] lwsel_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_lwsel_break=%d", lwsel_break_sim)) lwsel_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] lw_01 = ({32{lookup_hit_vec[0]}} & rd_data0_r) | ({32{lookup_hit_vec[1]}} & rd_data1_r);
`Z486_KEEP_NODE wire [31:0] lw_23 = ({32{lookup_hit_vec[2]}} & rd_data2_r) | ({32{lookup_hit_vec[3]}} & rd_data3_r);
wire [31:0] lookup_read_data = lw_01 | lw_23;
`Z486_KEEP_NODE wire        lw_pf = patch_fwd_here && ((fill_tag == req_addr_r[TAG_MSB:TAG_LSB]) || (lwsel_break_sim == 2'd2)) && (lwsel_break_sim != 2'd1);
// synthesis translate_off
wire [31:0] lookup_way_data = lw_pf ? patch_fwd_data_r : lookup_read_data;           // the word that a merge starts from, for the checks alone
wire [3:0]  patch_fwd_ways = {4{patch_fwd_here}} & (4'b0001 << patch_fwd_way_r);
wire [31:0] p2i_lws_old = ({32{lookup_hit_vec[0]}} & (patch_fwd_ways[0] ? patch_fwd_data_r : rd_data0_r)) |
                          ({32{lookup_hit_vec[1]}} & (patch_fwd_ways[1] ? patch_fwd_data_r : rd_data1_r)) |
                          ({32{lookup_hit_vec[2]}} & (patch_fwd_ways[2] ? patch_fwd_data_r : rd_data2_r)) |
                          ({32{lookup_hit_vec[3]}} & (patch_fwd_ways[3] ? patch_fwd_data_r : rd_data3_r));
longint p2i_lws_n [0:3] = '{default: 0};
always @(posedge clk)
    if (!reset && (state == S_LOOKUP) && req_valid_r) begin
        if (lookup_hit && ((lookup_way_data !== p2i_lws_old) || (lw_pf !== (|(patch_fwd_ways & lookup_hit_vec)))))
            $fatal(1, "P2I LWSEL MISMATCH: the way's word for a merge %08x, before %08x (hit %b, a racing store %b way %0d tag %h, taken %b, this one's tag %h)",
                   lookup_way_data, p2i_lws_old, lookup_hit_vec, patch_fwd_here, patch_fwd_way_r, fill_tag, lw_pf, req_tag_r);
        if (!req_write_r && !req_uncacheable_r && ((lookup_read_data !== p2i_lws_old) || patch_fwd_valid_r))
            $fatal(1, "P2I LWSEL MISMATCH: a read's word %08x, before %08x (hit %b, the RAM was written in the clock before %b)", lookup_read_data, p2i_lws_old,
                   lookup_hit_vec, patch_fwd_valid_r);
        if (!req_write_r && lookup_hit) p2i_lws_n[0] <= p2i_lws_n[0] + 1;
        if (lookup_hit && lw_pf) p2i_lws_n[1] <= p2i_lws_n[1] + 1;
        if (lookup_hit && patch_fwd_here && !lw_pf) p2i_lws_n[2] <= p2i_lws_n[2] + 1;
        if (!lookup_hit && patch_fwd_here) p2i_lws_n[3] <= p2i_lws_n[3] + 1;
    end
final $display("[l1_cache] lwsel coverage: read hits %0d, stores behind a store to the same dword %0d, to the same place of another line that is there %0d, of one that is not (any more) %0d",
               p2i_lws_n[0], p2i_lws_n[1], p2i_lws_n[2], p2i_lws_n[3]);
// synthesis translate_on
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
// already holds part of the new line (fill_probe_mask: fpmask, below).
wire [3:0] fill_probe_mask;
// (pgsel) The hit goes straight to the data: the vectors that gate the ways' words are copies of the compare's last gate, one beside each user (it was a
// gate behind the choice of the address, with the longest hops of a load's way on both of its sides), and the way of a store that raced the probe
// joins the compare's other terms (vw_pw).
`Z486_KEEP_NODE wire [4*HVG-1:0] hv_pb;                  // three bits of a way's tag and of the address are alike, group by group
`Z486_KEEP_NODE wire [3:0]       hv_vb;                  // the way is valid, not under a fill, and the bit that A20 masks is alike
wire [3:0]                       hv_ax;                  //   (that bit differs)
`Z486_KEEP_NODE wire [3:0]       vipt_hit_vec_b;         // P2i Lab (tlbsel, hvfold): for the hit
`Z486_KEEP_NODE wire [3:0]       vw_hv;                  //   for the dword (vwsel, below)
`Z486_KEEP_NODE wire [3:0]       he_hv;                  //   for the bytes (hvfold, below)
genvar hv_w, hv_g;
generate
for (hv_w = 0; hv_w < 4; hv_w = hv_w + 1) begin : g_hv
    wire [TAG_BITS-1:0] xb = hv_t[hv_w] ^ vipt_resolve_tag_b;
    wire [3*HVG-1:0] ob = {xb[TAG_BITS-1:HVA+1], xb[HVA-1:0]};
    for (hv_g = 0; hv_g < HVG; hv_g = hv_g + 1) begin : g_p
        assign hv_pb[hv_w*HVG + hv_g] = (ob[3*hv_g +: 3] == 3'd0) || ((hvfold_break_sim == 3'd1) && (hv_g == HVG - 1));
    end
    assign hv_ax[hv_w] = xb[HVA];
    assign hv_vb[hv_w] = hv_v[hv_w] && !fill_probe_mask[hv_w] && !xb[HVA];
    assign vipt_hit_vec_b[hv_w] = hv_vb[hv_w] && (&hv_pb[hv_w*HVG +: HVG]);
    assign vw_hv[hv_w]          = hv_vb[hv_w] && (&hv_pb[hv_w*HVG +: HVG]);
    assign he_hv[hv_w]          = hv_vb[hv_w] && (&hv_pb[hv_w*HVG +: HVG]);
end
endgenerate
wire [3:0] vipt_hit_vec = vipt_hit_vec_b;
// synthesis translate_off
wire [3:0] vipt_hit_vec_a = hv_v & ~fill_probe_mask & {hv_t[3] == vipt_resolve_tag_a, hv_t[2] == vipt_resolve_tag_a,          // (pgsel: for the checks)
                                                       hv_t[1] == vipt_resolve_tag_a, hv_t[0] == vipt_resolve_tag_a};
// synthesis translate_on
// A probe may preread in the cycle a store patches the same dword (the probe
// shares the read port with a store's S_LOOKUP). Take the registered patch
// value over the RAM read that raced it; set/word bits are page-offset bits.
// P2i Lab (tlbsel): those bits are taken from B, whose page offset is the resolve address's (A
// takes it from vipt_linear_r, and so does B when paging is on).
wire vipt_patch_addr_eq = (patch_fwd_addr_r == vipt_resolve_phys_b[SET_MSB:BYTE_OFFSET_BITS]);         // (vplo: for the checks)
// P2i Lab (vplo, timing only, both cores, 2026-12-29): THE DOUBLE WORD THAT A DIRECT LOAD READS, IN A REGISTER OF THE CACHE'S OWN. A load's data come with the bytes of the store in look-up, or
// the dword patched last, over them: both compare address bits 11:2, which paging leaves alone. They came from the paging unit's register (vipt_linear_r) by way of the choice between
// the page's frame and the linear address, though they are the same in both: 2 ns of wire at the head of the way to every register (-5.30 ns at 110 MHz). The cache takes
// them itself now, with the address that its memories take in the probe's clock. Check "P2I VPLO" (z486.sv): the two in every clock in which the answer is read; "P2I VWSEL": the data.
// +p2i_vplo_break (simulation only, a broken version for them): the register holds the address of the first probe behind a reset.
logic vplo_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_vplo_break")) vplo_break_sim = 1'b1;
// synthesis translate_on
(* preserve, dont_merge *) reg [11:2] vp_lo_r;
always @(posedge clk)
    if (!vplo_break_sim || reset) vp_lo_r <= ({10{vipt_pra_ea}} & vipt_pra_sum[11:2]) | vipt_pra_oth[11:2];
wire vp_patch_eq = (patch_fwd_addr_r == vp_lo_r[SET_MSB:BYTE_OFFSET_BITS]);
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
    (req_addr_r[31:12] == vipt_resolve_phys_b[31:12]);                    // (pgsel)
logic spopen_nob_sim = 1'b0;            // (spopen: a broken version, set below)
// P2i Lab (sthold, the Fast core only, 2026-12-23): ONE STORE IS TAKEN WHILE A LINE IS BEING FILLED. The missing dword goes to its load at once and the program
// runs on, but the cache took no store before the line's last dword, six clocks later: a store waited for it and with it everything behind. The
// request registers are free in a fill (the fill has its own address: fillown). A store goes into them while they are free, between the line's first
// dword and its third, and stands there until the line is in; then it reads its tags (S_SPRE, one clock with the port closed: spre_def_r) and goes
// on as ever. Meanwhile younger loads take its bytes (vw_ste), the instruction cache refuses its line and holds its own reads of it (store_waits,
// ifill_store_hit), an access around the caches waits (stores_drained), and no other line's fill starts (fill_open_now): the store goes first.
// A second store waits as before. Check "P2I STHOLD". +p2i_sthold_off (simulation): as before. +p2i_sthold_break=N (simulation only, broken versions for
// the tests): 1, younger loads do not see the held store; 2, the instruction cache does not; 3, a second store is taken over the first one; 4, a
// miss in the line's last clock starts its fill over the held store; 5, the port is not closed behind the fill.
`ifdef P2I_CORE_FAST
localparam bit STHOLD = (LINE_WRAP != 0);
`else
localparam bit STHOLD = 1'b0;
`endif
logic       sthold_off_sim = 1'b0;
logic [2:0] sthold_break_sim = 3'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sthold_off")) sthold_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_sthold_break=%d", sthold_break_sim)) sthold_break_sim = 3'd0;
// synthesis translate_on
wire sthold_on = STHOLD && !sthold_off_sim;
reg  fill_wr_open_r = 1'b0;
assign fill_wr_open = fill_wr_open_r;
wire fill_held = STHOLD && req_valid_r;                                  // (in S_FILL) a store stands behind the fill
// P2i Lab (sthold): the request registers hold a store that will write in S_LOOKUP, in S_SPRE and behind a fill, and in no other state (check
// "P2I STHOLD"): the state is not asked any more, on the way of every direct load's data.
wire store_seen = !((state == S_SPRE) && ((spre_break_sim == 4'd1) || spopen_nob_sim)) && !((state == S_FILL) && (sthold_break_sim == 3'd1));
wire vipt_lookup_store_match = store_seen &&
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
`Z486_KEEP_NODE wire [31:0] vw_01  = ({32{vw_hv[0]}} & rd_data0_r) | ({32{vw_hv[1]}} & rd_data1_r);
`Z486_KEEP_NODE wire [31:0] vw_23  = ({32{vw_hv[2]}} & rd_data2_r) | ({32{vw_hv[3] && (vwsel_break_sim != 2'd3)}} & rd_data3_r);
`Z486_KEEP_NODE wire        vw_pok = vp_patch_eq && (vwsel_break_sim != 2'd1);                       // (peq)
`Z486_KEEP_NODE wire [3:0]  vw_pv  = hv_v & ~fill_probe_mask & ~hv_ax & patch_fwd_oh_r;              // (pgsel, peq) the way that it wrote, ...
`Z486_KEEP_NODE wire [3:0]  vw_pw  = vw_pv & {&hv_pb[3*HVG +: HVG], &hv_pb[2*HVG +: HVG], &hv_pb[HVG +: HVG], &hv_pb[0 +: HVG]};       //   ... when it hits
`Z486_KEEP_NODE wire        vw_pf  = (|vw_pw) && vw_pok;                                                                           // (peq)
`Z486_KEEP_NODE wire [3:0]  vw_ste = {4{store_seen && req_valid_r &&                                                          // (sthold)
                                        req_write_r && !req_protect_write_r && (req_addr_r[11:2] == vp_lo_r) &&                   // (vplo)
                                        (vwsel_break_sim != 2'd2)}} & req_be_r;
// P2i Lab (vweq, timing only, 2026-12-22): the synthesis wrote each of these two compares of twenty bits as a chain of five gates, on the
// longest way of a direct load. Three bits in a gate, then two gates more. Check "P2I VWEQ"; +p2i_vweq_break (simulation only, a broken
// version for it): the page's three highest bits are not looked at.
logic vweq_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_vweq_break")) vweq_break_sim = 1'b1;
// synthesis translate_on
wire [20:0] vq_xb = {1'b0, req_addr_r[31:12] ^ vipt_resolve_phys_b[31:12]};
`Z486_KEEP_NODE wire [6:0]  vq_b;
genvar vq_g;
generate
for (vq_g = 0; vq_g < 7; vq_g = vq_g + 1) begin : g_vweq
    assign vq_b[vq_g] = (vq_xb[3*vq_g +: 3] == 3'd0) || (vweq_break_sim && (vq_g == 6));
end
endgenerate
`Z486_KEEP_NODE wire        vq_b0  = &vq_b[3:0];
// synthesis translate_off
wire        vw_eb = vq_b0 && (&vq_b[6:4]);                              // (pgsel: its two readers have it in their own gate)
longint p2i_vq_n [0:1] = '{default: 0};
always @(posedge clk)
    if (!reset && (^{req_addr_r[31:12], vipt_resolve_phys_b[31:12]} !== 1'bx)) begin
        if (vw_eb !== (req_addr_r[31:12] == vipt_resolve_phys_b[31:12]))
            $fatal(1, "P2I VWEQ MISMATCH: page %05x against %05x: %b", req_addr_r[31:12], vipt_resolve_phys_b[31:12], vw_eb);
        if (vw_eb) p2i_vq_n[!vipt_resolve_sel_a] <= p2i_vq_n[!vipt_resolve_sel_a] + 1;
    end
final $display("[l1_cache] vweq coverage: clocks with the store's page, by the sidecar %0d, by the address %0d", p2i_vq_n[0], p2i_vq_n[1]);
// synthesis translate_on
`Z486_KEEP_NODE wire [3:0]  vw_sb  = vw_ste & {4{vq_b0 && (&vq_b[6:4])}};                                                    // (pgsel)
genvar vw_g;
generate
for (vw_g = 0; vw_g < 4; vw_g = vw_g + 1) begin : g_vwsel
    assign vipt_resolve_data[8*vw_g +: 8] = vw_sb[vw_g] ? req_din_r[8*vw_g +: 8] :
                                            vw_pf       ? patch_fwd_data_r[8*vw_g +: 8] : (vw_01[8*vw_g +: 8] | vw_23[8*vw_g +: 8]);
end
endgenerate
// P2i Lab (hvfold): a direct load's first byte, the one behind it and the sign, placed in each way's word
function automatic [7:0] hv_byte0(input [31:0] d, input [1:0] n);
    hv_byte0 = n[1] ? (n[0] ? d[31:24] : d[23:16]) : (n[0] ? d[15:8] : d[7:0]);
endfunction
function automatic [7:0] hv_byte1(input [31:0] d, input [1:0] n);              // (the last byte stands for the one behind it)
    hv_byte1 = n[1] ? d[31:24] : (n[0] ? d[23:16] : d[15:8]);
endfunction
wire [1:0] he_l1 = (hvfold_break_sim == 3'd2) ? vipt_res_lane : {vipt_res_lane[1] || vipt_res_lane[0], vipt_res_lane[1] || !vipt_res_lane[0]};
`Z486_KEEP_NODE wire [16:0] he_w0 = {rd_data0_r[{vipt_res_tb, 3'd7}], (hvfold_break_sim == 3'd2) ? hv_byte0(rd_data0_r, vipt_res_lane) : hv_byte1(rd_data0_r, vipt_res_lane),
                                     hv_byte0(rd_data0_r, vipt_res_lane)};
`Z486_KEEP_NODE wire [16:0] he_w1 = {rd_data1_r[{vipt_res_tb, 3'd7}], hv_byte1(rd_data1_r, vipt_res_lane), hv_byte0(rd_data1_r, vipt_res_lane)};
`Z486_KEEP_NODE wire [16:0] he_w2 = {rd_data2_r[{vipt_res_tb, 3'd7}], hv_byte1(rd_data2_r, vipt_res_lane), hv_byte0(rd_data2_r, vipt_res_lane)};
`Z486_KEEP_NODE wire [16:0] he_w3 = {rd_data3_r[{vipt_res_tb, 3'd7}], hv_byte1(rd_data3_r, vipt_res_lane), hv_byte0(rd_data3_r, vipt_res_lane)};
`Z486_KEEP_NODE wire [16:0] he_p  = {patch_fwd_data_r[{vipt_res_tb, 3'd7}], hv_byte1(patch_fwd_data_r, vipt_res_lane), hv_byte0(patch_fwd_data_r, vipt_res_lane)};
`Z486_KEEP_NODE wire [16:0] he_s  = {req_din_r[{vipt_res_tb, 3'd7}], hv_byte1(req_din_r, vipt_res_lane), hv_byte0(req_din_r, vipt_res_lane)};
`Z486_KEEP_NODE wire [2:0]  he_st = {vw_ste[vipt_res_tb], vw_ste[he_l1], vw_ste[vipt_res_lane]} & {3{hvfold_break_sim != 3'd3}};
`Z486_KEEP_NODE wire [2:0]  he_sv = he_st & {3{vq_b0 && (&vq_b[6:4])}};                                                      // (pgsel)
`Z486_KEEP_NODE wire        he_pf = (|vw_pw) && vw_pok && (hvfold_break_sim != 3'd4);                                                 // (peq)
`Z486_KEEP_NODE wire [16:0] he_01 = ({17{he_hv[0]}} & he_w0) | ({17{he_hv[1]}} & he_w1);
`Z486_KEEP_NODE wire [16:0] he_23 = ({17{he_hv[2]}} & he_w2) | ({17{he_hv[3]}} & he_w3);
wire [16:0] he_m = {he_sv[2], {8{he_sv[1]}}, {8{he_sv[0]}}};
`Z486_KEEP_NODE wire [16:0] he_a = (he_m & he_s) | (~he_m & (({17{he_pf}} & he_p) | ({17{!he_pf}} & (he_01 | he_23))));
`Z486_KEEP_NODE wire [16:0] he_b = (he_m & he_s) | (~he_m & (({17{he_pf}} & he_p) | ({17{!he_pf}} & (he_01 | he_23))));
assign vipt_res_ba = he_a;
assign vipt_res_bb = he_b;
// synthesis translate_off
wire [16:0] p2i_he_ref = {vipt_resolve_data[{vipt_res_tb, 3'd7}], hv_byte1(vipt_resolve_data, vipt_res_lane), hv_byte0(vipt_resolve_data, vipt_res_lane)};
wire [11:0] p2i_hv_old = {~fill_probe_mask & {rd_valid3_r && (rd_tag3_r == vipt_resolve_tag_a), rd_valid2_r && (rd_tag2_r == vipt_resolve_tag_a),
                                                rd_valid1_r && (rd_tag1_r == vipt_resolve_tag_a), rd_valid0_r && (rd_tag0_r == vipt_resolve_tag_a)},
                          ~fill_probe_mask & {rd_valid3_r && (rd_tag3_r == vipt_resolve_tag_b), rd_valid2_r && (rd_tag2_r == vipt_resolve_tag_b),
                                                rd_valid1_r && (rd_tag1_r == vipt_resolve_tag_b), rd_valid0_r && (rd_tag0_r == vipt_resolve_tag_b)},
                          rd_valid3_r && (rd_tag3_r == req_tag_r), rd_valid2_r && (rd_tag2_r == req_tag_r),
                          rd_valid1_r && (rd_tag1_r == req_tag_r), rd_valid0_r && (rd_tag0_r == req_tag_r)};
longint     p2i_he_n [0:4];
initial for (int k = 0; k < 5; k++) p2i_he_n[k] = 0;
always @(posedge clk) begin
    if (!reset && !$isunknown(p2i_hv_old) && ({vipt_hit_vec_a, vipt_hit_vec_b, lookup_hit_vec} !== p2i_hv_old))
        $fatal(1, "P2I HVFOLD MISMATCH: ways %b %b, a look-up's %b; before %b", vipt_hit_vec_a, vipt_hit_vec_b, lookup_hit_vec, p2i_hv_old);
    if (!reset && !$isunknown({p2i_he_ref, he_m}) && ((vipt_res_ba !== p2i_he_ref) || (vipt_res_bb !== p2i_he_ref)))
        $fatal(1, "P2I HVFOLD MISMATCH: a load's sign and bytes %05x %05x, in its dword %05x (%08x first byte %0d sign's %0d; store %b racing %b)", vipt_res_ba,
               vipt_res_bb, p2i_he_ref, vipt_resolve_data, vipt_res_lane, vipt_res_tb, he_sv, he_pf);
    if (!reset && vipt_resolve_hit) begin
        p2i_he_n[vipt_res_lane] <= p2i_he_n[vipt_res_lane] + 1;
        if ((|he_sv) || he_pf) p2i_he_n[4] <= p2i_he_n[4] + 1;
    end
end
final $display("[l1_cache] hvfold coverage: hits by the first byte's place %0d %0d %0d %0d, with bytes of a store that is on its way %0d", p2i_he_n[0], p2i_he_n[1],
               p2i_he_n[2], p2i_he_n[3], p2i_he_n[4]);
// synthesis translate_on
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
wire vipt_far_b = ramin[2] ? (|vipt_resolve_phys_b[31:27]) : vipt_out_b;
// (hvfold: the hit's own copy of the ways, and what else it asks, side by side: one gate behind them)
`Z486_KEEP_NODE wire       hc_ok = cache_enable && !shared_resolve_b && !vipt_vga_b && !vipt_far_b;                       // (pgsel)
assign vipt_resolve_hit_core = hc_ok && (|vipt_hit_vec_b);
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
// waits as before (probe_in_fill: the tags and the PLRU it read are older than the new line).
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
// P2i Lab (nlm, the Fast core only, 2026-12-29): A COPY TO THE VIDEO MEMORY HAS ITS SOURCE'S NEXT LINE ASKED FOR AHEAD. The copy takes two clocks a double word
// (z486.sv, fmv, fmvid), 8 for a line of 16 bytes, and the memory gives a line in 12 or 13; but the next line was asked for only when the copy wanted its first
// double word, and that waited for the whole way to the memory: 20 clocks a line. Now the fill of the next line begins with the last dword of the one before it
// (nl_go), when the copy has read in this one (nl_want_r: never more than one line ahead), goes on for two lines at least (nl_on, z486.sv), and nothing else wants
// the cache or the memory (no store in the queue, no request). Only inside the same page of 4 KB, so it is the same kind of memory and no translation is needed.
// The next line may be in the cache already. To look would need the tags' read port, and compares of its own; a line is never newer here than in the memory
// and the store queue, so its whole set is cleared instead, as a DMA write does (nl_clr_r, in the snoop's own register), before the line's own
// tag is written; if DMA writes held the clear back until then the line is not kept (tag_fill_keep). A long copy goes through all the sets anyway.
// Nobody waits for the first dword of such a line (fill_target_returned stays 1): the copy's reads probe while it comes, and again if their dword is not
// there yet (data_access.sv, ucrt).
// Checks "P2I NLM MISMATCH" (below the state machine) and "P2I PAYFREE", "P2I MEMADR", "P2I INITSET". +p2i_nlm_off (simulation only): as before. +p2i_nlm_break=N
// (simulation only, broken versions for them): 1, the set is not cleared; 2, the page's end is not looked at; 3, the first dword is given as an answer; 4, the
// clear comes 24 clocks late and the line is kept all the same.
`ifdef P2I_CORE_FAST
localparam bit NLM = 1'b1;
`else
localparam bit NLM = 1'b0;
`endif
logic       nlm_off_sim = 1'b0;
logic [2:0] nlm_break_sim = 3'd0;
logic       nl_late_sim = 1'b0;                  // (broken version 4, and the test of the clear that comes late: +p2i_nlm_late)
// synthesis translate_off
logic       p2i_nl_lt = 1'b0;
initial begin
    if ($test$plusargs("p2i_nlm_off")) nlm_off_sim = 1'b1;
    if (!$value$plusargs("p2i_nlm_break=%d", nlm_break_sim)) nlm_break_sim = 3'd0;
    if ($test$plusargs("p2i_nlm_late")) p2i_nl_lt = 1'b1;
end
// synthesis translate_on
reg                nl_v_r    = 1'b0;             // nl_set_r is the set behind that of the line being filled
reg [SET_BITS-1:0] nl_set_r;
reg                nl_want_r = 1'b0;             // the copy has probed for a dword of that line
reg                nl_ok_r   = 1'b0;             // with its last dword the next line's fill begins
reg                nl_clr_r  = 1'b0;             // the set of a line begun so is still to be cleared
wire fill_last_word;                     // the fill's last dword (below)
wire fill_ends_now = FILLNEXT && !fillnext_off_sim && (state == S_FILL) && mem_resp_valid &&
                     fill_last_word && !wide_fill_install && !mem_line_resp_valid;
wire fill_open_now = !cpu_valid_nf && !(fill_held && (sthold_break_sim != 3'd4)) && (((state == S_IDLE) && ready_r && !probe_in_fill) ||          // (fsnf)
                                       (fill_ends_now && !nl_ok_r && (!probe_in_fill || (fillnext_break_sim == 4'd2))));              // (nlm)
wire vipt_fill_start_now = vipt_resolve_valid && vipt_resolve_fill && cache_enable &&
                           !shared_resolve_b && !vipt_vga_b && !(vipt_out_b && ramin[2]) && !(|vipt_hit_vec_b) &&          // (pgsel)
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
                           (((state == S_IDLE) && ready_r && !probe_in_fill) || (fill_ends_now && !probe_in_fill)))))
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
assign vipt_miss_retry = FILLRP && !fillrp_off_sim && ((state == S_FILL) || probe_in_fill);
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
// P2i Lab (lnsrc, space only, 2026-12-23): the line of a miss that is found now, one select for the memory port and for the fill's own registers. These took a
// request's line from req_tag_r, req_set_r and req_word_r, loaded with req_addr_r whenever a request is accepted. For the port it gives, in S_FILL, the
// line that is still to be asked for (memadr, below): no clock of S_FILL in which the fill's registers are loaded is one of these (a fill ends after its request).
// Check "P2I PAYFREE MISMATCH (fill)". +p2i_lnsrc_break=1 (simulation only, a broken version for it): a request's miss takes the probe's address.
logic lnsrc_break_sim = 1'b0;
logic [1:0] memadr_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_lnsrc_break")) lnsrc_break_sim = 1'b1;
    if (!$value$plusargs("p2i_memadr_break=%d", memadr_break_sim)) memadr_break_sim = 2'd0;
end
// synthesis translate_on
wire        ma_own    = ((state == S_FILL) && !fill_requested && (memadr_break_sim != 2'd2)) || nl_ok_r;                     // (nlm: the next line's)
wire [31:0] miss_addr = ma_own ? {fill_line[31:SET_MSB+1], nl_ok_r ? nl_set_r : fill_set, fill_target_word & {WORD_OFFSET_BITS{!nl_ok_r}}, 2'b00} :
                        ((state == S_LOOKUP) && !lnsrc_break_sim) ? req_addr_r :
                        {vipt_resolve_phys_addr[31:27] & {5{adr_full}}, vipt_resolve_phys_addr[26:0]};
wire [31:0] early_addr = ((l1early_break_sim == 4'd1) && (state != S_FILL)) ? vipt_resolve_phys_addr : miss_addr;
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
assign cpu_wr_ready = ready_r || lookup_wr_open || fill_wr_open_r;                   // (sthold)
wire lookup_wr_accept = cpu_valid && cpu_write && lookup_wr_open;
wire fill_wr_accept   = cpu_valid && cpu_write && fill_wr_open_r;                    // (sthold)
wire accept_cpu = (cpu_valid && ready_r && can_accept_cpu) || lookup_wr_accept || fill_wr_accept;
wire [29:0] req_addr_dw = req_addr_r[31:2];
wire [29:0] fill_addr_dw = {fill_line, fill_count};                      // (fillown)
// The fill's last dword: the one before its first (word 0 unless wrapping); in a 486's order the opposite one (xord).
assign fill_last_word = LINE_WRAP ? (xord ? (fill_count == ~fill_target_word) : ((fill_count + 1'b1) == fill_target_word))
                                  : (fill_count == {WORD_OFFSET_BITS{1'b1}});
wire lookup_read_hit_now = (state == S_LOOKUP) && req_valid_r &&
                           !req_write_r && !req_uncacheable_r && lookup_hit;

// P2i Lab (sqnofw, space only, 2026-12-23; a slow path goes too): a read that hits takes the L1's word alone, as the direct loads and a store's own merge do
// already: the L1 is never older than the store queue. A store whose line is there writes it in the clock in which it enters the queue, whatever its
// class; a line that comes takes the queue's bytes with each dword; a DMA write takes its lines away whole; a store that is refused enters neither. A read
// around the cache leaves only with the queue empty and nothing enters before its answer: it takes the memory's dword (fill_word_data: no byte is the
// queue's then). Check "P2I SQNOFW": the former merges, in every read hit and at every such answer. +p2i_sqnofw_break=1 (simulation only, a broken
// version for it): a store that hits while another one waits does not write the L1.
logic [1:0] sqnofw_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sqnofw_break=%d", sqnofw_break_sim)) sqnofw_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (doutsel, timing only, 2026-12-17): the answer is taken with cpu_resp_valid only, so its select needs no hit:
// resp_valid_r is never set in S_LOOKUP (it comes from S_FILL or S_BYPASS_WAIT, which leave to S_IDLE).
// Check "P2I DOUTSEL" (simulation). +p2i_doutsel_break=1 (simulation only, a broken version for it): a fill's answer
// is taken from the lookup.
logic [3:0] doutsel_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_doutsel_break=%d", doutsel_break_sim)) doutsel_break_sim = 4'd0;
always @(posedge clk)
    if (!reset && cpu_resp_valid && (cpu_dout !== (lookup_read_hit_now ? lookup_read_data : dout_r)))
        $fatal(1, "P2I DOUTSEL MISMATCH: %08x, with the hit %08x (state %0d hit %b resp %b)",
               cpu_dout, lookup_read_hit_now ? lookup_read_data : dout_r, state, lookup_read_hit_now, resp_valid_r);
// synthesis translate_on
assign cpu_dout = ((state == S_LOOKUP) || (doutsel_break_sim == 4'd1)) ? lookup_read_data : dout_r;                // (sqnofw)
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
// P2i Lab (sqfreg, timing only, 2026-12-20): the count of the fill's dwords moves only with a dword that memory gives, and what is made ready for the
// next one follows it in the same clock. +p2i_sqfreg_break (simulation only, a broken version for "P2I SQRAM"): it does not follow.
logic sqfreg_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sqfreg_break")) sqfreg_break_sim = 1'b1;
// synthesis translate_on
wire                         fill_adv = (state == S_FILL) && (wide_fill_install || (!mem_line_resp_valid && mem_resp_valid)) && !sqfreg_break_sim;
// P2i Lab (sqone, space only, 2026-12-23): one compare of each entry's address in place of three: with the request's dword; in S_FILL, where no store enters
// the queue and nobody asks about the request, with a dword of the line that is filled: the first one until memory has taken the line's request (no
// dword comes before the clock behind that), then the one behind the current one. The select stands on no way to a load's data: since sqnofw this compare
// serves the queue alone (the merge, the entries' own bytes, and a clock ahead the fill's bytes), and the copy of the request's address that was
// made for the load's (req_addr_sqf_r, sqfcopy) is gone. Check "P2I SQONE", in S_LOOKUP and in S_FILL. +p2i_sqone_break=N (simulation only, broken
// versions for it): 1, the request's line in S_FILL; 2, the first dword is not waited for.
logic [1:0] sqone_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sqone_break=%d", sqone_break_sim)) sqone_break_sim = 2'd0;
// synthesis translate_on
wire                         fw_wait = (!fill_requested || mem_valid_r) && (sqone_break_sim != 2'd2);
wire  [WORD_OFFSET_BITS-1:0] fw_word = fw_wait ? fill_count : fill_next(fill_count, fill_target_word[0], xord && (xord_break_sim != 2'd2));      // (xord)
wire                  [31:2] sqc_addr = ((state == S_FILL) && (sqone_break_sim != 2'd1)) ? {fill_line, fw_word} : req_addr_r[31:2];
// P2i Lab (sqfcmp, timing only, 2026-12-17): the compares with every store of the queue, in the shape that the FPGA needs: three address bits in one
// LUT, then their AND. Written as one 30-bit compare, Quartus made a chain of five LUTs of it. (adr27: bits 31:27 are 0 on both sides on the board.)
// +p2i_sqfcmp_break=1 (simulation only, a broken version for "P2I SQONE"): bits 7:5 are not compared.
logic sqfcmp_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sqfcmp_break")) sqfcmp_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire [8*STOREQ_DEPTH-1:0] sqf_g;      // [0]: bits 4:2, [1]: bits 7:5 .. [7]: bits 25:23
wire [STOREQ_DEPTH-1:0] sqf_m;                        // the entry is there, and its dword is the one that is looked for
genvar sqc;
generate
for (sqc = 0; sqc < STOREQ_DEPTH; sqc = sqc + 1) begin : sqf_cmp
    wire [29:0] sqx = storeq_addr[sqc] ^ sqc_addr;
    assign sqf_g[8*sqc +: 8] = {~|sqx[23:21], ~|sqx[20:18], ~|sqx[17:15], ~|sqx[14:12], ~|sqx[11:9], ~|sqx[8:6],
                                ~|sqx[5:3] || sqfcmp_break_sim, ~|sqx[2:0]};
    assign sqf_m[sqc] = storeq_valid[sqc] && (&sqf_g[8*sqc +: 8]) && !sqx[24] && !(|sqx[29:25]);
end
endgenerate
// P2i Lab (sqprev, space only, 2026-12-23): whether a store merges into the newest entry: that entry's compare, which exists, in place of a select of eight addresses
// and a compare behind it. Shorter than before (the queue's count and the port's readiness wait for it). An entry that is there means a queue that is not
// empty. Check "P2I SQPREV": the former test, in every clock of S_LOOKUP. +p2i_sqprev_break=1 (simulation only, a broken version for it): the entry before it.
logic sqprev_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sqprev_break")) sqprev_break_sim = 1'b1;
// synthesis translate_on
// +p2i_sqown_break=1 (simulation only, a broken version for "P2I SQOWN": sqown, in the state machine): an older entry of the dword keeps the bytes of a new store.
logic sqown_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sqown_break")) sqown_break_sim = 1'b1;
// synthesis translate_on
wire storeq_merge_lookup = sqf_m[sqprev_break_sim ? storeq_prev_idx(storeq_prev) : storeq_prev] &&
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

// P2i Lab (sqram): the memories' write: a new entry's four bytes, or the bytes of a merged store.
logic [2:0] sqram_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sqram_break=%d", sqram_break_sim)) sqram_break_sim = 3'd0;
// synthesis translate_on
wire                       sq_st = (state == S_LOOKUP) && req_write_r && (!req_protect_write_r || (sqram_break_sim == 3'd4));     // a store enters the queue in this clock
wire                 [3:0] sq_we = {4{sq_st}} & ({4{!storeq_merge_lookup || (sqram_break_sim == 3'd2)}} | req_be_r);
wire [STOREQ_IDX_BITS-1:0] sq_wa = storeq_merge_lookup ? storeq_prev : storeq_head;
always_ff @(posedge clk) begin
    if (sq_we[0]) sq_ram0[sq_wa] <= {req_addr_r[8:2],   req_be_r[0], req_din_r[7:0]};
    if (sq_we[1]) sq_ram1[sq_wa] <= {req_addr_r[14:9],  req_be_r[1], req_din_r[15:8]};
    if (sq_we[2]) sq_ram2[sq_wa] <= {req_addr_r[20:15], req_be_r[2], req_din_r[23:16]};
    if (sq_we[3]) sq_ram3[sq_wa] <= {req_addr_r[26:21], req_be_r[3], req_din_r[31:24]};
end
// The entry that owns each byte of the fill's next dword: for each byte the youngest entry of that dword that has it enabled (storeq_own_be_r: at
// most one). Loaded, from the queue as it stands, until memory takes the line's request: by then a drain that was on its way has ended
// (they share the port) and none leaves any more, nor does a store enter; then with each dword that comes (sqfill, sqfreg). 0 outside S_FILL.
// +p2i_sqfill_break=1 (simulation only, a broken version for "P2I SQRAM"): not loaded for the first dword.
logic [3:0] sqfill_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sqfill_break=%d", sqfill_break_sim)) sqfill_break_sim = 4'd0;
// synthesis translate_on
logic                 [3:0] fw_be_n, fw_be_r;
logic [STOREQ_IDX_BITS-1:0] fw_ix_n [0:3];
logic [STOREQ_IDX_BITS-1:0] fw_ix_r [0:3];
always_comb
    for (int b = 0; b < 4; b++) begin
        fw_be_n[b] = 1'b0;
        fw_ix_n[b] = {STOREQ_IDX_BITS{1'b0}};
        for (int i = 0; i < STOREQ_DEPTH; i++) begin
            fw_be_n[b] = fw_be_n[b] | (sqf_m[i] && storeq_own_be_r[i][b]);
            fw_ix_n[b] = fw_ix_n[b] | ({STOREQ_IDX_BITS{sqf_m[i] && storeq_own_be_r[i][b]}} & i[STOREQ_IDX_BITS-1:0]);
        end
    end
always_ff @(posedge clk)
    if ((state != S_FILL) || (fw_wait && (sqfill_break_sim != 4'd1)) || fill_adv) begin
        fw_be_r <= fw_be_n & {4{state == S_FILL}};
        for (int b = 0; b < 4; b++) fw_ix_r[b] <= fw_ix_n[b];
    end
// The memories' read.
wire                       sq_rf  = (state == S_FILL) && (sqram_break_sim != 3'd3);
wire [STOREQ_IDX_BITS-1:0] sq_ra0 = sq_rf ? fw_ix_r[0] : storeq_tail;
wire [STOREQ_IDX_BITS-1:0] sq_ra1 = sq_rf ? fw_ix_r[1] : storeq_tail;
wire [STOREQ_IDX_BITS-1:0] sq_ra2 = sq_rf ? fw_ix_r[2] : storeq_tail;
wire [STOREQ_IDX_BITS-1:0] sq_ra3 = sq_rf ? fw_ix_r[3] : storeq_tail;
logic [3:0] sq_soon_sim = 4'd0;                       // simulation only: this byte's word was written in the clock before
// synthesis translate_off
logic                 [3:0] p2i_sq_we_r = 4'd0;
logic [STOREQ_IDX_BITS-1:0] p2i_sq_wa_r = '0;
always_ff @(posedge clk) begin
    p2i_sq_we_r <= sq_we;
    p2i_sq_wa_r <= sq_wa;
end
always_comb sq_soon_sim = p2i_sq_we_r & {p2i_sq_wa_r == sq_ra3, p2i_sq_wa_r == sq_ra2, p2i_sq_wa_r == sq_ra1, p2i_sq_wa_r == sq_ra0};
// synthesis translate_on
wire [15:0] sq_q0 = sq_ram0[sq_ra0] ^ {16{sq_soon_sim[0]}};
wire [14:0] sq_q1 = sq_ram1[sq_ra1] ^ {15{sq_soon_sim[1]}};
wire [14:0] sq_q2 = sq_ram2[sq_ra2] ^ {15{sq_soon_sim[2]}};
wire [14:0] sq_q3 = sq_ram3[sq_ra3] ^ {15{sq_soon_sim[3]}};
// The drain: the oldest entry. If the store of the clock before is the oldest one (it entered an empty queue, or merged into its only entry), its bytes
// come from their copy, and the address from the fill's registers, which every clock of S_LOOKUP loads with the request's. The bytes of a store that
// merges in this very clock go over them (drain_merge_now).
reg         sq_st_r, sq_new_r;                        // the clock before: a store entered the queue; it has an entry of its own
reg   [3:0] sq_be_r;
reg  [31:0] sq_din_r;
always_ff @(posedge clk) begin
    sq_st_r  <= sq_st;
    sq_new_r <= !storeq_merge_lookup;
    sq_be_r  <= req_be_r;
    sq_din_r <= req_din_r;
end
wire        sq_byp = sq_st_r && (storeq_prev == storeq_tail) && (sqram_break_sim != 3'd1);
`Z486_KEEP_NODE wire [3:0] sq_lcp = {4{sq_byp}} & ({4{sq_new_r}} | sq_be_r);         // the byte was written in the clock before: the copy
`Z486_KEEP_NODE wire [3:0] sq_lnw = {4{drain_merge_now}} & req_be_r;                 // it is written in this one
wire  [3:0] sq_dbe = sq_lnw | (sq_lcp & sq_be_r) | (~sq_lcp & {sq_q3[8], sq_q2[8], sq_q1[8], sq_q0[8]});
wire [31:0] sq_dram = {sq_q3[7:0], sq_q2[7:0], sq_q1[7:0], sq_q0[7:0]};
logic [31:0] sq_ddin;
always_comb
    for (int b = 0; b < 4; b++)
        sq_ddin[8*b +: 8] = sq_lnw[b] ? req_din_r[8*b +: 8] : sq_lcp[b] ? sq_din_r[8*b +: 8] : sq_dram[8*b +: 8];
// The fill: its current dword with the queue's bytes over it. (dinmem) data_access.sv takes the two parts apart: fill_sq_data counts where fill_sq_be is set.
// A line that comes whole (mem_line_resp_valid, the memory of another board) is kept as it came: each of its dwords takes the queue's bytes when
// it is written, by the same way; its missing dword leaves at once.
assign fill_sq_be   = fw_be_r;
assign fill_sq_data = sq_dram;
wire [31:0] fill_src = wide_fill_install ? wide_fill_line[{fill_count, 5'b0} +: 32] : mem_dout;
always_comb
    for (int b = 0; b < 4; b++)
        fill_word_data[8*b +: 8] = fill_sq_be[b] ? fill_sq_data[8*b +: 8] : fill_src[8*b +: 8];
wire  [31:0] wide_target_src = mem_line_dout[{fill_target_word, 5'b0} +: 32];
wire   [3:0] wide_target_be;
wire  [31:0] wide_target_sq;
logic [31:0] wide_target_data;
always_comb
    for (int b = 0; b < 4; b++)
        wide_target_data[8*b +: 8] = wide_target_be[b] ? wide_target_sq[8*b +: 8] : wide_target_src[8*b +: 8];
generate
if (LINE_WRAP) begin : g_wide_target                  // the missing dword is the line's first one
    assign wide_target_be = fill_sq_be;
    assign wide_target_sq = fill_sq_data;
end else begin : g_wide_target                        // the first one is dword 0: the missing one has its own registers
    logic                 [3:0] wt_be_r;
    logic [STOREQ_IDX_BITS-1:0] wt_ix_r [0:3];
    always_ff @(posedge clk)
        if ((state != S_FILL) || fw_wait)
            for (int b = 0; b < 4; b++) begin
                wt_be_r[b] <= 1'b0;
                for (int i = 0; i < STOREQ_DEPTH; i++)
                    if ((state == S_FILL) && storeq_valid[i] && (storeq_addr[i] == {fill_line, fill_target_word}) && storeq_own_be_r[i][b]) begin
                        wt_be_r[b] <= 1'b1;
                        wt_ix_r[b] <= i[STOREQ_IDX_BITS-1:0];
                    end
            end
    wire [15:0] wt_q0 = sq_ram0[wt_ix_r[0]];
    wire [14:0] wt_q1 = sq_ram1[wt_ix_r[1]];
    wire [14:0] wt_q2 = sq_ram2[wt_ix_r[2]];
    wire [14:0] wt_q3 = sq_ram3[wt_ix_r[3]];
    assign wide_target_be = wt_be_r;
    assign wide_target_sq = {wt_q3[7:0], wt_q2[7:0], wt_q1[7:0], wt_q0[7:0]};
end
endgenerate

// The former age-ordered merge chain, kept for the simulation check below only.
// synthesis translate_off
// (sqram, sqown) the former registers, by the state machine's former statements, with the former test for a merge and the former compares: nothing of the
// new logic stands in them
wire p2i_sq_st = (state == S_LOOKUP) && !req_protect_write_r && req_write_r;
wire p2i_sq_mg = !storeq_empty && storeq_valid[storeq_prev] && (storeq_addr[storeq_prev] == req_addr_r[31:2]) &&
                 !req_uncacheable_r && !(storeq_prev == storeq_tail && storeq_draining);
logic [3:0] p2i_own_ref [0:STOREQ_DEPTH-1];            // (sqown) the entries' own bytes
always_ff @(posedge clk)
    if (!reset && p2i_sq_st) begin
        for (int i = 0; i < STOREQ_DEPTH; i++)
            if (storeq_valid[i] && (storeq_addr[i] == req_addr_r[31:2])) p2i_own_ref[i] <= p2i_own_ref[i] & ~req_be_r;
        if (p2i_sq_mg) begin
            storeq_data[storeq_prev] <= merge32(storeq_data[storeq_prev], req_din_r, req_be_r);
            storeq_be[storeq_prev] <= storeq_be[storeq_prev] | req_be_r;
            p2i_own_ref[storeq_prev] <= p2i_own_ref[storeq_prev] | req_be_r;
        end else begin
            storeq_data[storeq_head] <= req_din_r;
            storeq_be[storeq_head] <= req_be_r;
            p2i_own_ref[storeq_head] <= req_be_r;
        end
    end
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
// "P2I SQNOFW", "P2I SQONE", "P2I SQPREV", "P2I SQRAM", "P2I SQOWN": the answers, the compares, the merge, what the drain and the fill take, the entries' own
// bytes, against the former registers (whether fw_word is the right dword of the line: "P2I SQRAM", with each dword that comes); "P2I ADR27": what comes
// here is the RAM's (sqnofw and adr27 count on it)
wire        p2i_sq_dw = (state == S_FILL) && mem_resp_valid && !mem_line_resp_valid && !wide_fill_install;      // a dword of a fill comes
wire        p2i_sq_wl = (state == S_FILL) && mem_line_resp_valid && !wide_fill_install;                         // a line comes whole
wire        p2i_sq_dm  = p2i_sq_st && p2i_sq_mg && (storeq_prev == storeq_tail);                              // a merge into the entry that leaves
wire [31:0] p2i_sq_din = p2i_sq_dm ? merge32(storeq_data[storeq_tail], req_din_r, req_be_r) : storeq_data[storeq_tail];
wire  [3:0] p2i_sq_be  = p2i_sq_dm ? (storeq_be[storeq_tail] | req_be_r) : storeq_be[storeq_tail];
logic [3:0] p2i_sq_fbe;                               // the bytes of the fill's current dword that the queue has, as it stands now
always_comb begin
    p2i_sq_fbe = 4'd0;
    for (int i = 0; i < STOREQ_DEPTH; i++)
        if (storeq_valid[i] && (storeq_addr[i] == fill_addr_dw)) p2i_sq_fbe = p2i_sq_fbe | storeq_be[i];
end
logic [127:0] p2i_sq_line;
longint       p2i_sq_n [0:9] = '{default: 0};
always @(posedge clk) if (!reset) begin
    if (ramin[2] && accept_cpu && (cpu_addr >= (32'h0100_0000 << ramin[1:0])))
        $fatal(1, "P2I ADR27: a request at %08x (write %b), beyond the RAM (size code %0d), comes to the data cache", cpu_addr, cpu_write, ramin[1:0]);
    if (ramin[2] && vipt_fill_start_now && (vipt_resolve_phys_addr >= (32'h0100_0000 << ramin[1:0])))
        $fatal(1, "P2I ADR27: a probe's miss at %08x, beyond the RAM (size code %0d), starts a fill", vipt_resolve_phys_addr, ramin[1:0]);
    if (lookup_read_hit_now && (lookup_read_data !== sqf_ref_lookup))
        $fatal(1, "P2I SQNOFW MISMATCH: a read hit at %08x: the L1's word %08x, with the store queue's bytes %08x", req_addr_r, lookup_read_data, sqf_ref_lookup);
    if ((state == S_BYPASS_WAIT) && mem_resp_valid && (fill_word_data !== sqf_ref_bypass))
        $fatal(1, "P2I SQNOFW MISMATCH: a read around the cache at %08x: %08x, with the store queue's bytes %08x", req_addr_r, fill_word_data, sqf_ref_bypass);
    for (int i = 0; i < STOREQ_DEPTH; i++) begin
        if (((state == S_LOOKUP) || (state == S_FILL)) &&
            (sqf_m[i] !== (storeq_valid[i] && (storeq_addr[i] == ((state == S_FILL) ? {fill_line, fw_word} : req_addr_dw)))))
            $fatal(1, "P2I SQONE MISMATCH: entry %0d (there %b, %08x): %b, request %08x, line %08x dword %0d (state %0d)", i, storeq_valid[i],
                   {storeq_addr[i], 2'b00}, sqf_m[i], req_addr_r, {fill_line, 4'd0}, fw_word, state);
        if (storeq_valid[i] && (storeq_own_be_r[i] !== p2i_own_ref[i]))
            $fatal(1, "P2I SQOWN MISMATCH: entry %0d (%08x) owns %b, before %b", i, {storeq_addr[i], 2'b00}, storeq_own_be_r[i], p2i_own_ref[i]);
        if (storeq_valid[i] && ({sq_ram3[i], sq_ram2[i], sq_ram1[i], sq_ram0[i]} !==
                                {storeq_addr[i][24:19], storeq_be[i][3], storeq_data[i][31:24], storeq_addr[i][18:13], storeq_be[i][2], storeq_data[i][23:16],
                                 storeq_addr[i][12:7], storeq_be[i][1], storeq_data[i][15:8], storeq_addr[i][6:0], storeq_be[i][0], storeq_data[i][7:0]}))
            $fatal(1, "P2I SQRAM MISMATCH: entry %0d in the memories %h %h %h %h, the registers %08x be %b data %08x", i, sq_ram3[i], sq_ram2[i], sq_ram1[i],
                   sq_ram0[i], {storeq_addr[i], 2'b00}, storeq_be[i], storeq_data[i]);
    end
    if ((state == S_LOOKUP) && (storeq_merge_lookup !== p2i_sq_mg))
        $fatal(1, "P2I SQPREV MISMATCH: a merge %b, before %b (%08x, the newest entry %0d %08x)", storeq_merge_lookup, p2i_sq_mg, req_addr_r, storeq_prev,
               {storeq_addr[storeq_prev], 2'b00});
    if (drain_issue_now && ({sq_dbe, sq_ddin} !== {p2i_sq_be, p2i_sq_din}))
        $fatal(1, "P2I SQRAM MISMATCH: a drain of %08x: be %b data %08x, the registers %b %08x (a store in the clock before %b)", {storeq_addr[storeq_tail], 2'b00},
               sq_dbe, sq_ddin, p2i_sq_be, p2i_sq_din, sq_st_r);
    if (p2i_sq_dw && ((fill_word_data !== sqf_ref_fill) || (fill_sq_be !== p2i_sq_fbe)))
        $fatal(1, "P2I SQRAM MISMATCH: the fill's dword %08x: %08x (the queue's bytes %b), the registers %08x (%b)", {fill_addr_dw, 2'b00}, fill_word_data,
               fill_sq_be, sqf_ref_fill, p2i_sq_fbe);
    if (p2i_sq_wl) begin
        p2i_sq_line <= sqf_ref_wide;
        if (wide_target_data !== sqf_ref_wide[{fill_target_word, 5'b0} +: 32])
            $fatal(1, "P2I SQRAM MISMATCH: a whole line's missing dword %08x, the registers %08x", wide_target_data, sqf_ref_wide[{fill_target_word, 5'b0} +: 32]);
    end
    if ((state == S_FILL) && wide_fill_install && (fill_word_data !== p2i_sq_line[{fill_count, 5'b0} +: 32]))
        $fatal(1, "P2I SQRAM MISMATCH: a whole line's dword %0d %08x, the registers %08x", fill_count, fill_word_data, p2i_sq_line[{fill_count, 5'b0} +: 32]);
    if (lookup_read_hit_now && (|sqf_m)) p2i_sq_n[0] <= p2i_sq_n[0] + 1;
    if ((state == S_BYPASS_WAIT) && mem_resp_valid) p2i_sq_n[1] <= p2i_sq_n[1] + 1;
    if (sq_st && !storeq_merge_lookup) p2i_sq_n[2] <= p2i_sq_n[2] + 1;
    if (sq_st && storeq_merge_lookup) p2i_sq_n[3] <= p2i_sq_n[3] + 1;
    if (drain_issue_now) p2i_sq_n[4] <= p2i_sq_n[4] + 1;
    if (drain_issue_now && sq_byp) p2i_sq_n[5] <= p2i_sq_n[5] + 1;
    if (drain_issue_now && sq_byp && !sq_new_r) p2i_sq_n[6] <= p2i_sq_n[6] + 1;
    if (drain_issue_now && drain_merge_now) p2i_sq_n[7] <= p2i_sq_n[7] + 1;
    if (p2i_sq_dw && (fill_sq_be != 4'd0)) p2i_sq_n[8] <= p2i_sq_n[8] + 1;
    if ((state == S_FILL) && storeq_dequeuing) p2i_sq_n[9] <= p2i_sq_n[9] + 1;
end
final $display("[l1_cache] sqnofw coverage: read hits on a dword that the store queue has too %0d, reads around the cache %0d", p2i_sq_n[0], p2i_sq_n[1]);
final $display("[l1_cache] sqram coverage: stores %0d, merged %0d, drains %0d, of the store of the clock before %0d (merged %0d), with a merge in the same clock %0d; dwords of a fill with the queue's bytes %0d, drains that ended in S_FILL %0d",
               p2i_sq_n[2], p2i_sq_n[3], p2i_sq_n[4], p2i_sq_n[5], p2i_sq_n[6], p2i_sq_n[7], p2i_sq_n[8], p2i_sq_n[9]);
integer sqf_errors = 0;
always @(posedge clk) begin
    if (!reset) begin
        if (p2i_sq_dw && (sqf_ref_fill !== fill_word_data)) begin
            if (sqf_errors < 8)
                $display("[l1_cache] P2I STOREQ FORWARD MISMATCH at %0t: fill %h/%h", $time, sqf_ref_fill, fill_word_data);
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
// interface, which waits for the fill; demand requests still do, and stores but for one (sthold, the Fast core).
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
// cycle: the dwords come in order from the line's first one (fill_target_word when they wrap; in a 486's order a dword's
// number in the order is its number XOR the first one's, no difference: xord)
wire [WORD_OFFSET_BITS-1:0] fill_first_word = LINE_WRAP ? fill_target_word : {WORD_OFFSET_BITS{1'b0}};
wire [WORD_OFFSET_BITS-1:0] probe_word_order = xord ? vipt_probe_word ^ fill_first_word : vipt_probe_word - fill_first_word;
wire [WORD_OFFSET_BITS-1:0] fill_words_in = xord ? fill_count ^ fill_first_word : fill_count - fill_first_word;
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
// P2i Lab (spopen, the Fast core only, 2026-12-23): the store waits in S_SPRE for the first clock without a direct load's probe. It
// had its preread in the second clock at the latest, and the third load of "store ; load ; load ; load" lost a clock, always. Every
// probe that resolves meanwhile is compared with the waiting store and takes its bytes (vw_ste); one that misses goes to the replay
// place, the load beside it to the second one, and then no load issues: the store has its clock. The queue only empties while it
// waits. The other users of the read port stay out (data_access spre_c1_r, now "the L1 is in S_SPRE"). The instruction cache refuses a
// line that the waiting store will write (store_waits, l1_icache.sv): the store may wait longer than the prefetch looks back.
// Check "P2I SPOPEN" (here, l1_icache.sv, z486.sv). +p2i_spopen_off (simulation): as before. +p2i_spopen_break=N (simulation only,
// broken versions for the tests): 1, no bytes of the store from its third clock on; 2, data_access takes the cache for free while the
// store waits; 3, the store goes on with a load's read instead of its own; 4, the instruction cache does not look at the waiting store.
`ifdef P2I_CORE_FAST
localparam bit SPOPEN = 1'b1;
`else
localparam bit SPOPEN = 1'b0;
`endif
logic       spopen_off_sim = 1'b0;
logic [2:0] spopen_break_sim = 3'd0;
logic [7:0] spopen_age_sim = 8'd0;     // clocks of the store in S_SPRE before this one
// synthesis translate_off
initial if ($test$plusargs("p2i_spopen_off")) spopen_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_spopen_break=%d", spopen_break_sim)) spopen_break_sim = 3'd0;
always @(posedge clk) spopen_age_sim <= (state != S_SPRE) ? 8'd0 : (&spopen_age_sim) ? spopen_age_sim : spopen_age_sim + 8'd1;
longint p2i_spo_n [0:3] = '{default: 0};
always @(posedge clk) if (!reset && (state == S_SPRE)) begin
    if (vipt_probe_fire_d2 && (spopen_age_sim != 0)) p2i_spo_n[0] <= p2i_spo_n[0] + 1;
    if (!vipt_probe_fire_d2 && (spopen_age_sim >= 2)) p2i_spo_n[1] <= p2i_spo_n[1] + 1;
    if (longint'(spopen_age_sim) > p2i_spo_n[2]) p2i_spo_n[2] <= longint'(spopen_age_sim);
    if ((spopen_age_sim >= 2) && vipt_resolve_valid && vipt_lookup_store_match) p2i_spo_n[3] <= p2i_spo_n[3] + 1;
    if (!req_valid_r || !req_write_r)
        $fatal(1, "P2I SPOPEN MISMATCH: S_SPRE without a store (valid %b, write %b)", req_valid_r, req_write_r);
end
final if (p2i_spo_n[0] != 0)
    $display("[l1_cache] spopen coverage: loads probed beside a store that waited already %0d, stores that waited 3 clocks or more %0d (the longest %0d), loads that took such a store's bytes %0d",
             p2i_spo_n[0], p2i_spo_n[1], p2i_spo_n[2] + 1, p2i_spo_n[3]);
// synthesis translate_on
// synthesis translate_off
always_comb spopen_nob_sim = (spopen_break_sim == 3'd1) && (state == S_SPRE) && (spopen_age_sim >= 2);
// synthesis translate_on
wire spopen_on = SPOPEN && !spopen_off_sim;
reg  spre_def_r;                       // the second S_SPRE cycle: the store's deferred preread (spopen: never)
wire spre_open = (state == S_SPRE) && !spre_def_r && !spre2_off_sim;
assign store_waits = (spopen_on || sthold_on) && req_valid_r && req_write_r && !req_protect_write_r &&                // (sthold: in whatever state)
                     !((state == S_FILL) && (sthold_break_sim == 3'd2));
// (sthold) open in the clocks between the line's first dword and its third: from the next clock on, by the dwords that have come and the one that
// comes now; the last dword never comes while it is open. Closed by a request at the port (taken or not) and by a held store.
wire fwo_count = mem_resp_valid ? !fill_words_in[1] : (fill_words_in[1] ^ fill_words_in[0]);
always_ff @(posedge clk)
    fill_wr_open_r <= sthold_on && !reset && (state == S_FILL) && fwo_count && !wide_fill_install && !mem_line_resp_valid && !storeq_full &&
                      ((!req_valid_r && !(cpu_valid_nf && fill_wr_open_r)) || (sthold_break_sim == 3'd3));
// synthesis translate_off
longint p2i_sth_n [0:4] = '{default: 0};
always @(posedge clk) if (!reset) begin
    if (fill_wr_open_r && ((state != S_FILL) || (req_valid_r && (sthold_break_sim != 3'd3)) || storeq_full || !fill_target_returned ||
                           (fill_adv && fill_last_word) || wide_fill_install || mem_line_resp_valid))
        $fatal(1, "P2I STHOLD MISMATCH: open for a store in state %0d (held %b, queue full %b, target given %b, last dword %b)", state, req_valid_r, storeq_full,
               fill_target_returned, fill_last_word);
    if (fill_wr_accept && req_valid_r)
        $fatal(1, "P2I STHOLD MISMATCH: a second store is taken over the one at %08x", req_addr_r);
    if (req_valid_r && !((state == S_LOOKUP) || (state == S_SPRE) || (sthold_on && (state == S_FILL) && req_write_r)))
        $fatal(1, "P2I STHOLD MISMATCH: a request stands in state %0d (write %b)", state, req_write_r);
    if (req_valid_r && vipt_fill_start_now)
        $fatal(1, "P2I STHOLD MISMATCH: a fill starts over the store at %08x", req_addr_r);
    if (fill_wr_accept) p2i_sth_n[0] <= p2i_sth_n[0] + 1;
    if ((state == S_FILL) && req_valid_r && vipt_resolve_valid && vipt_lookup_store_match) p2i_sth_n[1] <= p2i_sth_n[1] + 1;
    if ((state == S_FILL) && req_valid_r && cpu_valid) p2i_sth_n[2] <= p2i_sth_n[2] + 1;
    if ((state == S_FILL) && cpu_valid && cpu_write && !fill_wr_open_r && !req_valid_r) p2i_sth_n[3] <= p2i_sth_n[3] + 1;
    if ((state == S_FILL) && req_valid_r && (req_addr_r[31:4] == fill_line)) p2i_sth_n[4] <= p2i_sth_n[4] + 1;
end
final if (p2i_sth_n[0] != 0)
    $display("[l1_cache] sthold coverage: stores taken in a fill %0d, loads that took such a store's bytes there %0d; clocks in which another request waited behind it %0d, in which a store waited for the opening or the last dword %0d; clocks of a held store for the line itself %0d",
             p2i_sth_n[0], p2i_sth_n[1], p2i_sth_n[2], p2i_sth_n[3], p2i_sth_n[4]);
// synthesis translate_on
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
// P2i Lab (tim25, timing only, 2026-12-31): and its other half (vipt_probe_share_cand) goes into a register here too, beside the equality: it went across the chip into data_access's two flags (cpu_write is one of the
// last signals of the clock: the slowest way of two compiles). The flags say "a D2 issue" now, the answer is the same in every clock. Check "P2I PSHARE", as before.
// +p2i_pshare_break=4 (simulation only, a broken version for it): any probe counts.
reg  vipt_share_eq_r, vipt_share_cd_r;
always @(posedge clk) begin
    vipt_share_eq_r <= vipt_probe_share_eq;
    vipt_share_cd_r <= vipt_probe_share_cand || (pshare_break_sim == 4'd4);
end
assign vipt_share_eq_q = vipt_share_eq_r && vipt_share_cd_r;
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
// P2i Lab (prad, timing only, 2026-12-23; below): the issue in the last gate: a store gives way only to a direct load that issues beside it, and whether it
// may, whether the paging unit asks and whether the port takes a probe are known without the issue. Check "P2I PRAD": the former value in every clock.
logic [2:0] prad_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_prad_break=%d", prad_break_sim)) prad_break_sim = 3'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire pra_spre = cpu_prio_fs && (vipt_pra_ld[1] || ((prad_break_sim == 3'd4) && vipt_pra_ld[0])) && !cpu_prio_pg &&
                                (ready_r || fprobe_r || prb_other);
wire spre_ns = vipt_pra_iss && pra_spre;
// synthesis translate_off
wire p2i_spre_ns = cpu_write && cpu_store_yield && vipt_probe_fire_d2;
always @(posedge clk)
    if (!reset && (spre_ns !== p2i_spre_ns))
        $fatal(1, "P2I PRAD MISMATCH: a store gives way %b, before %b (issue %b %b, store %b, paging unit %b, state %0d)", spre_ns, p2i_spre_ns, vipt_pra_iss,
               vipt_pra_ld, cpu_prio_fs, cpu_prio_pg, state);
// synthesis translate_on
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
// P2i Lab (prad, timing only, 2026-12-23): THE ADDRESS OF THE CACHE'S MEMORIES. The probe's address was put together in data_access, chosen here against the store's
// and the paging unit's, and went to 21 memory blocks: three gates and two ways across behind the address adder; who has the read port was found in three
// gates behind the issue (it lowers the store's priority) or behind the store. Now the sum's bits enter the memories' last gate themselves, beside the
// other sources, and one gate says whose address it is, from the issue, the store and the paging unit. Three sets of these gates, each beside its
// memories: tags and replacement bits, ways 0 and 1, ways 2 and 3. A direct load issues only if it can probe (z486.sv iss_cb, iss_tk): the
// issue and D2's instruction are enough. Check "P2I PRAD": the former address and select in every clock. +p2i_prad_break=N (simulation only, broken versions for
// it): 1, the sum enters also when another probe has the port; 2, a store beside an issuing load keeps the port; 3, in S_SPRE the load's probe does not get it;
// 4 (spre_ns, above), a store goes to S_SPRE without giving way.
function automatic logic pra_probe(input logic pg, input logic st, input logic iss, input logic yields, input logic spre, input logic open);
    pra_probe = !pg && (!st || (iss && yields)) && (!spre || (iss && open));
endfunction
// P2i Lab (praone, timing only, 2026-12-24): THE THREE SELECTS IN ONE GATE EACH. They have six inputs, but synthesis shared a part of them: the direct store, a late
// signal, went through a gate of its own (pra_probe) in front of all three, in two compiles of three. D2's two answers come once for each select
// now, so that there is nothing to share. The same function: check "P2I PRAD". +p2i_praone_break (simulation only, a broken version for it): for
// ways 0 and 1 a store never gives way.
logic praone_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_praone_break")) praone_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire [2:0] pra_open;
`Z486_KEEP_NODE wire [2:0] pra_yield;
assign pra_open  = {3{vipt_pra_ld[0] && spre_open && (prad_break_sim != 3'd3)}};
assign pra_yield = {3{vipt_pra_ld[1] && (prad_break_sim != 3'd2)}} & {1'b1, !praone_break_sim, 1'b1};
`Z486_KEEP_NODE wire pra_s0 = pra_probe(cpu_prio_pg, cpu_prio_st, vipt_pra_iss, pra_yield[0], spre_now, pra_open[0]);
`Z486_KEEP_NODE wire pra_s1 = pra_probe(cpu_prio_pg, cpu_prio_st, vipt_pra_iss, pra_yield[1], spre_now, pra_open[1]);
`Z486_KEEP_NODE wire pra_s2 = pra_probe(cpu_prio_pg, cpu_prio_st, vipt_pra_iss, pra_yield[2], spre_now, pra_open[2]);
wire                      pra_ea = vipt_pra_ea || (prad_break_sim == 3'd1);
wire [BRAM_ADDR_BITS-1:0] pra_m  = vipt_pra_sum[SET_MSB:BYTE_OFFSET_BITS];
wire [BRAM_ADDR_BITS-1:0] pra_o  = vipt_pra_oth[SET_MSB:BYTE_OFFSET_BITS];
`Z486_KEEP_NODE wire [BRAM_ADDR_BITS-1:0] pra_c = spre_now ? {spre_set, req_word_r} : {cpu_preread_set, cpu_preread_word};
`Z486_KEEP_NODE wire [BRAM_ADDR_BITS-1:0] pra_a0 = pra_s0 ? (({BRAM_ADDR_BITS{pra_ea}} & pra_m) | pra_o) : pra_c;
`Z486_KEEP_NODE wire [BRAM_ADDR_BITS-1:0] pra_a1 = pra_s1 ? (({BRAM_ADDR_BITS{pra_ea}} & pra_m) | pra_o) : pra_c;
`Z486_KEEP_NODE wire [BRAM_ADDR_BITS-1:0] pra_a2 = pra_s2 ? (({BRAM_ADDR_BITS{pra_ea}} & pra_m) | pra_o) : pra_c;
wire [SET_BITS-1:0] pra_set = pra_a0[BRAM_ADDR_BITS-1:WORD_OFFSET_BITS];
// synthesis translate_off
longint p2i_pra_n [0:4] = '{default: 0};
always @(posedge clk) if (!reset) begin
    if ((pra_a0 !== preread_bram_addr) || (pra_a1 !== preread_bram_addr) || (pra_a2 !== preread_bram_addr) || ({pra_s2, pra_s1, pra_s0} !== {3{preread_probe}}))
        $fatal(1, "P2I PRAD MISMATCH: the memories read %03x %03x %03x (a probe's %b), before %03x (%b), state %0d, issue %b (%b), store %b, paging unit %b", pra_a0, pra_a1,
               pra_a2, {pra_s2, pra_s1, pra_s0}, preread_bram_addr, preread_probe, state, vipt_pra_iss, vipt_pra_ld, cpu_prio_st, cpu_prio_pg);
    if (vipt_probe_fire && vipt_pra_ea)                      p2i_pra_n[0] <= p2i_pra_n[0] + 1;
    if (vipt_probe_fire && !vipt_pra_ea)                     p2i_pra_n[1] <= p2i_pra_n[1] + 1;
    if (vipt_probe_fire && cpu_prio_st)                      p2i_pra_n[2] <= p2i_pra_n[2] + 1;
    if (vipt_probe_fire && spre_open)                        p2i_pra_n[3] <= p2i_pra_n[3] + 1;
    if (!preread_probe && (accept_cpu || spre_now))          p2i_pra_n[4] <= p2i_pra_n[4] + 1;
end
final $display("[l1_cache] prad coverage: probes at the adder's sum %0d, at another address %0d, beside a store that gave way %0d, in S_SPRE %0d; reads of a request %0d",
               p2i_pra_n[0], p2i_pra_n[1], p2i_pra_n[2], p2i_pra_n[3], p2i_pra_n[4]);
// synthesis translate_on
// A store that hits patches the line even while the cache is disabled, so the
// cache stays coherent and can be re-enabled without a flush.
wire data_store_write = (state == S_LOOKUP) && req_valid_r && req_write_r &&
                        !req_protect_write_r && lookup_hit && !((sqnofw_break_sim == 2'd1) && !storeq_empty);
wire data_fill_write = (state == S_FILL) &&
                       (mem_resp_valid || wide_fill_install);
// P2i Lab (dwsel, space only, 2026-12-23): the way, the address and the dword that are written: the fill's in S_FILL, a store's otherwise. A fill writes only in
// S_FILL and a store only in S_LOOKUP; whether the store hits says if it writes (data_store_write), no longer what. The registers that a racing probe
// looks at take the same three. Check "P2I DWSEL": the former selects, in every clock in which the RAMs are written. +p2i_dwsel_break=1 (simulation only, a
// broken version for it): a fill writes the way that the last request hit.
logic dwsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dwsel_break")) dwsel_break_sim = 1'b1;
// synthesis translate_on
wire [1:0] data_write_way = ((state == S_FILL) && !dwsel_break_sim) ? fill_way : lookup_way;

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
    wire [WORD_OFFSET_BITS-1:0] fs_order = xord ? fs_no ^ fill_first_word : fs_no - fill_first_word;     // (xord)
    assign fs_out[fs_k] = fill_probe_open &&
                          !(fillhit && ((fs_order < fill_words_in) ||
                                        ((fs_no == fill_count) && (mem_resp_valid || wide_fill_install) && !fillsel_break_sim) ||
                                        (fillhit_break_sim == 4'd1)));
end
endgenerate
// synthesis translate_off
wire fs_sel = fs_out[vipt_probe_word];                           // (fpmask: the checks' alone)
longint p2i_fillsel_n = 0;
always @(posedge clk) if (!reset && vipt_probe_fire) begin
    if (fs_sel !== (fill_probe_open && !fill_word_here))
        $fatal(1, "P2I FILLSEL MISMATCH: dword %0d of the line being filled (first %0d, next %0d, a dword comes %b): missing %b, before %b",
               vipt_probe_word, fill_first_word, fill_count, mem_resp_valid || wide_fill_install, fs_sel, fill_probe_open && !fill_word_here);
    if (fill_probe_open && (vipt_probe_set == fill_set)) p2i_fillsel_n <= p2i_fillsel_n + 1;
end
final $display("[l1_cache] fillsel coverage: probes in the set of a line being filled %0d", p2i_fillsel_n);
// synthesis translate_on
// P2i Lab (fpmask, timing only, 2026-12-23): WHAT A PROBE DURING A FILL MUST NOT HIT. Whether the probe reads the set of the line being filled, and a
// dword of it that has not come, was compared behind the address adder, in front of two registers that only a probe loads: up to five gates behind
// the sum, and the issue in their enable. Now the set is compared bit by bit in front of registers that every clock loads, beside the dword's number,
// the dwords that are missing and the fill's way; they are joined behind the clock, while the tags come out of their memories. Behind a clock
// without a probe of its own (one that shares a store's read) the last probe's answer stands, as before. Check "P2I FPMASK": the former two registers,
// in every clock. +p2i_fpmask_break=N (simulation only, broken versions for it): 1, the set's highest bit is not compared; 2, nothing stands behind a
// clock without a probe; 3, the missing dwords are those of a clock later.
logic [1:0] fpmask_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fpmask_break=%d", fpmask_break_sim)) fpmask_break_sim = 2'd0;
// synthesis translate_on
reg  [SET_BITS-1:0]         fpm_eq_r   = {SET_BITS{1'b0}};           // the bits of the probed set that are the filled one's
reg  [WORD_OFFSET_BITS-1:0] fpm_word_r = {WORD_OFFSET_BITS{1'b0}};
reg  [FS_WORDS-1:0]         fpm_out_r  = {FS_WORDS{1'b0}};           // the dwords that were not there
reg  [3:0]                  fpm_way_r  = 4'h0;
reg                         fpm_open_r = 1'b0;
reg                         fpm_any_r  = 1'b0;
reg  [3:0]                  fpm_mask_h = 4'h0;                       // the last probe's answers
reg                         fpm_in_h   = 1'b0;
always_ff @(posedge clk) begin
    fpm_eq_r   <= ~(vipt_probe_set ^ fill_set) | {(fpmask_break_sim == 2'd1), {(SET_BITS-1){1'b0}}};
    fpm_word_r <= vipt_probe_word;
    fpm_out_r  <= fs_out;
    fpm_way_r  <= 4'h1 << fill_way;
    // (fillhit: a probe of another set read nothing that this fill changes: its miss may start its
    // own fill if this one ends in the next cycle; in the fill's set its PLRU would be stale)
    // (sthold: behind a held store no miss starts a fill: it is tried again)
    fpm_open_r <= fill_probe_open;
    fpm_any_r  <= fill_probe_open && (!fillhit || fill_held);
    fpm_mask_h <= (reset || (fpmask_break_sim == 2'd2)) ? 4'h0 : fill_probe_mask;
    fpm_in_h   <= (reset || (fpmask_break_sim == 2'd2)) ? 1'b0 : probe_in_fill;
end
// (the set's four lower bits, and the others; by masks, so that it is right for fewer than 5 set bits too: tests/tb_l1_cache.sv has 3)
`Z486_KEEP_NODE wire fpm_s0 = &(fpm_eq_r |  ({SET_BITS{1'b1}} << 4));
`Z486_KEEP_NODE wire fpm_s1 = &(fpm_eq_r | ~({SET_BITS{1'b1}} << 4));
`Z486_KEEP_NODE wire fpm_ms = (fpmask_break_sim == 2'd3) ? fs_out[fpm_word_r] : fpm_out_r[fpm_word_r];
assign fill_probe_mask = probe_resolving_r ? ({4{fpm_s0 && fpm_s1 && fpm_ms}} & fpm_way_r) : fpm_mask_h;
assign probe_in_fill   = probe_resolving_r ? (fpm_any_r || (fpm_open_r && fpm_s0 && fpm_s1)) : fpm_in_h;
// synthesis translate_off
reg  [3:0] p2i_fpm_mask;
reg        p2i_fpm_in;
longint    p2i_fpm_n [0:3] = '{default: 0};
always @(posedge clk)
    if (reset) begin
        p2i_fpm_mask <= 4'h0;
        p2i_fpm_in <= 1'b0;
    end else begin
        if (vipt_probe_fire) begin
            p2i_fpm_mask <= (fs_sel && (vipt_probe_set == fill_set)) ? (4'h1 << fill_way) : 4'h0;
            p2i_fpm_in <= fill_probe_open && (!fillhit || (vipt_probe_set == fill_set) || fill_held);
        end
        if ({fill_probe_mask, probe_in_fill} !== {p2i_fpm_mask, p2i_fpm_in})
            $fatal(1, "P2I FPMASK MISMATCH: a probe during a fill must not hit way %b (in a fill %b), before %b (%b); a probe's clock %b, state %0d",
                   fill_probe_mask, probe_in_fill, p2i_fpm_mask, p2i_fpm_in, probe_resolving_r, state);
        if (probe_resolving_r && (fill_probe_mask != 4'h0))                         p2i_fpm_n[0] <= p2i_fpm_n[0] + 1;
        if (probe_resolving_r && fpm_open_r && fpm_s0 && fpm_s1 && !fpm_ms)         p2i_fpm_n[1] <= p2i_fpm_n[1] + 1;
        if (probe_resolving_r && fpm_open_r && !(fpm_s0 && fpm_s1))                 p2i_fpm_n[2] <= p2i_fpm_n[2] + 1;
        if (!probe_resolving_r && vipt_resolve_valid && probe_in_fill)              p2i_fpm_n[3] <= p2i_fpm_n[3] + 1;
    end
final $display("[l1_cache] fpmask coverage: probes of a filled line's missing dword %0d, of one that is there %0d, of another set %0d; answers that stood behind a clock without a probe %0d",
               p2i_fpm_n[0], p2i_fpm_n[1], p2i_fpm_n[2], p2i_fpm_n[3]);
// synthesis translate_on

always_ff @(posedge clk)
    probe_resolving_r <= !reset && vipt_probe_fire;

wire [BRAM_ADDR_BITS-1:0] data_write_addr = (state == S_FILL) ? {fill_set, fill_count} : req_bram_addr;          // (dwsel)
// (lwsel, dwsel) a store's dword: the bytes that stand in registers (its own; for the others a racing store's), and the line's where neither has one.
`Z486_KEEP_NODE wire [31:0] sw_e = merge32(patch_fwd_data_r & {32{lw_pf}}, req_din_r, req_be_r);
`Z486_KEEP_NODE wire  [3:0] sw_k = ~req_be_r & {4{!lw_pf}};
wire [31:0] data_write_value = (state == S_FILL) ? fill_word_data : (sw_e | (be_mask(sw_k) & (lw_01 | lw_23)));          // (six inputs a bit: one gate)

// synthesis translate_off
int p2i_peq_n = 0;
logic p2i_peq_on = 1'b0;                    // (a reset has been seen)
always @(posedge clk) if (!reset) begin
    if ((patch_fwd_oh_r !== ({4{patch_fwd_valid_r}} & (4'b0001 << patch_fwd_way_r))) && p2i_peq_on) $fatal(1, "P2I PEQ MISMATCH: the way of a racing store %b, its number %0d (%b)", patch_fwd_oh_r,
        patch_fwd_way_r, patch_fwd_valid_r);
    p2i_peq_on <= 1'b1;
    if (vw_pf && vipt_resolve_hit) p2i_peq_n <= p2i_peq_n + 1;
end
final $display("[l1_cache] peq coverage: hits of a direct load that took the dword of a racing store %0d", p2i_peq_n);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (reset)
        patch_fwd_valid_r <= 1'b0;
    else
        patch_fwd_valid_r <= data_store_write ||
                             (fillhit && data_fill_write && (fillhit_break_sim != 4'd2));
    patch_fwd_way_r <= data_write_way;                              // P2i Lab (fillhit, dwsel)
    patch_fwd_oh_r  <= {4{!reset && (data_store_write || (fillhit && data_fill_write && (fillhit_break_sim != 4'd2)) || peq_break_sim)}} & (4'b0001 << data_write_way);      // P2i Lab (peq)
    patch_fwd_addr_r <= data_write_addr;
    patch_fwd_data_r <= data_write_value;
end
// synthesis translate_off
wire [31:0] p2i_dws_val = data_store_write ? merge32(p2i_lws_old, req_din_r, req_be_r) :
                          wide_fill_install ? p2i_sq_line[{fill_count, 5'b0} +: 32] : sqf_ref_fill;
always @(posedge clk)
    if (!reset && (data_store_write || data_fill_write) &&
        ({data_write_way, data_write_addr, data_write_value} !==
         {data_store_write ? lookup_way : fill_way, data_store_write ? req_bram_addr : {fill_set, fill_count}, p2i_dws_val}))
        $fatal(1, "P2I DWSEL MISMATCH: way %0d dword %03x value %08x, before %0d %03x %08x (a store %b, state %0d)", data_write_way, data_write_addr,
               data_write_value, data_store_write ? lookup_way : fill_way, data_store_write ? req_bram_addr : {fill_set, fill_count}, p2i_dws_val,
               data_store_write, state);
// synthesis translate_on

// synthesis translate_off
// A valid demand request always owns the preread, so a pipelined store never
// shares the RAM read port with a VIPT probe.
always @(posedge clk)
    if (!reset && lookup_wr_accept && !cpu_preread_priority && !cpu_store_yield)
        $fatal(1, "L1 pipelined store accepted without preread priority");
// P2i Lab (spre): S_SPRE accepts no request, and a yielding store never coincides with a probe
// that is not let through (cache_unit lowers only the store's own priority: a paging request still
// holds it and the store then prereads as before). spre2: a probe fires in its first cycle only; spopen: in the later ones too (spre_open).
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
// P2i Lab (initset, space only, 2026-12-23): the reset's walk through the sets counts in the snoop's own register, which the reset clears and which nothing else
// needs then: the walk clears every set, and in the clock behind it, where a DMA write of its last clock may still ask for a clear, every
// set is empty: no line has been filled yet. Check "P2I INITSET": the former two registers, in every clear but that one, and the walk's length.
// +p2i_initset_break=N (simulation only, broken versions for it): 1, a DMA write during the walk takes the register; 2, the walk ends one set early.
logic [1:0] initset_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_initset_break=%d", initset_break_sim)) initset_break_sim = 2'd0;
reg [SET_BITS-1:0] p2i_ini_ref, p2i_snp_ref;
logic              p2i_ini_was = 1'b0, p2i_ini_on = 1'b0;
always @(posedge clk) begin
    p2i_ini_was <= reset || (state == S_RESET_INIT);
    if (reset) begin
        p2i_ini_on <= 1'b1;
        p2i_ini_ref <= '0;
        p2i_snp_ref <= '0;
    end else begin
        if (snoop_valid) p2i_snp_ref <= snoop_set;
        else if (nl_clr_r && !nl_late_sim) p2i_snp_ref <= fill_set;                                  // (nlm)
        if (state == S_RESET_INIT) p2i_ini_ref <= p2i_ini_ref + 1'b1;
        if (p2i_ini_on && ((state == S_RESET_INIT) ? (snoop_set_r !== p2i_ini_ref) : (snoop_valid_r && !p2i_ini_was && (snoop_set_r !== p2i_snp_ref))))
            $fatal(1, "P2I INITSET MISMATCH: set %02x is cleared, before %02x (state %0d)", snoop_set_r,
                   (state == S_RESET_INIT) ? p2i_ini_ref : p2i_snp_ref, state);
        if (p2i_ini_on && p2i_ini_was && (state != S_RESET_INIT) && (p2i_ini_ref !== '0))
            $fatal(1, "P2I INITSET MISMATCH: the reset's walk ended before set %02x", p2i_ini_ref);
    end
end
// synthesis translate_on
wire [SET_BITS-1:0] tag_clear_set = snoop_set_r;
wire tag_fill_keep = !fill_snooped_r && (!nl_clr_r || (nlm_break_sim == 3'd4));                // P2i Lab (nlm)
wire [TAG_RAM_BITS-1:0] tag_fill_entry =
    {{(TAG_RAM_BITS-TAG_BITS-1){1'b0}}, tag_fill_keep, fill_tag};    // P2i Lab (dmafill)
// P2i Lab (tagclr, space only, 2026-12-23): a clear writes the valid bit alone: the other bits take the fill's tag, as in the fill's own write, and nobody looks
// at them: every compare asks for its valid bit (lookup_hit_vec, vipt_hit_vec_a and _b). The gates that made them 0 go, one a bit in each way.
// Check "P2I TAGCLR": in every clock in which a way's tag is written, its word and its set against the former ones (a clear's set from the former two
// registers, see initset). +p2i_tagclr_break=N (simulation only, broken versions for it): 1, a DMA write's clear leaves way 0 valid; 2, in the clock
// of a fill's own tag write the clear of the other ways goes to the fill's set.
logic [1:0] tagclr_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_tagclr_break=%d", tagclr_break_sim)) tagclr_break_sim = 2'd0;
// synthesis translate_on
wire tag_fill_way0 = tag_fill_write && (fill_way == 2'd0);
wire tag_fill_way1 = tag_fill_write && (fill_way == 2'd1);
wire tag_fill_way2 = tag_fill_write && (fill_way == 2'd2);
wire tag_fill_way3 = tag_fill_write && (fill_way == 2'd3);
wire [TAG_RAM_BITS-1:0] tag_wd0 = {{(TAG_RAM_BITS-TAG_BITS-1){1'b0}},                                                                 // (tagclr)
                                   (tag_fill_way0 && tag_fill_keep) || ((tagclr_break_sim == 2'd1) && !tag_fill_way0 && snoop_valid_r), fill_tag};
wire [TAG_RAM_BITS-1:0] tag_wd1 = {{(TAG_RAM_BITS-TAG_BITS-1){1'b0}}, tag_fill_way1 && tag_fill_keep, fill_tag};
wire [TAG_RAM_BITS-1:0] tag_wd2 = {{(TAG_RAM_BITS-TAG_BITS-1){1'b0}}, tag_fill_way2 && tag_fill_keep, fill_tag};
wire [TAG_RAM_BITS-1:0] tag_wd3 = {{(TAG_RAM_BITS-TAG_BITS-1){1'b0}}, tag_fill_way3 && tag_fill_keep, fill_tag};
wire                tgc_to_fill = tag_fill_write && (tagclr_break_sim == 2'd2);                                                        // (0 but in a broken version)
wire [SET_BITS-1:0] tag_wa0 = (tag_fill_way0 || tgc_to_fill) ? fill_set : tag_clear_set;
wire [SET_BITS-1:0] tag_wa1 = (tag_fill_way1 || tgc_to_fill) ? fill_set : tag_clear_set;
wire [SET_BITS-1:0] tag_wa2 = (tag_fill_way2 || tgc_to_fill) ? fill_set : tag_clear_set;
wire [SET_BITS-1:0] tag_wa3 = (tag_fill_way3 || tgc_to_fill) ? fill_set : tag_clear_set;
// synthesis translate_off
// The set of a clear by the former two registers (p2i_ini_ref, p2i_snp_ref: initset). In the clock behind the reset's walk (p2i_tgc_aft) a DMA write of the
// walk's last clock may have named another set than the one that is cleared now: that set must have no line then.
wire           [SET_BITS-1:0] p2i_tgc_set = (state == S_RESET_INIT) ? p2i_ini_ref : p2i_snp_ref;
wire                          p2i_tgc_aft = p2i_ini_was && (state != S_RESET_INIT);
wire                    [3:0] p2i_tgc_fw  = {tag_fill_way3, tag_fill_way2, tag_fill_way1, tag_fill_way0};
wire [3:0] [TAG_RAM_BITS-1:0] p2i_tgc_wd  = {tag_wd3, tag_wd2, tag_wd1, tag_wd0};
wire [3:0]     [SET_BITS-1:0] p2i_tgc_wa  = {tag_wa3, tag_wa2, tag_wa1, tag_wa0};
longint p2i_tgc_n [0:1] = '{default: 0};
always @(posedge clk) if (!reset) begin
    for (int w = 0; w < 4; w++)
        if (tag_clear_all || p2i_tgc_fw[w]) begin
            automatic logic [TAG_RAM_BITS-1:0] w_old = p2i_tgc_fw[w] ? tag_fill_entry : '0;
            automatic logic     [SET_BITS-1:0] a_old = p2i_tgc_fw[w] ? fill_set : p2i_tgc_set;
            if ((p2i_tgc_wd[w][TAG_VALID_BIT] !== w_old[TAG_VALID_BIT]) || (w_old[TAG_VALID_BIT] && (p2i_tgc_wd[w] !== w_old)))
                $fatal(1, "P2I TAGCLR MISMATCH: way %0d is written %h, before %h (a fill's %b way %0d, a clear %b)", w, p2i_tgc_wd[w], w_old, tag_fill_write, fill_way,
                       tag_clear_all);
            if (p2i_ini_on && (p2i_tgc_wa[w] !== a_old) && !(p2i_tgc_aft && !p2i_tgc_fw[w]))
                $fatal(1, "P2I TAGCLR MISMATCH: way %0d is written in set %h, before %h (a fill's %b way %0d set %h, a clear %b, state %0d)", w, p2i_tgc_wa[w], a_old,
                       tag_fill_write, fill_way, fill_set, tag_clear_all, state);
        end
    if (p2i_ini_on && p2i_tgc_aft && snoop_valid_r && (tag_way0[p2i_tgc_set][TAG_VALID_BIT] || tag_way1[p2i_tgc_set][TAG_VALID_BIT] ||
                                                       tag_way2[p2i_tgc_set][TAG_VALID_BIT] || tag_way3[p2i_tgc_set][TAG_VALID_BIT]))
        $fatal(1, "P2I TAGCLR MISMATCH: set %h, of a DMA write in the last clock of the reset's walk, has a line", p2i_tgc_set);
    if (snoop_valid_r) p2i_tgc_n[0] <= p2i_tgc_n[0] + 1;
    if (snoop_valid_r && tag_fill_write) p2i_tgc_n[1] <= p2i_tgc_n[1] + 1;
end
final $display("[l1_cache] tagclr coverage: sets cleared by a DMA write %0d, beside a fill's own tag %0d", p2i_tgc_n[0], p2i_tgc_n[1]);
// synthesis translate_on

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
// P2i Lab (plru, the Fast core only, 2026-12-23): A DIRECT LOAD'S HIT COUNTS FOR THE REPLACEMENT. The bits that choose the way to be replaced knew
// of requests and of fills only: a line that only direct loads read, most of what a program reads, was the next one to go like a line that nobody
// had used for long. The hit's two vectors, its set and the set's bits are registered in its resolve clock (plq_*) and written a clock later, or
// as soon as the state machine leaves the write port (plru_sm). One place: a hit that comes while another waits is not counted, and two hits one
// behind the other in a set may lose one: only the choice of a way depends on these bits, never what is read. All writes of plru_set stand here
// now; the state chooses the address, and nothing late. Check "P2I PLRU" (below): the former statements and a queue of their own.
// +p2i_plru_off (simulation): as before. +p2i_plru_break=N (simulation only, broken versions for the check): 1, every hit counts
// for way 0; 2, the set of the clock's own read; 3, a waiting hit takes a fill's write; 4, a waiting hit is lost to the next one.
`ifdef P2I_CORE_FAST
localparam PLQ = 1;
`else
localparam PLQ = 0;
`endif
logic       plru_off_sim = 1'b0;
logic [2:0] plru_break_sim = 3'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_plru_off")) plru_off_sim = 1'b1;
    if (!$value$plusargs("p2i_plru_break=%d", plru_break_sim)) plru_break_sim = 3'd0;
end
// synthesis translate_on
reg                 plq_v_r = 1'b0;
reg  [3:0]          plq_hb_r;
reg  [SET_BITS-1:0] plq_set_r;
reg  [2:0]          plq_old_r;
wire       plru_ini = (state == S_RESET_INIT);
wire       plru_lkp = (state == S_LOOKUP);
wire       plru_fil = (state == S_FILL) && fill_last_word && !((plru_break_sim == 3'd3) && plq_v_r);
wire       plru_sm  = plru_ini || plru_lkp || plru_fil;
wire [3:0] plq_hv   = (plru_break_sim == 3'd1) ? {3'd0, |plq_hb_r} : plq_hb_r;                     // (pgsel)
always_ff @(posedge clk)
    if (reset)
        plq_v_r <= 1'b0;
    else if (PLQ && (!plq_v_r || !plru_sm || (plru_break_sim == 3'd4))) begin
        plq_v_r   <= vipt_resolve_valid && !plru_off_sim;
        plq_hb_r  <= vipt_hit_vec_b;
        plq_set_r <= (plru_break_sim == 3'd2) ? preread_set : vipt_resolve_phys_b[SET_MSB:SET_LSB];       // (tlbsel: the page offset is B's)
        plq_old_r <= rd_plru_r;
    end
wire                plru_we = plru_ini || (plru_lkp ? (lookup_hit && !req_protect_write_r && !req_uncacheable_r) :
                                           plru_fil ? (wide_fill_install || (mem_resp_valid && !mem_line_resp_valid)) : (plq_v_r && (|plq_hv)));
wire [SET_BITS-1:0] plru_wa = plru_ini ? snoop_set_r : plru_lkp ? req_set_r : plru_fil ? fill_set : plq_set_r;
wire [2:0]          plru_wd = plru_ini ? 3'b000 : plru_update(plru_lkp ? rd_plru_r  : plru_fil ? fill_plru_r : plq_old_r,
                                                              plru_lkp ? lookup_way : plru_fil ? fill_way    : way_encode(plq_hv));
// synthesis translate_off
reg  [2:0]  p2i_plr_ref [0:NUM_SETS-1];                   // the former statements' array, and the hits' place; written with "=" behind its only read (Verilator)
reg  [2:0]  p2i_plr_rd;
logic       p2i_plr_on = 1'b0, p2i_plr_q = 1'b0;          // (a state just restored: the array is copied in its first clock, and no hit waits)
reg         p2i_plr_h;
reg  [7:0]  p2i_plr_set;
reg  [1:0]  p2i_plr_way;
reg  [2:0]  p2i_plr_old;
logic       p2i_plr_w;                                    // the state machine has the port in this clock
longint     p2i_plr_n [0:3];
initial for (int i = 0; i < 4; i++) p2i_plr_n[i] = 0;
always @(posedge clk) begin
    p2i_plr_on <= 1'b1;
    p2i_plr_rd <= p2i_plr_on ? p2i_plr_ref[preread_set] : plru_set[preread_set];
    p2i_plr_w = (state == S_RESET_INIT) || (state == S_LOOKUP) || ((state == S_FILL) && fill_last_word);
    if (!p2i_plr_on || reset) begin
        if (!p2i_plr_on) for (int i = 0; i < NUM_SETS; i++) p2i_plr_ref[i] = plru_set[i];
        if (plru_we) p2i_plr_ref[plru_wa] = plru_wd;     // (in a reset: the walk behind it clears every set)
    end else begin
        if (rd_plru_r !== p2i_plr_rd)
            $fatal(1, "P2I PLRU MISMATCH: a set's bits read as %b, before %b (state %0d)", rd_plru_r, p2i_plr_rd, state);
        case (state)
            S_RESET_INIT: p2i_plr_ref[snoop_set_r] = 3'b000;
            S_LOOKUP: if (!req_protect_write_r && !req_uncacheable_r && lookup_hit) p2i_plr_ref[req_set_r] = plru_update(rd_plru_r, lookup_way);
            S_FILL: if (fill_last_word && (wide_fill_install || (!mem_line_resp_valid && mem_resp_valid)))
                        p2i_plr_ref[fill_set] = plru_update(fill_plru_r, fill_way);
            default: ;
        endcase
        if (p2i_plr_q && p2i_plr_h && !p2i_plr_w) begin
            p2i_plr_ref[p2i_plr_set] = plru_update(p2i_plr_old, p2i_plr_way);
            p2i_plr_n[0] <= p2i_plr_n[0] + 1;
            if (p2i_plr_n[0][19:0] == 20'hFFFFF) $display("[l1_cache] plru coverage: %0d hits counted, %0d waited", p2i_plr_n[0] + 1, p2i_plr_n[1]);
        end
    end
    if (reset) p2i_plr_q <= 1'b0;
    else if (!p2i_plr_q || !p2i_plr_w) begin
        p2i_plr_q   <= PLQ && !plru_off_sim && vipt_resolve_valid;
        p2i_plr_h   <= |vipt_hit_vec;
        p2i_plr_set <= 8'(vipt_resolve_phys_addr[SET_MSB:SET_LSB]);
        p2i_plr_way <= vipt_hit_way;
        p2i_plr_old <= rd_plru_r;
    end else begin
        if (p2i_plr_h) p2i_plr_n[1] <= p2i_plr_n[1] + 1;
        if (vipt_resolve_valid && (|vipt_hit_vec)) p2i_plr_n[2] <= p2i_plr_n[2] + 1;
    end
    if (!reset && vipt_resolve_valid && (|vipt_hit_vec) && !vipt_sel_a) p2i_plr_n[3] <= p2i_plr_n[3] + 1;
end
final if (p2i_plr_n[0] != 0) $display("[l1_cache] plru coverage: hits of direct loads counted %0d, clocks one waited %0d, not counted behind a waiting one %0d, by the second address %0d",
                                      p2i_plr_n[0], p2i_plr_n[1], p2i_plr_n[2], p2i_plr_n[3]);
// synthesis translate_on
always_ff @(posedge clk) begin
    // (probesel: read at every clock)
    rd_tag_entry0_r <= tag_way0[pra_set];                  // (prad)
    rd_tag_entry1_r <= tag_way1[pra_set];
    rd_tag_entry2_r <= tag_way2[pra_set];
    rd_tag_entry3_r <= tag_way3[pra_set];
    rd_data0_r <= data_way0[pra_a1];
    rd_data1_r <= data_way1[pra_a1];
    rd_data2_r <= data_way2[pra_a2];
    rd_data3_r <= data_way3[pra_a2];
    rd_plru_r <= plru_set[pra_set];
    if (plru_we)
        plru_set[plru_wa] <= plru_wd;                      // P2i Lab (plru)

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
        tag_way0[tag_wa0] <= tag_wd0;
    if (tag_clear_all || tag_fill_way1)
        tag_way1[tag_wa1] <= tag_wd1;
    if (tag_clear_all || tag_fill_way2)
        tag_way2[tag_wa2] <= tag_wd2;
    if (tag_clear_all || tag_fill_way3)
        tag_way3[tag_wa3] <= tag_wd3;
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
        fill_set <= miss_addr[SET_MSB:SET_LSB];                          // (lnsrc: in S_IDLE and in a fill's last clock the probe's)
    fill_tag <= miss_addr[TAG_MSB:TAG_LSB];
    if (fillown_break_sim != 2'd2) fill_hi_r <= miss_addr[31:PHYS_ADDR_BITS];                    // (fillown)
    fill_way <= plru_victim(rd_plru_r);
    fill_plru_r <= rd_plru_r;
    fill_count <= LINE_WRAP ? miss_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS]
                            : {WORD_OFFSET_BITS{1'b0}};
    fill_target_word <= miss_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];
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
        req_valid_r <= 1'b0;
        ready_r <= 1'b0;
        resp_valid_r <= 1'b0;
        dout_r <= 32'h0;
        mem_valid_r <= 1'b0;
        mem_write_r <= 1'b0;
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
        snoop_valid_r <= snoop_valid || (nl_clr_r && !nl_late_sim);       // (nlm)
        if (snoop_valid)
            snoop_set_r <= snoop_set;
        else if (nl_clr_r && !nl_late_sim)
            snoop_set_r <= fill_set;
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
            mem_write_r <= 1'b0;                           // (the address: memadr, below)
            mem_be_r <= 4'hF;
            mem_burstcount_r <= 8'd4;
        end

        // FSM-independent store-queue drain launch (see drain_issue_now).
        if (drain_issue_now) begin
            mem_valid_r <= 1'b1;
            mem_write_r <= 1'b1;
            // A same-cycle merge into this very entry (drain_merge_now) must
            // reach memory: latch the merged data/be, matching what the
            // storeq entry itself is updated to this cycle.
            mem_din_r <= sq_ddin;                          // P2i Lab (sqram; the address: memadr, below)
            mem_be_r <= sq_dbe;
            mem_burstcount_r <= 8'd1;
            storeq_draining <= 1'b1;
        end

        case (state)
            S_RESET_INIT: begin
                if (snoop_set_r == ((initset_break_sim == 2'd2) ? LAST_SET - 1'b1 : LAST_SET)) begin          // (plru_set: plru_we, above)
                    state <= S_IDLE;
                    ready_r <= ready_when_idle;
                end
                if (!((initset_break_sim == 2'd1) && snoop_valid))
                    snoop_set_r <= snoop_set_r + 1'b1;     // P2i Lab (initset)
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
                fill_set <= miss_addr[SET_MSB:SET_LSB];            // (lnsrc: in S_LOOKUP the request's)
                fill_tag <= miss_addr[TAG_MSB:TAG_LSB];
                fill_hi_r <= miss_addr[31:PHYS_ADDR_BITS];         // (fillown)
                fill_way <= plru_victim(rd_plru_r);
                fill_plru_r <= rd_plru_r;
                fill_count <= LINE_WRAP ? miss_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS] : {WORD_OFFSET_BITS{1'b0}};
                fill_target_word <= miss_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];

                if (req_protect_write_r) begin
                    state <= S_IDLE;
                    ready_r <= ready_when_idle;
                end else if (req_write_r) begin
                    // Store-queue enqueue, moved here from the accept cycle so
                    // its enables come from registered request state instead of
                    // the TLB-gated accept.  All inputs are req_*_r registers.
                    // P2i Lab: the older slots of this dword lose the store's bytes (the
                    // merged or new slot below, written last, takes them).
                    // P2i Lab (sqown, space only, 2026-12-23): each entry from its own bits: the store's entry (sq_wa) takes the store's bytes, beside its own if
                    // it is merged into; it was read by a select of eight for that. The same statements as before: check "P2I SQOWN".
                    for (integer i = 0; i < STOREQ_DEPTH; i = i + 1)
                        if (sq_wa == i[STOREQ_IDX_BITS-1:0])
                            storeq_own_be_r[i] <= (storeq_own_be_r[i] & {4{storeq_merge_lookup}}) | req_be_r;
                        else if (sqf_m[i] && !sqown_break_sim)
                            storeq_own_be_r[i] <= storeq_own_be_r[i] & ~req_be_r;
                    // Same-DWORD coalescing: a store of the newest entry's dword goes into that entry (sqram).
                    if (!storeq_merge_lookup) begin
                        storeq_addr[storeq_head] <= req_addr_r[31:2];
                        storeq_valid[storeq_head] <= 1'b1;
                        storeq_head <= storeq_next_idx(storeq_head);
                    end
                    storeq_count <= storeq_count_wr_next;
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
                        mem_din_r <= 32'h0;
                        mem_be_r <= req_be_r;
                        mem_burstcount_r <= 8'd1;
                        state <= S_BYPASS_WAIT;
                    end
                end else if (lookup_hit) begin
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
                    mem_din_r <= 32'h0;
                    mem_be_r <= 4'hF;
                    mem_burstcount_r <= 8'd4;
                    fill_requested <= 1'b1;
                end

                if (wide_fill_install) begin
                    if (fill_last_word) begin
                        wide_fill_install <= 1'b0;
                        state <= S_IDLE;
                        if (prbopen_break_sim != 2'd1) fprobe_r <= 1'b0;                  // (prbopen)
                        ready_r <= ready_when_idle;
                    end
                    fill_count <= fill_next(fill_count, fill_target_word[0], xord);          // (xord)
                end else if (mem_line_resp_valid) begin
                    wide_fill_line <= mem_line_dout;                                      // (sqram)
                    wide_fill_install <= 1'b1;
                    dout_r <= wide_target_data;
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
                        state <= fill_held ? S_SPRE : S_IDLE;                             // (sthold)
                        spre_def_r <= fill_held && (sthold_break_sim != 3'd5);
                        if (prbopen_break_sim != 2'd1) fprobe_r <= 1'b0;                  // (prbopen)
                        ready_r <= ready_when_idle && !fill_held;
                    end
                    fill_count <= fill_next(fill_count, fill_target_word[0], xord);          // (xord)
                end
                if (STHOLD && fill_wr_open_r) begin         // P2i Lab (sthold; the other request registers: req_adr_ce, req_capture)
                    req_tag_r <= cpu_tag;
                    req_set_r <= cpu_set;
                    req_word_r <= cpu_word;
                    if (cpu_valid && cpu_write)
                        req_valid_r <= 1'b1;
                end
                if (FILLNEXT && fill_ends_now && (payfree_break_sim != 2'd2))
                    probe_fill_line();                      // P2i Lab (payfree)
                if (FILLNEXT && vipt_fill_start_now)        // P2i Lab (fillnext): with the last dword
                    start_probe_fill();
                if (NLM && nl_ok_r && fill_ends_now) begin  // P2i Lab (nlm): the next line, for nobody yet (the address: miss_addr)
                    ready_r <= 1'b0;
                    fill_requested <= early_port;
                    if (early_port)
                        mem_valid_r <= 1'b1;
                    fill_target_returned <= (nlm_break_sim != 3'd3);
                    fprobe_r <= (nlm_break_sim != 3'd3);
                    wide_fill_install <= 1'b0;
                    fill_direct_r <= 1'b1;
                    spre_def_r <= 1'b0;
                    state <= S_FILL;
                end
            end

            S_BYPASS_WAIT: begin
                if (mem_resp_valid) begin
                    dout_r <= fill_word_data;              // P2i Lab (sqnofw)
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
            // spopen: the store stays as long as a probe fires (spre_def_r stays 0).
            S_SPRE: begin
                if (vipt_probe_fire_d2 && (spre_break_sim != 4'd5) &&           // (spred2)
                    !((spopen_break_sim == 3'd3) && (spopen_age_sim >= 1))) begin
                    spre_def_r <= !spopen_on;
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

// P2i Lab (nlm; above): the next line's set, whether the copy is in the line that is being filled, and whether the next one's fill begins with its last dword.
// All from registers but the request at the port, a clock ahead. (nl_v_r: not in a fill's first clock, where nl_set_r is still the former line's, and a probe
// that resolves was compared with the former one's set.)
always_ff @(posedge clk) begin
    nl_set_r  <= fill_set + 1'b1;
    nl_v_r    <= NLM && !reset && (state == S_FILL) && !fill_ends_now;
    nl_want_r <= NLM && !reset && (state == S_FILL) && !fill_ends_now &&
                 (nl_want_r || (nl_on && nl_v_r && probe_resolving_r && fpm_open_r && (&fpm_eq_r)));
    nl_ok_r   <= NLM && !nlm_off_sim && !fillnext_off_sim && !reset && (state == S_FILL) && !fill_ends_now && nl_v_r && nl_want_r && nl_on &&
                 fill_requested && ((|nl_set_r) || (nlm_break_sim == 3'd2)) && storeq_empty && !cpu_valid_nf && !fill_held && !nl_clr_r;
    nl_clr_r  <= NLM && !reset && ((nl_ok_r && fill_ends_now && (nlm_break_sim != 3'd1)) || (nl_clr_r && (snoop_valid || nl_late_sim)));
end
// synthesis translate_off
// "P2I NLM MISMATCH": a line begun ahead is its forerunner's next one in the same page, nobody gets an answer from it, no other way holds it once its tag is
// written, and no store and no other fill comes in its place. Coverage: lines begun ahead, lines that the copy read in while they came, lines in the cache that the
// clear took away (and how often it was the next line itself), clears that waited for a DMA write, lines not kept for that, and what kept a fill's end from it.
logic        p2i_nl_f = 1'b0, p2i_nl_t = 1'b0;   // the line being filled was begun ahead; its tag was written in the last clock
logic [31:4] p2i_nl_ref;
logic  [4:0] p2i_nl_cnt = 5'd0;
longint      p2i_nl_n [0:9] = '{default: 0};
wire  [3:0]  p2i_nl_wv = {tag_way3[fill_set][TAG_VALID_BIT], tag_way2[fill_set][TAG_VALID_BIT], tag_way1[fill_set][TAG_VALID_BIT], tag_way0[fill_set][TAG_VALID_BIT]};
wire  [3:0]  p2i_nl_wt = p2i_nl_wv & {tag_way3[fill_set][TAG_BITS-1:0] == fill_tag, tag_way2[fill_set][TAG_BITS-1:0] == fill_tag,
                                      tag_way1[fill_set][TAG_BITS-1:0] == fill_tag, tag_way0[fill_set][TAG_BITS-1:0] == fill_tag};
always @(posedge clk) begin
    if (reset) begin
        p2i_nl_f <= 1'b0;
        p2i_nl_t <= 1'b0;
        p2i_nl_cnt <= 5'd0;
        nl_late_sim <= 1'b0;
    end else begin
        if (nl_ok_r && fill_ends_now) begin
            p2i_nl_f <= 1'b1;
            p2i_nl_ref <= fill_line + 28'd1;
            p2i_nl_n[0] <= p2i_nl_n[0] + 1;
            if (nl_want_r && p2i_nl_f) p2i_nl_n[1] <= p2i_nl_n[1] + 1;
            if (vipt_fill_start_now || fill_held || !fill_target_returned || (&fill_line[11:4]))
                $fatal(1, "P2I NLM MISMATCH: behind line %07x0: another fill begins %b, a store waits %b, the line's target came %b", fill_line, vipt_fill_start_now, fill_held,
                       fill_target_returned);
        end else if ((state != S_FILL) || fill_ends_now) begin
            p2i_nl_f <= 1'b0;
            if (p2i_nl_f && nl_want_r) p2i_nl_n[1] <= p2i_nl_n[1] + 1;
        end
        // (the clear 24 clocks late: broken version 4 and the test of it)
        if (nl_ok_r && fill_ends_now && (p2i_nl_lt || (nlm_break_sim == 3'd4))) begin
            nl_late_sim <= 1'b1;
            p2i_nl_cnt <= 5'd24;
        end else if (p2i_nl_cnt != 5'd0) begin
            p2i_nl_cnt <= p2i_nl_cnt - 5'd1;
            if (p2i_nl_cnt == 5'd1) nl_late_sim <= 1'b0;
        end
        if (nl_ok_r && ((state != S_FILL) || !fill_requested))
            $fatal(1, "P2I NLM MISMATCH: the next line's address stands in state %0d (asked for this one %b)", state, fill_requested);
        if (p2i_nl_f && (state == S_FILL)) begin
            if (fill_line !== p2i_nl_ref)
                $fatal(1, "P2I NLM MISMATCH: line %07x0 is filled ahead, not %07x0", fill_line, p2i_nl_ref);
            if (vipt_fill_resp_valid || cpu_resp_valid)
                $fatal(1, "P2I NLM MISMATCH: an answer (%b %b) while line %07x0 comes ahead", vipt_fill_resp_valid, cpu_resp_valid, fill_line);
            if (tag_fill_write && !tag_fill_keep) p2i_nl_n[5] <= p2i_nl_n[5] + 1;
        end
        p2i_nl_t <= p2i_nl_f && (state == S_FILL) && tag_fill_write && tag_fill_keep;
        if (p2i_nl_t && (p2i_nl_wt != (4'h1 << fill_way)))
            $fatal(1, "P2I NLM MISMATCH: line %07x0, filled ahead into way %0d, is in the ways %b of set %02x (lines there: %b)", fill_line, fill_way, p2i_nl_wt, fill_set, p2i_nl_wv);
        if (nl_clr_r && !snoop_valid && !nl_late_sim) begin
            p2i_nl_n[2] <= p2i_nl_n[2] + $countones(p2i_nl_wv);
            if (|p2i_nl_wt) p2i_nl_n[3] <= p2i_nl_n[3] + 1;
        end
        if (nl_clr_r && (snoop_valid || nl_late_sim)) p2i_nl_n[4] <= p2i_nl_n[4] + 1;
        if (fill_ends_now && nl_on && !nl_ok_r)
            p2i_nl_n[!nl_want_r ? 6 : !(|nl_set_r) ? 7 : !storeq_empty ? 8 : 9] <= p2i_nl_n[!nl_want_r ? 6 : !(|nl_set_r) ? 7 : !storeq_empty ? 8 : 9] + 1;
    end
end
final if (p2i_nl_n[0] != 0)
    $display("[l1_cache] nlm coverage: lines begun ahead %0d, read by the copy while they came %0d; lines that the clears took away %0d (the next line itself %0d), clocks a clear waited %0d, lines not kept %0d; fills of a copy that ended without it: not read in yet %0d, the page's end %0d, a store waited %0d, else %0d",
             p2i_nl_n[0], p2i_nl_n[1], p2i_nl_n[2], p2i_nl_n[3], p2i_nl_n[4], p2i_nl_n[5], p2i_nl_n[6], p2i_nl_n[7], p2i_nl_n[8], p2i_nl_n[9]);
// synthesis translate_on

// P2i Lab (memadr, space only, 2026-12-23): the memory port's address, loaded in the same clocks as before, by the state machine's statements for the rest of the
// port. A store's drain: from the queue's memories, or, for the store of the clock before, from the fill's registers. Else miss_addr: the line of a miss
// that is found now, a read around the cache, the line of a fill that had to wait for the port. Two gates of five inputs a bit, two bits to an ALM.
// Check "P2I MEMADR": the former statements, in every clock in which a request stands. +p2i_memadr_break=N (simulation only, broken versions for it): 1, the
// drain of the store of the clock before takes the memory's address; 2, a line that waited for the port takes the probe's.
wire        ma_late  = (state == S_FILL) && !fill_requested && !mem_valid_r && (!mem_busy || l1early);
wire        ma_unc   = (state == S_LOOKUP) && !req_protect_write_r && !req_write_r && req_uncacheable_r &&
                       storeq_empty && !storeq_draining && !mem_valid_r && !mem_busy;
wire        ma_early = early_port && ((state == S_IDLE) || (state == S_LOOKUP) || fill_ends_now);
wire [31:2] ma_queue = {storeq_addr[storeq_tail][29:25], sq_q3[14:9], sq_q2[14:9], sq_q1[14:9], sq_q0[15:9]};                 // (31:27: adr27)
wire [31:2] ma_d     = drain_issue_now ? ((sq_byp && (memadr_break_sim != 2'd1)) ? {fill_line, fill_target_word} : ma_queue) : early_addr[31:2];
always_ff @(posedge clk)
    if (reset)
        mem_addr_r <= 32'h0;
    else if (drain_issue_now || ma_early || ma_unc || ma_late)
        mem_addr_r <= {ma_d[31:4], (LINE_WRAP || drain_issue_now || ma_unc) ? ma_d[3:2] : 2'b00, ma_unc ? req_addr_r[1:0] : 2'b00};
// synthesis translate_off
reg  [31:0] p2i_ma_ref;
wire [31:0] p2i_ma_old = ((state != S_LOOKUP) || (l1early_break_sim == 4'd1)) ? vipt_resolve_phys_addr : req_addr_r;         // the former early_addr
longint     p2i_ma_n [0:4] = '{default: 0};
always @(posedge clk) begin
    if (reset) p2i_ma_ref <= 32'h0;
    else begin
        if (early_port && ((state == S_IDLE) || (state == S_LOOKUP) || fill_ends_now))
            p2i_ma_ref <= LINE_WRAP ? {p2i_ma_old[31:2], 2'b00} : {p2i_ma_old[31:4], 4'b0000};
        if (nl_ok_r && fill_ends_now && early_port) p2i_ma_ref <= {fill_line + 28'd1, 4'b0000};                                  // (nlm)
        if (drain_issue_now) p2i_ma_ref <= {storeq_addr[storeq_tail], 2'b00};
        if ((state == S_LOOKUP) && !req_protect_write_r && !req_write_r && req_uncacheable_r && storeq_empty && !storeq_draining && !mem_valid_r && !mem_busy)
            p2i_ma_ref <= req_addr_r;
        if ((state == S_FILL) && !fill_requested && !mem_valid_r && (!mem_busy || l1early))
            p2i_ma_ref <= LINE_WRAP ? {fill_line, fill_target_word, 2'b00} : {fill_line, 4'b0000};
        if (mem_valid_r && (mem_addr_r !== p2i_ma_ref))
            $fatal(1, "P2I MEMADR MISMATCH: the port's address %08x, before %08x (write %b, state %0d)", mem_addr_r, p2i_ma_ref, mem_write_r, state);
        if (drain_issue_now && !sq_byp) p2i_ma_n[0] <= p2i_ma_n[0] + 1;
        if (drain_issue_now && sq_byp) p2i_ma_n[1] <= p2i_ma_n[1] + 1;
        if (ma_unc) p2i_ma_n[2] <= p2i_ma_n[2] + 1;
        if (ma_late) p2i_ma_n[3] <= p2i_ma_n[3] + 1;
        if (drain_issue_now && ma_early) p2i_ma_n[4] <= p2i_ma_n[4] + 1;
    end
end
final $display("[l1_cache] memadr coverage: drains from the memory %0d, of the store of the clock before %0d, reads around the cache %0d, lines that waited for the port %0d, drains over an early line %0d",
               p2i_ma_n[0], p2i_ma_n[1], p2i_ma_n[2], p2i_ma_n[3], p2i_ma_n[4]);
// synthesis translate_on

// P2i Lab (reqsel, fillown, timing only, 2026-12-17): the request's address and its copy: the CPU port's, in every clock of the
// idle state and in a store's open lookup. A request that stands is accepted with it; without one nobody looks at it: a fill
// that a probe's miss starts has its own address (fill_line).
// Check "P2I PAYFREE MISMATCH (fill)". Broken versions: +p2i_payfree_l1_break=1, the idle state takes the resolving probe's address;
// +p2i_patchcopy_break=1, the copy misses the idle state's load while a probe resolves, =2, the open lookup's.
wire req_adr_ce = (state == S_IDLE) || ((state == S_LOOKUP) && !req_protect_write_r && req_write_r && lookup_wr_open) || fill_wr_open_r;    // (sthold)
wire [31:0] req_adr_p = ((payfree_break_sim == 2'd1) && (state == S_IDLE)) ? vipt_resolve_phys_addr : cpu_addr;
wire [31:0] req_adr_d = {req_adr_p[31:27] & {5{adr_full}}, req_adr_p[26:21], req_adr_p[20] && !adr27_break_sim, req_adr_p[19:0]};       // (adr27)
always_ff @(posedge clk)
    if (req_adr_ce && !reset) begin
        req_addr_r <= req_adr_d;
        if (!((patchcopy_break_sim == 4'd1) && (state == S_IDLE) && vipt_resolve_valid) && !((patchcopy_break_sim == 4'd2) && (state == S_LOOKUP)))
            req_addr_patch_r <= req_adr_d[31:2];                    // P2i Lab (patchcopy)
    end

// synthesis translate_off
// P2i Lab (payfree): "P2I PAYFREE MISMATCH (fill)": the registers as the former statements loaded them, compared while they count
reg [SET_BITS-1:0] p2i_pf_set;
reg [TAG_BITS-1:0] p2i_pf_tag;
reg [1:0] p2i_pf_way;
reg [2:0] p2i_pf_plru;
reg [WORD_OFFSET_BITS-1:0] p2i_pf_count, p2i_pf_word;
reg [31:0] p2i_pf_addr;
reg [31:4] p2i_pf_line;                  // (sthold: the line's address apart from the request's)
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
        if (p2i_pf_on && (state == S_FILL) && (fill_line !== p2i_pf_line))          // (fillown)
            $fatal(1, "P2I PAYFREE MISMATCH (fill): the line %07x0, before %07x0", fill_line, p2i_pf_line);
        if ((state == S_FILL) && (wide_fill_install || (mem_resp_valid && !mem_line_resp_valid))) p2i_pf_count <= fill_next(p2i_pf_count, p2i_pf_word[0], xord);
        if (((state == S_IDLE) && ready_r) || fill_wr_open_r) p2i_pf_addr <= cpu_addr;
        if ((state == S_LOOKUP) && !req_protect_write_r && req_write_r && lookup_wr_open) p2i_pf_addr <= cpu_addr;
        if ((state == S_LOOKUP) && !req_protect_write_r && !req_write_r && !req_uncacheable_r && !lookup_hit) begin
            p2i_pf_set <= req_set_r; p2i_pf_tag <= req_tag_r; p2i_pf_way <= plru_victim(rd_plru_r); p2i_pf_plru <= rd_plru_r;
            p2i_pf_count <= LINE_WRAP ? req_word_r : {WORD_OFFSET_BITS{1'b0}}; p2i_pf_word <= req_word_r;
            p2i_pf_line <= p2i_pf_addr[31:4];
            p2i_pf_r_n <= p2i_pf_r_n + 1;
        end
        if (((state == S_IDLE) && !cpu_valid && vipt_fill_start_now) || ((state == S_FILL) && FILLNEXT && vipt_fill_start_now)) begin
            p2i_pf_set <= vipt_resolve_phys_addr[SET_MSB:SET_LSB]; p2i_pf_tag <= vipt_resolve_tag; p2i_pf_way <= plru_victim(rd_plru_r);
            p2i_pf_plru <= rd_plru_r; p2i_pf_word <= vipt_resolve_phys_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];
            p2i_pf_count <= LINE_WRAP ? vipt_resolve_phys_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS] : {WORD_OFFSET_BITS{1'b0}};
            p2i_pf_addr <= vipt_resolve_phys_addr; p2i_pf_line <= vipt_resolve_phys_addr[31:4];
            if (state == S_IDLE) p2i_pf_f_n <= p2i_pf_f_n + 1; else p2i_pf_l_n <= p2i_pf_l_n + 1;
        end
        if (nl_ok_r && fill_ends_now) begin                                                                                        // (nlm)
            p2i_pf_set <= p2i_pf_set + 1'b1; p2i_pf_way <= plru_victim(rd_plru_r); p2i_pf_plru <= rd_plru_r; p2i_pf_word <= '0; p2i_pf_count <= '0;
            p2i_pf_line <= p2i_pf_line + 28'd1;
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
// P2i Lab (stnear, data_access.sv): the request's data, the word's own source (dest_value, late) in the register's own gate
logic [1:0] stnear_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stnear_break=%d", stnear_break_sim)) stnear_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] stn_l1 = cpu_din_sel ? (cpu_din_rest | ({32{cpu_din_own && (stnear_break_sim != 2'd1)}} & cpu_din_dest)) : cpu_din;
wire req_capture = ((state == S_IDLE) && ready_r) || (lookup_wr_open && (reqcap_break_sim != 4'd1)) || fill_wr_open_r;                       // (sthold)
// synthesis translate_off
longint p2i_stn_n [0:2] = '{default: 0};
always @(posedge clk) if (!reset) begin
    if (stn_l1 !== (cpu_din_sel ? cpu_din_live : cpu_din))
        $fatal(1, "P2I STNEAR MISMATCH: the L1 takes %08x, before %08x (live %b, the word's own source %b)", stn_l1, cpu_din_sel ? cpu_din_live : cpu_din,
               cpu_din_sel, cpu_din_own);
    if (req_capture && cpu_valid && cpu_write) p2i_stn_n[!cpu_din_sel ? 2 : cpu_din_own ? 0 : 1] <= p2i_stn_n[!cpu_din_sel ? 2 : cpu_din_own ? 0 : 1] + 1;
end
final $display("[l1_cache] stnear coverage: stores of the word's own source %0d, of another %0d, of an RMW, a second part or the paging unit %0d",
               p2i_stn_n[0], p2i_stn_n[1], p2i_stn_n[2]);
// synthesis translate_on
always_ff @(posedge clk)
    if (req_capture) begin
        req_raw_r <= stn_l1;                                   // (stdat, stnear)
        req_off_r <= cpu_din_off;
        req_be_r <= cpu_be;
        req_write_r <= cpu_write;
        req_uncacheable_r <= rqw_unc;                                                     // (reqwin)
        req_pw_a_r <= PROTECT_UMA_ROM && !sim_uma_rom_writable && cpu_write && (cpu_addr[31:28] == 4'd0);
        req_pw_b_r <= rqw_l || (reqcap_break_sim == 4'd2);
        req_pw_c_r <= rqw_pwc;                                                            // (reqwin: but for the mailbox)
    end
// synthesis translate_off
logic [38:0] p2i_rqc_ref;
logic        p2i_rqc_on = 1'b0;
always @(posedge clk) begin
    if (reset) p2i_rqc_on <= 1'b0;      // a reset clock in S_IDLE loads the registers; nothing uses them before a request
    if (!reset && (((state == S_IDLE) && ready_r) || fill_wr_open_r ||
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
wire p2i_acc_old = (cpu_valid && ready_r && p2i_acc_old_can) || lookup_wr_accept || fill_wr_accept;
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
// P2i Lab (tlbsel): every clock out of reset, the selected terms equal those of
// vipt_resolve_phys_addr (the address itself, the hit vector, hit core, fill start, the store and
// patch address matches); coverage counts the resolves through a page whose frame tag differs from
// the untranslated one (the case the late select decides).
wire [TAG_BITS-1:0] p2i_ts_tag = vipt_resolve_phys_addr[TAG_MSB:TAG_LSB];
wire [3:0] p2i_ts_hit_vec = ~fill_probe_mask & {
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
