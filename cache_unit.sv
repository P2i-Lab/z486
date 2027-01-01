//
// Cache Unit
// A20 masking, the instruction and data caches, the VIPT load port and request steering
//
module cache_unit
    import z486_pkg::*;
#(
    parameter PROTECT_UMA_ROM = 0,
    parameter ENABLE_SHARED_MAILBOX = 0,
    parameter DCACHE_SET_BITS = 7,
    parameter DCACHE_LINE_WRAP = 0,
    parameter ICACHE_SET_BITS = 7,
    parameter ENABLE_DEVICE_MMIO = 0,
    parameter [31:0] DEVICE_MMIO_MASK = 32'hff00_0000
)
(
    // Clock, reset and board configuration
    input  logic clk,
    input  logic reset_n,
    input  logic a20_enable,
    input  logic cache_enable,          // Dev menu: L1 caches on
    input  logic [2:0] ramin,           // P2i Lab (ramin): the installed RAM (z486_pkg.sv)
    input  logic device_mmio_enable,
    input  logic [31:0] device_mmio_base,

    // Paging unit: demand data request (physical address, before A20 masking)
    input  logic dcache_req_valid,
    input  logic [31:0] dcache_req_phys_addr_raw,
    input  logic [11:0] dcache_req_preread_offset,
    input  logic dcache_req_preread_priority,
    input  logic dcache_req_write,
    input  logic [3:0] dcache_req_be,
    input  logic [31:0] dcache_req_wdata,
    input  logic [31:0] store_wdata_live,   // P2i Lab (stdat): the word's store data, not placed
    input  logic store_wd_own,              // P2i Lab (stnear, data_access.sv): the same by its parts
    input  logic [31:0] store_wd_dest,
    input  logic [31:0] store_wd_rest,
    input  logic dcache_wd_live,            // P2i Lab (stdat): the demand request's data are these, at this offset
    input  logic [1:0] dcache_wd_off,
    input  logic dcache_req_is_io,
    input  logic dcache_req_is_inta,
    input  logic dcache_req_is_vga_mem,
    input  logic dcache_req_c,              // P2i Lab (tlbway): a request for the data cache (paging_unit.sv)
    input  logic dcache_rq_tlb,             //   its frame is the TLB's,
    input  logic [31:12] dcache_rq_tlb_frame, //   this one,
    input  logic [31:12] dcache_rq_oth_frame, //   else this one

    // Execution core: WR_FAST store and VIPT load/RMW preread
    input  logic fast_store_valid,
    input  logic fast_store_yield,      // P2i Lab (spre): the next load's D2 probe is beside it
    input  logic fast_store_vnf,        // P2i Lab (fsnf): fast_store_valid before its own segment check, for the probes' side of the L1
    input  logic [31:0] fast_store_phys_addr_raw,
    input  logic [3:0] fast_store_be,
    input  logic [31:0] fast_store_wdata,
    input  logic fast_store_other,          // P2i Lab (stdat): its data are fast_store_wdata, else store_wdata_live
    input  logic [1:0] fast_store_off,      // P2i Lab (stdat): the byte offset at which they are placed
    input  logic fast_store_own,            // P2i Lab (stown): the request's address is this port's, whether or not it is taken
    output logic fast_store_accepted,
    input  logic dcache_vipt_probe_valid,
    input  logic dcache_vipt_probe_d2,      // P2i Lab (probesel): it is a direct load's at its issue
    input  logic [11:0] dcache_vipt_pra_sum,    // P2i Lab (prad, l1_cache.sv): the probe's address by its pieces, and what decides about the read port
    input  logic [11:0] dcache_vipt_pra_oth,
    input  logic        dcache_vipt_pra_ea,
    input  logic        dcache_vipt_pra_iss,
    input  logic [1:0]  dcache_vipt_pra_ld,
    input  logic [11:0] dcache_vipt_probe_offset,
    output logic dcache_vipt_probe_ready,
    output logic dcache_vipt_probe_accepted,
    output logic dcache_vipt_probe_direct_accepted,
    output logic dcache_vipt_probe_share_cand,   // P2i Lab (pshare): the sharing arm, address-free part
    output logic dcache_vipt_share_eq_q,         // its set/word equality, registered (next clock)
    input  logic dcache_vipt_resolve_valid,
    input  logic [31:0] dcache_vipt_resolve_phys_addr_raw,
    input  logic [31:0] dcache_vipt_resolve_phys_a_raw,   // P2i Lab (tlbsel): the resolve address's sources
    input  logic [31:0] dcache_vipt_resolve_phys_b_raw,
    input  logic        dcache_vipt_resolve_sel_a,
    output logic dcache_vipt_resolve_hit,
    output logic dcache_vipt_hit_core,          // P2i Lab: the same hit without resolve_valid
    output logic [31:0] dcache_vipt_resolve_data,
    input  logic [1:0]  dcache_vipt_res_lane,   // P2i Lab (hvfold, l1_cache.sv)
    input  logic [1:0]  dcache_vipt_res_tb,
    output logic [16:0] dcache_vipt_res_ba,
    output logic [16:0] dcache_vipt_res_bb,
    input  logic dcache_vipt_resolve_fill,      // a miss may fill at once
    input  logic dcache_nl_on,                  // P2i Lab (nlm): a copy to the video memory: the source's next line is asked for ahead
    output logic dcache_vipt_fill_start,        // the miss's fill started
    output logic dcache_vipt_miss_retry,        // P2i Lab (fillrp): the miss may be tried again
    output logic dcache_fill_wr_open,           // P2i Lab (sthold): a store that comes now is held behind a fill
    output logic dcache_vipt_fill_resp_valid,   // its missing dword
    output logic [31:0] dcache_vipt_fill_resp_data,
    output logic        dcache_fill_now,        // P2i Lab (dinmem): see l1_cache.sv
    output logic [3:0]  dcache_fill_sq_be,
    output logic [31:0] dcache_fill_sq_data,
    output logic [31:0] dcache_fill_dout_r,

    // Paging unit: instruction line request (prefetch)
    input  logic icache_req_valid,
    input  logic [31:0] icache_req_phys_addr_raw,
    output logic icache_req_accepted,
    output logic icache_req_complete,
    output logic [127:0] icache_rdata,
    input  logic icache_vid_go,         // P2i Lab (vidcode, l1_icache.sv)
    output logic icache_vid_ref,

    // Bus interface unit: request routing and D-cache CPU response
    input  logic x87_req_selected,
    output logic normal_cache_req,
    output logic dcache_req_is_device_mmio,
    output logic [31:0] dcache_req_phys_addr,
    output logic dcache_cpu_ready,
    output logic dcache_cpu_wr_ready,
    output logic dcache_cpu_resp_valid,
    output logic [31:0] dcache_cpu_dout,
    output logic dcache_stores_drained,

    // Bus interface unit: line fills and write-buffer drain (KBA/KBWR/KBRD)
    output logic dcache_mem_valid,
    output logic [31:0] dcache_mem_addr,
    output logic dcache_mem_write,
    output logic [3:0] dcache_mem_be,
    output logic [7:0] dcache_mem_burstcount,
    output logic [31:0] dcache_mem_din,
    input  logic dcache_mem_ready,
    input  logic dcache_mem_resp_valid,
    input  logic dcache_mem_line_resp_valid,
    output logic icache_mem_valid,
    output logic [31:0] icache_mem_addr,
    output logic [3:0] icache_mem_be,
    output logic [7:0] icache_mem_burstcount,
    input  logic icache_mem_ready,
    input  logic icache_mem_resp_valid,
    input  logic icache_mem_line_resp_valid,
    input  logic ext_valid_r,
    input  logic direct_rd_pending,
    input  logic dcache_read_pending,
    input  logic icache_read_pending,
    input  logic [31:0] din,
    input  logic [127:0] line_din,

    // External coherence (snoop invalidation)
    input  logic [31:0] snoop_addr,
    input  logic snoop_valid,

    // P2i Lab: the accesses, for the 486 board model (bus486), registered: a cacheable data
    // read accepted, a direct load resolving, a cacheable write accepted, a code line
    // accepted, with their physical line addresses
    output logic        bm_rd_v,
    output logic [27:0] bm_rd_line,
    output logic        bm_rd2_v,
    output logic [27:0] bm_rd2_line,
    output logic        bm_wr_v,
    output logic        bm_code_v,
    output logic [27:0] bm_code_line
);


assign dcache_req_phys_addr = (!a20_enable && !dcache_req_is_io)
                                      ? (dcache_req_phys_addr_raw & ~32'h0010_0000)
                                      : dcache_req_phys_addr_raw;
wire [31:0] dcache_vipt_resolve_phys_addr = !a20_enable
                                      ? (dcache_vipt_resolve_phys_addr_raw & ~32'h0010_0000)
                                      : dcache_vipt_resolve_phys_addr_raw;
// P2i Lab (tlbsel): the two sources of the resolve address, gated the same way (an AND mask, so
// sel_a ? gated a : gated b = the gated resolve address)
wire [31:0] dcache_vipt_resolve_phys_a = !a20_enable
                                      ? (dcache_vipt_resolve_phys_a_raw & ~32'h0010_0000)
                                      : dcache_vipt_resolve_phys_a_raw;
wire [31:0] dcache_vipt_resolve_phys_b = !a20_enable
                                      ? (dcache_vipt_resolve_phys_b_raw & ~32'h0010_0000)
                                      : dcache_vipt_resolve_phys_b_raw;
wire [31:0] fast_store_phys_addr = !a20_enable
                                      ? (fast_store_phys_addr_raw & ~32'h0010_0000)
                                      : fast_store_phys_addr_raw;
wire [31:0] icache_req_phys_addr = !a20_enable
                                      ? (icache_req_phys_addr_raw & ~32'h0010_0000)
                                      : icache_req_phys_addr_raw;
assign dcache_req_is_device_mmio = ENABLE_DEVICE_MMIO &&
                                  device_mmio_enable &&
                                  ((dcache_req_phys_addr & DEVICE_MMIO_MASK) ==
                                   (device_mmio_base & DEVICE_MMIO_MASK));
wire dcache_vipt_is_device_mmio = ENABLE_DEVICE_MMIO &&
                                   device_mmio_enable &&
                                   ((dcache_vipt_resolve_phys_addr &
                                     DEVICE_MMIO_MASK) ==
                                    (device_mmio_base & DEVICE_MMIO_MASK));

// dcache_cpu_dout: port
wire        dcache_vipt_resolve_hit_cache;
wire        dcache_vipt_hit_core_cache;     // P2i Lab: the L1's hit without resolve_valid
// dcache_cpu_ready: port
// dcache_cpu_resp_valid: port
// dcache_stores_drained: port
wire [31:0] dcache_store_patch_addr;
wire [31:0] dcache_store_patch_data;
wire  [3:0] dcache_store_patch_be;
wire        dcache_store_patch_valid;
wire        dcache_store_waits;                 // P2i Lab (spopen): the data cache -> the instruction cache
wire  [7:0] icache_fill_idx;            // P2i Lab (fline)
wire        dcache_ifill_store_hit;     // P2i Lab (fline)
// dcache_mem_addr: port
// dcache_mem_din: port
// dcache_mem_be: port
// dcache_mem_burstcount: port
// dcache_mem_valid: port
// dcache_mem_write: port

wire [127:0] icache_cpu_line;
wire         icache_cpu_ready;
wire         icache_cpu_resp_valid;
// icache_mem_addr: port
// icache_mem_be: port
// icache_mem_burstcount: port
// icache_mem_valid: port

// P2i Lab: the hit without the L1's vipt_resolve_valid term, for data_access's direct-load EX
// hit (dcache_vipt_resolve_hit = dcache_vipt_resolve_valid && dcache_vipt_hit_core).
assign dcache_vipt_hit_core = dcache_vipt_hit_core_cache &&
                              !dcache_vipt_is_device_mmio;
assign dcache_vipt_resolve_hit = dcache_vipt_resolve_hit_cache &&
                                  !dcache_vipt_is_device_mmio;

logic       dcache_cpu_rd_pending;
logic       icache_cpu_rd_pending;

// VGA aperture accesses are device transactions. Bypass the posted L1 store
// queue so an ET4000 bank-register write cannot overtake framebuffer writes.
// P2i Lab (tlbway): the paging unit classes its request itself
assign normal_cache_req = dcache_req_c && !dcache_req_is_device_mmio;
wire dcache_cpu_req = fast_store_valid || normal_cache_req;
wire dcache_cpu_req_nf = fast_store_vnf || normal_cache_req;                     // P2i Lab (fsnf; data_access.sv)
// P2i Lab (tlbway, timing only): the TLB's frame comes last. A direct store of this word needs the paging unit idle, so only an
// RMW's store or a crossing store's second part (fast_store_other, registers) can stand beside a TLB cycle: they go first.
wire        dcache_ca_tlb = dcache_rq_tlb && !fast_store_other;
wire [19:0] dcache_a20_m  = a20_enable ? 20'hFFFFF : 20'hFFEFF;
// P2i Lab (stown): the address, the byte enables and the preread's offset by the port's owner (registers), not by fast_store_valid
wire [19:0] dcache_ca_oth = fast_store_own ? fast_store_phys_addr[31:12] : (dcache_rq_oth_frame & dcache_a20_m);
wire [31:0] dcache_cpu_addr = {dcache_ca_tlb ? (dcache_rq_tlb_frame & dcache_a20_m) : dcache_ca_oth,
                               fast_store_own ? fast_store_phys_addr[11:0] : dcache_req_phys_addr[11:0]};
// synthesis translate_off
// (stown) a request of the paging unit that the cache cannot take in this clock has no address: only a crossing store's second part,
// which waits for the cache too, may stand beside it then
wire p2i_so_acc = fast_store_valid || (normal_cache_req && (dcache_req_write ? dcache_cpu_wr_ready : dcache_cpu_ready));
always @(posedge clk)
    if (reset_n && p2i_so_acc &&
        (dcache_cpu_addr !== (fast_store_valid ? fast_store_phys_addr : dcache_req_phys_addr)))
        $fatal(1, "P2I REQCLS MISMATCH: the cache's address %08x, before %08x (TLB %b direct store %b %b)", dcache_cpu_addr,
               fast_store_valid ? fast_store_phys_addr : dcache_req_phys_addr, dcache_rq_tlb, fast_store_valid, fast_store_other);
// synthesis translate_on
// P2i Lab (stdat, timing only, 2026-12-17): the store's data as the L1 registers them, not yet placed. The selects are registers:
// a direct store of this word and the paging unit's live write both have store_wdata_live (no request of the paging unit's
// registers stands beside a direct store: it needs the paging unit idle). A live write's offset is the same in both.
wire [31:0] dcache_cpu_wdata = fast_store_other ? fast_store_wdata
                                                : dcache_req_wdata;
wire        dcache_cpu_wd_live = !fast_store_other && dcache_wd_live;
wire  [1:0] dcache_cpu_wd_off = (fast_store_other || dcache_wd_live) ? fast_store_off : 2'd0;
// synthesis translate_off
always @(posedge clk) if (reset_n) begin
    if (fast_store_valid && !fast_store_other && !dcache_wd_live)
        $fatal(1, "P2I STDAT MISMATCH: a direct store at %08x beside a request of the paging unit's registers", fast_store_phys_addr);
    if (fast_store_other && !fast_store_valid && normal_cache_req && dcache_req_write)
        $fatal(1, "P2I STDAT MISMATCH: a write of the paging unit at %08x beside a waiting direct store", dcache_req_phys_addr);
    if (!fast_store_valid && normal_cache_req && dcache_req_write && dcache_wd_live && (fast_store_off !== dcache_wd_off))
        $fatal(1, "P2I STDAT MISMATCH: a live write at %08x, offsets %0d and %0d", dcache_req_phys_addr, fast_store_off, dcache_wd_off);
end
// synthesis translate_on
wire [3:0] dcache_cpu_be = fast_store_own ? fast_store_be : dcache_req_be;       // (stown)
wire dcache_cpu_write = fast_store_valid || dcache_req_write;
// WR_FAST already owns a translated physical address.  Its request must also
// own the synchronous RAM preread; leaving the normal paging preread here
// makes the following S_LOOKUP compare against an unrelated set.
wire [11:0] dcache_cpu_preread_offset = fast_store_own                          // (stown)
                                      ? fast_store_phys_addr[11:0]
                                      : dcache_req_preread_offset;
// P2i Lab (spre): a direct store with the next load's D2 probe beside it (fast_store_yield) lets
// that probe have the RAM read port; the L1 accepts the store and reads its dword a cycle later
// (S_SPRE). A paging request still holds the port, and the store then prereads as before.
wire dcache_cpu_preread_priority = (fast_store_vnf && !fast_store_yield) ||      // (fsnf)
                                   dcache_req_preread_priority;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && dcache_vipt_probe_valid && (dcache_cpu_preread_priority !== ((fast_store_valid && !fast_store_yield) || dcache_req_preread_priority)))
        $fatal(1, "P2I FSNF MISMATCH: a probe beside a direct store that its segment check refuses");
// synthesis translate_on
wire dcache_cpu_store_yield = fast_store_valid && fast_store_yield;
// synthesis translate_off
longint p2i_so_n = 0, p2i_so_p_n = 0;
always @(posedge clk) if (reset_n && p2i_so_acc) begin
    if ((dcache_cpu_be !== (fast_store_valid ? fast_store_be : dcache_req_be)) ||
        (dcache_cpu_preread_offset[11:2] !== (fast_store_valid ? fast_store_phys_addr[11:2] : dcache_req_preread_offset[11:2])))
        $fatal(1, "P2I STOWN MISMATCH: bytes %b at %03x, before %b at %03x (direct store %b %b, own %b)", dcache_cpu_be,
               dcache_cpu_preread_offset, fast_store_valid ? fast_store_be : dcache_req_be,
               fast_store_valid ? fast_store_phys_addr[11:0] : dcache_req_preread_offset, fast_store_valid, fast_store_other, fast_store_own);
    if (fast_store_valid) p2i_so_n <= p2i_so_n + 1;
    else if (fast_store_own) p2i_so_p_n <= p2i_so_p_n + 1;
end
final $display("[cache_unit] stown coverage: direct stores %0d, writes of the paging unit at the port's address %0d", p2i_so_n, p2i_so_p_n);
// synthesis translate_on

wire dcache_read_accept = normal_cache_req && !dcache_req_write && dcache_cpu_ready;
wire icache_read_accept = icache_req_valid && icache_cpu_ready;
wire dcache_read_done = dcache_cpu_resp_valid &&
                        (dcache_cpu_rd_pending || dcache_read_accept);
wire icache_read_done = icache_cpu_resp_valid &&
                        (icache_cpu_rd_pending || icache_read_accept);

// The I-cache takes one address per clock on this side: a CPU store (the D-cache's registered
// S_LOOKUP store, its bytes and its line's invalidation) or a DMA write's address.
// P2i Lab (snoopq, 2026-12-15): the store always goes at once, and the DMA address waits in the
// one-entry slot when a store is there. It was the other way round: a DMA write shows its address
// until memory takes it (2 clocks to some 20), the store waited in the slot all that time, and a
// second store took the slot: the first one's line stayed in the instruction cache with the old
// code (tests/tb_memory_order.sv). store_patch_busy keeps a free clock between two stores while a
// DMA address is there, so it waits one clock at most. +p2i_snoopq_break=1 (simulation only, a
// broken version for the tests): a DMA address beside a store is dropped.
logic        icache_inv_pending;
logic [31:4] icache_inv_addr_r;
logic [3:0]  snoopq_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_snoopq_break=%d", snoopq_break_sim)) snoopq_break_sim = 4'd0;
// synthesis translate_on
wire        icache_write_patch_valid = dcache_store_patch_valid;
wire [31:0] icache_write_patch_addr = dcache_store_patch_addr;
wire [31:0] icache_write_patch_data = dcache_store_patch_data;
wire  [3:0] icache_write_patch_be = dcache_store_patch_be;
wire        icache_inv_valid = (snoop_valid || icache_inv_pending) && !dcache_store_patch_valid;
wire [31:0] icache_inv_addr = icache_inv_pending ? {icache_inv_addr_r, 4'h0} : snoop_addr;

assign fast_store_accepted = fast_store_valid && dcache_cpu_wr_ready;

// P2i Lab: the accesses for bus486, as bus_unit accepts them (a store presented by WR_FAST
// takes the L1 port first)
always_ff @(posedge clk) begin
    bm_rd_v      <= reset_n && normal_cache_req && !dcache_req_write && dcache_cpu_ready &&
                    !fast_store_valid;
    bm_rd_line   <= dcache_req_phys_addr[31:4];
    bm_rd2_v     <= reset_n && dcache_vipt_resolve_valid && !dcache_vipt_is_device_mmio &&
                    !page_beyond_ram(dcache_vipt_resolve_phys_addr[31:12], ramin);      // (ramin: counted once, as an access around the L1)
    bm_rd2_line  <= dcache_vipt_resolve_phys_addr[31:4];
    bm_wr_v      <= reset_n && (fast_store_accepted ||
                                (normal_cache_req && dcache_req_write && dcache_cpu_wr_ready &&
                                 !fast_store_valid));
    bm_code_v    <= reset_n && icache_req_valid && icache_cpu_ready;
    bm_code_line <= icache_req_phys_addr[31:4];
end

assign icache_req_accepted = icache_cpu_ready;
assign icache_req_complete = icache_cpu_resp_valid;
assign icache_rdata = icache_cpu_line;

// Cache-side request tracking and the I-cache's DMA address slot.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        dcache_cpu_rd_pending <= 1'b0;
        icache_cpu_rd_pending <= 1'b0;
        icache_inv_pending <= 1'b0;
        icache_inv_addr_r <= 28'h0;
    end else begin
        // P2i Lab (snoopq): beside a store, or behind another address still in the slot
        if (snoop_valid && (snoopq_break_sim != 4'd1) &&
            (dcache_store_patch_valid ||
             (icache_inv_pending && (snoop_addr[31:4] != icache_inv_addr_r)))) begin
            icache_inv_pending <= 1'b1;
            icache_inv_addr_r <= snoop_addr[31:4];
        end else if (!dcache_store_patch_valid) begin
            icache_inv_pending <= 1'b0;
        end

        if (dcache_read_accept && !dcache_read_done)
            dcache_cpu_rd_pending <= 1'b1;
        else if (dcache_read_done)
            dcache_cpu_rd_pending <= 1'b0;

        if (icache_read_accept && !icache_read_done)
            icache_cpu_rd_pending <= 1'b1;
        else if (icache_read_done)
            icache_cpu_rd_pending <= 1'b0;
    end
end

// P2i Lab (ovlap, simulation only so far: +p2i_ovlap_on): a cache asks for a line while the other's
// line is still coming in; the request waits on the bus (bus_unit.sv).
logic ovlap_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ovlap_on")) ovlap_sim = 1'b1;
// synthesis translate_on

l1_cache #(
    .PROTECT_UMA_ROM(PROTECT_UMA_ROM),
    .ENABLE_SHARED_MAILBOX(ENABLE_SHARED_MAILBOX),
    .SET_BITS(DCACHE_SET_BITS),
    .LINE_WRAP(DCACHE_LINE_WRAP)
) dcache_inst (
    .clk(clk),
    .reset(!reset_n),
    .ramin(ramin),                           // P2i Lab (ramin)
    .cpu_addr(dcache_cpu_addr),
    .cpu_preread_offset(dcache_cpu_preread_offset),
    .cpu_preread_priority(dcache_cpu_preread_priority),
    .cpu_store_yield(dcache_cpu_store_yield),
    .cpu_din(dcache_cpu_wdata),
    .cpu_din_live(store_wdata_live),         // P2i Lab (stdat)
    .cpu_din_sel(dcache_cpu_wd_live),
    .cpu_din_own(store_wd_own), .cpu_din_dest(store_wd_dest), .cpu_din_rest(store_wd_rest),   // P2i Lab (stnear)
    .cpu_din_off(dcache_cpu_wd_off),
    .cpu_dout(dcache_cpu_dout),
    .cpu_be(dcache_cpu_be),
    .cpu_valid(dcache_cpu_req),
    .cpu_valid_nf(dcache_cpu_req_nf),        // P2i Lab (fsnf)
    .cpu_write(dcache_cpu_write),
    // I/O, INTA, x87, and VGA/device transactions are routed around this
    // cache above, so accepted D-cache requests need no physical-address
    // aperture decode on their register inputs.
    .cpu_uncacheable(1'b0),
    .cpu_ready(dcache_cpu_ready),
    .cpu_wr_ready(dcache_cpu_wr_ready),
    .store_patch_busy(snoop_valid || icache_inv_pending),
    .cpu_resp_valid(dcache_cpu_resp_valid),
    .stores_drained(dcache_stores_drained),
    .ifill_idx(icache_fill_idx),
    .ifill_store_hit(dcache_ifill_store_hit),
    .store_patch_addr(dcache_store_patch_addr),
    .store_patch_data(dcache_store_patch_data),
    .store_patch_be(dcache_store_patch_be),
    .store_patch_valid(dcache_store_patch_valid),
    .store_waits(dcache_store_waits),               // P2i Lab (spopen)
    .fill_wr_open(dcache_fill_wr_open),             // P2i Lab (sthold)
    .vipt_probe_offset(dcache_vipt_probe_offset),
    .vipt_probe_valid(dcache_vipt_probe_valid),
    .vipt_probe_d2(dcache_vipt_probe_d2),
    .vipt_pra_sum(dcache_vipt_pra_sum), .vipt_pra_oth(dcache_vipt_pra_oth), .vipt_pra_ea(dcache_vipt_pra_ea),   // P2i Lab (prad)
    .vipt_pra_iss(dcache_vipt_pra_iss), .vipt_pra_ld(dcache_vipt_pra_ld), .cpu_prio_st(fast_store_vnf), .cpu_prio_fs(fast_store_valid),
    .cpu_prio_pg(dcache_req_preread_priority),
    .vipt_probe_ready(dcache_vipt_probe_ready),
    .vipt_probe_accepted(dcache_vipt_probe_accepted),
    .vipt_probe_direct_accepted(dcache_vipt_probe_direct_accepted),
    .vipt_probe_share_cand(dcache_vipt_probe_share_cand),   // P2i Lab (pshare)
    .vipt_share_eq_q(dcache_vipt_share_eq_q),
    .vipt_resolve_phys_addr(dcache_vipt_resolve_phys_addr),
    .vipt_resolve_phys_a(dcache_vipt_resolve_phys_a),   // P2i Lab (tlbsel)
    .vipt_resolve_phys_b(dcache_vipt_resolve_phys_b),
    .vipt_resolve_sel_a(dcache_vipt_resolve_sel_a),
    .vipt_resolve_valid(dcache_vipt_resolve_valid),
    .vipt_resolve_data(dcache_vipt_resolve_data),
    .vipt_res_lane(dcache_vipt_res_lane),           // P2i Lab (hvfold)
    .vipt_res_tb(dcache_vipt_res_tb),
    .vipt_res_ba(dcache_vipt_res_ba),
    .vipt_res_bb(dcache_vipt_res_bb),
    .vipt_resolve_hit(dcache_vipt_resolve_hit_cache),
    .vipt_resolve_hit_core(dcache_vipt_hit_core_cache),
    // Device windows are not cacheable: their misses take the CPU port.
    .vipt_resolve_fill(dcache_vipt_resolve_fill && !dcache_vipt_is_device_mmio),
    .nl_on(dcache_nl_on),
    .vipt_fill_start(dcache_vipt_fill_start),
    .vipt_miss_retry(dcache_vipt_miss_retry),
    .vipt_fill_resp_valid(dcache_vipt_fill_resp_valid),
    .vipt_fill_resp_data(dcache_vipt_fill_resp_data),
    .fill_now(dcache_fill_now), .fill_sq_be(dcache_fill_sq_be), .fill_sq_data(dcache_fill_sq_data), .fill_dout_r(dcache_fill_dout_r),
    .mem_addr(dcache_mem_addr),
    .mem_din(dcache_mem_din),
    .mem_dout(din),
    .mem_line_dout(line_din),
    .mem_be(dcache_mem_be),
    .mem_burstcount(dcache_mem_burstcount),
    .mem_busy(ext_valid_r || direct_rd_pending || (icache_read_pending && !ovlap_sim)),
    .mem_valid(dcache_mem_valid),
    .mem_write(dcache_mem_write),
    .mem_ready(dcache_mem_ready),
    .mem_resp_valid(dcache_mem_resp_valid),
    .mem_line_resp_valid(dcache_mem_line_resp_valid),
    .snoop_addr(snoop_addr),
    .snoop_valid(snoop_valid),
    .cache_enable(cache_enable)
);

// P2i Lab (fline, 2026-12-05): an instruction-cache line fill does not read memory while a store
// to its line is still on its way there (dcache_ifill_store_hit: a queued store, or the store in
// S_SPRE / S_LOOKUP or held in S_FILL, with the fill line's address bits 11:4, a superset of the line). A fill that
// took the memory port in a gap of the drain read memory under a store to its line still queued
// behind three later ones, and returned the old code (code written, three more stores, then a CALL
// to it: tests/p2i/p2i_smc_hot). Stores taken after the fill's request are written into the fill
// line (l1_icache, icmerge). +p2i_fline_off (simulation): as before.
logic fline_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fline_off")) fline_off_sim = 1'b1;
// synthesis translate_on

// synthesis translate_off
// P2i Lab (snoopq): nothing may be lost on the way to the I-cache's side port
always @(posedge clk)
    if (reset_n && icache_inv_pending && dcache_store_patch_valid && snoop_valid &&
        (snoop_addr[31:4] != icache_inv_addr_r))
        $display("P2I SNOOPQ MISMATCH: the address %08x is lost behind a store", {icache_inv_addr_r, 4'h0});
// synthesis translate_on

l1_icache #(
    .ENABLE_SHARED_MAILBOX(ENABLE_SHARED_MAILBOX),
    .SET_BITS(ICACHE_SET_BITS)
) icache_inst (
    .clk(clk),
    .reset(!reset_n),
    .cpu_addr(icache_req_phys_addr),
    .cpu_line(icache_cpu_line),
    .cpu_valid(icache_req_valid),
    .cpu_ready(icache_cpu_ready),
    .cpu_resp_valid(icache_cpu_resp_valid),
    .mem_addr(icache_mem_addr),
    .mem_dout(din),
    .mem_line_dout(line_din),
    .mem_be(icache_mem_be),
    .mem_burstcount(icache_mem_burstcount),
    .mem_busy(ext_valid_r || direct_rd_pending || (dcache_read_pending && !ovlap_sim) ||
              dcache_mem_valid || (dcache_ifill_store_hit && !fline_off_sim)),
    .mem_hold(dcache_ifill_store_hit && !fline_off_sim),        // P2i Lab (icearly)
    .mem_valid(icache_mem_valid),
    .mem_ready(icache_mem_ready),
    .mem_resp_valid(icache_mem_resp_valid),
    .mem_line_resp_valid(icache_mem_line_resp_valid),
    .fill_idx(icache_fill_idx),
    .patch_addr(icache_write_patch_addr),
    .patch_data(icache_write_patch_data),
    .patch_be(icache_write_patch_be),
    .patch_valid(icache_write_patch_valid),
    .store_waits(dcache_store_waits),
    .invalidate_addr(icache_inv_addr),
    .invalidate_valid(icache_inv_valid),
    .vid_go(icache_vid_go),                                     // P2i Lab (vidcode)
    .cpu_vid_ref(icache_vid_ref),
    .cache_enable(cache_enable)
);

endmodule
