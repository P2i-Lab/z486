//
// Paging Unit
// Linear-address arbitration, TLB lookup, page walks and page faults
//

`include "z486_platform.svh"
module paging_unit
    import z486_pkg::*;
(
    input               clk,
    input               reset_n,

    // Control registers
    input        [31:0] cr0,
    input        [31:0] cr3,
    input               cr3_write,         // TLB flush on CR3 write

    // 486 INVLPG. The request is acknowledged only after any older page walk
    // has finished, preventing a stale translation from being reinserted.
    input               invlpg_req,
    input        [31:0] invlpg_linear,
    output              invlpg_ack,

    //=========================================================================
    // LA bus, requester 2 (segmentation, E stage): demand memory/IO request
    //=========================================================================
    input               mem_req,           // Valid: memory/IO request pending
    input               mem_inta_req,      // INTA request; kept out of the demand TLB/cache cone
    input        [31:0] mem_inta_addr,
    input               mem_req_precheck,  // mem_req before the GP/segment-fault gate; drives
                                           // speculative address capture + TLB-lookup-addr load
    input               mem_req_upcoming,  // Combinational early hint: suppresses prefetch start
    output logic        mem_accepted,      // Ready: demand request may be handed off this cycle
    output reg          mem_servicing,     // High while accepted request is in flight
    output              demand_idle,       // A demand request would be captured this cycle
    output              mem_complete_now,  // Completion shortcut (disabled: use registered mem_servicing clear)
    output              mem_read_complete, // Demand operand read, excluding walker traffic
    output              mem_cross_event,   // P2i Lab: pulse between the two halves of a memory operand
                                           // that crosses a doubleword boundary (for the 486 pacer)
    output reg          mem_dly_grace,     // Pulse: dcache lookup cycle of an optimistic demand read;
                                           // a pure-DLY uop may execute this cycle (data lands end of cycle)
    output              mem_write_dly_grace, // PG_MEM_TLB cycle of a write that posts THIS cycle (no fault,
                                           // no page walk): it has no result, so the following non-bus uop
                                           // (e.g. a push's SIGMA->ESP DLY) may execute now instead of
                                           // waiting out mem_servicing.  Gated on the posted-done outcome so
                                           // a faulting / TLB-missing write never releases the delay slot.
    output reg          mem_opt_wait,      // Optimistic read past its grace cycle and still in flight:
                                           // sequencer must stall any uop until completion
    output              mem_write_wait,    // Demand WRITE that did not post in its PG_MEM_TLB cycle
    input        [31:0] linear_addr,       // Registered linear (reloc(IND)) for BOTH the demand path
                                           // (-> req_linear / tlb_lookup_addr) and the live TLB; the
                                           // seg-adder stays off the live cone since it is registered
    input               live_valid,        // linear_addr is the true linear (trust live write-post)
    input        [1:0]  mem_op_size,       // 0=byte, 1=word, 2=dword
    input               mem_crossing,      // P2i Lab (crossel): the access crosses a double word,
    input               mem_wr_crossing,   //   the same for a write alone
    input       [31:12] wr_linear,         // P2i Lab (ewrdev): the page of a write (linear_addr's, without the choice of the request's owner)
    input               mem_write,         // 1=write, 0=read
    input        [31:0] mem_wdata,         // Write data (pre-computed by z486.sv)
    input               mem_rd_ind,        // BUSOP_RD_IND flag
    input               is_write_access,   // Is this a write (for permission check)
    input               mem_check_only,    // CW: check write permission only, no actual bus write
    input               pretrans_valid,    // this read is already translated (cache-only miss)
    input        [31:0] pretrans_phys,     //   at this physical address
    input        [31:0] idle_req_addr,     // P2i Lab (reqadr): the address a request would have now (registers; below)
    input        [1:0]  cpl,               // Current privilege level
    input        [1:0]  pf_cpl,            // P2i Lab (pfcpl): the code's, for the fetches
    input               mem_is_io,         // This request is IO (skip translation)
    input        [3:0]  mem_be,            // Pre-computed byte enables (for IO and non-crossing mem)

    // Read-only D2 TLB preread. EX consumes these outputs one cycle later;
    // a miss continues through the ordinary demand interface above.
    input               fast_off,          // Dev menu: fast paths off
    input               vipt_preread,
    input        [31:0] vipt_linear_addr,
    input               vipt_fallback,
    input               vipt_st_miss,          // P2i Lab (tlbst): a store whose page is not in the second page table (data_access.sv)
    output              vipt_tlb_hit,
    output       [31:0] vipt_tlb_phys_addr,
    output       [31:0] vipt_tlb_pfn_addr,     // P2i Lab (tlbsel): the sidecar entry's PFN address, before the match
    output       [31:0] vipt_tlb_linear_q,     // P2i Lab (tlbsel): the sidecar preread's linear address
    output              vipt_tlb_writable,
    output              vipt_tlb_user,
    output              vipt_tlb_dirty,
    output              vipt_tlb_is_vga_mem,
    output       [3:0]  vipt_tlb_raw,          // P2i Lab (xhit): the sidecar entry's {writable, user, dirty, device page}, before the match
    input         [3:0] ramin,                 // P2i Lab (ramin, a20cls): the installed RAM, the A20 gate (z486_pkg.sv)

    // A qualified side-effect-free VIPT finalize commits a fully formatted
    // result to the normal operand register. Rejected probes use demand paging.
    input               fast_opr_commit,
    input        [31:0] fast_opr_data,         // P2i Lab (oprone): the whole word, for the checks; OPR_R takes the three below
    input        [31:0] fast_opr_live,         //   the resolving dword's bytes in OPR_R's places
    input        [3:0]  fast_opr_lg,           //   the bytes that take it
    input        [31:0] fast_opr_oth,          //   the other bytes, 0 where it is taken
    input        [3:0]  fast_opr_dg,           // P2i Lab (dinopr): the bytes that take the dword that the memory gives in this clock
    input        [31:0] fast_opr_din,          //   its bytes in OPR_R's places
    input               fast_opr_junk,         //   (simulation) nothing comes in this clock

    //=========================================================================
    // LA bus, requester 3 (prefetcher, lowest priority): line request (toggle protocol)
    //=========================================================================
    input               pf_req_toggle,
    output              pf_ack_toggle,
    input        [31:0] pf_linear_addr,    // LINEAR address (DWORD-aligned)
    input               pf_redirect_queued,// Redirect request queued behind current prefetch
    output      [127:0] pf_rdata,          // Cache line returned to prefetch
    output reg          pf_fault,          // Page fault response to prefetch
    output reg   [2:0]  pf_fault_code,     // Saved prefetch fault code ([U,W,P])
    output reg   [31:0] pf_fault_addr,     // Linear address of faulted prefetch
`ifdef P2I_CORE_FAST
    output              walker_wr,         // P2i Lab (tline): the page walker writes a table entry
`endif

    //=========================================================================
    // PA bus to the cache unit: demand side (and walker PDE/PTE traffic)
    //=========================================================================
    output logic        dcache_req_valid,     // Demand/page-walk/IO request valid
    `Z486_REPLICATE
    output logic [31:0] dcache_req_phys_addr, // Physical address (full 32-bit); the
                                              // cache indexes off [11:2] (page-offset,
                                              // TLB-free), tags off [31:12]
    output logic [11:0] dcache_req_preread_offset, // TLB-free cache RAM address
    output logic        dcache_req_preread_priority, // demand intent wins preread
    output logic        dcache_req_write,     // 1=write
    output logic [3:0]  dcache_req_be,        // Byte enables (pre-computed)
    output logic [31:0] dcache_req_wdata,     // Write data (pre-positioned on bus)
    output logic [31:0] dcache_direct_wdata,  // Direct/VGA data without live-TLB qualification
    output logic        dcache_wd_live,       // P2i Lab (stdat): neither holds the data: they are mem_wdata, placed at
    output logic [1:0]  dcache_wd_off,        //   this byte offset (by size in dcache_direct_wdata's place)
    output logic [1:0]  dcache_wd_size,
    output logic [31:0] x87_req_wdata,        // Registered pseudo-I/O write data
    output logic [3:0]  x87_req_be,           // P2i Lab (x87be): its byte enables, its port (data / command) and its direction, the registers'
    output logic        x87_req_data_port,
    output logic        x87_req_write,
    output logic        dcache_req_is_io,     // Request is IO space
    output logic        dcache_req_is_inta,   // Request is INTA cycle
    output logic        dcache_req_is_x87,    // Registered reserved x87 pseudo-I/O request
    output logic        dcache_req_is_vga_mem,// Physical VGA aperture
    // P2i Lab (tlbway, timing only, 2026-12-17): the same request by its class, each of its three sources (the registers, the TLB
    // cycle, the idle state's own request) classed beside the others, and the registered one's class alone; and what the caches
    // and the bus can take in this clock, so that each source knows by itself that it is accepted. The class came behind the
    // selected request and the acceptance behind the class, and then went back into each source.
    output logic        dcache_req_c,         // a request for the data cache (or a device outside the VGA aperture)
    output logic        dcache_req_v,         // a request for the VGA aperture
    output logic        dcache_rq_reg_c,      // registers only: the registered request is of the first kind
    output logic        dcache_rq_reg_v,      //   of the second
    output logic        dcache_rq_reg_wr,     //   a write
    output logic        dcache_rq_io,         //   an I/O or INTA cycle (an x87 port's too)
    output logic        dcache_rq_x87,        //   an x87 port's
    output logic        dcache_rq_tlb,        // registers only: the frame is the TLB's
    output logic [31:12] dcache_rq_tlb_frame, //   which is this one
    output logic [31:12] dcache_rq_oth_frame, // the frame of every other request
    input               dcache_rdy_rd,        // the data cache takes a read of the paging unit in this clock
    input               dcache_rdy_wr,        //   a write
    input               dcache_rdy_x,         // the bus takes the direct request shown to it
    input               dcache_rdy_xwr,       //   or the queue of posted VGA writes has room for it
    input               dcache_req_mmio,      // a device outside the VGA aperture (ENABLE_DEVICE_MMIO)
    input               dcache_rq_reg_acc,    // the registered request is accepted in this clock
    input               dcache_rq_done,       // the request in service ends in this clock
    input               dcache_rq_done_mem,   // P2i Lab (walkend): the same, for a request that is not for the x87's ports
    input               dcache_rq_end_o,      // P2i Lab (msend): dcache_rq_done but for a write that the data cache takes,
    input               dcache_wr_ready,      //   which can take one (dcache_rdy_wr before the store port)
    input               dcache_st_take,       //   unless a direct store takes the port (fast_store_valid, the latest)

    input               dcache_req_accepted,  // Demand-side request accepted this cycle
    input               dcache_req_complete,  // Demand-side request complete
    input               dcache_read_complete, // Demand-side read data is valid this cycle
    input        [31:0] dcache_rdata,         // Demand-side read data
    // P2i Lab: dcache_rdata's pieces (bus_unit: dcache_rdata = dcache_rd_sink ? FFFFFFFF :
    // dcache_rd_x87 ? dcache_rdata_x87 : dcache_rdata_normal), for the OPR_R write-back
    input               dcache_rd_sink,       // 486SX sink cycle (x87 off): reads all ones
    input               x87_sink_en,          // P2i Lab (sinkloc): ENABLE_X87 && x87_off (z486)
    input               dcache_rd_x87,        // x87 port read completes (x87_read_complete)
    input        [31:0] dcache_rdata_x87,     // x87 port read data
    input        [31:0] dcache_rdata_normal,  // cache / external read data
    input               dcache_rd_normal_done, // P2i Lab (walkrd): they are here (no write, no x87 cycle)
    input               dcache_rd_bus,         // P2i Lab (oprlate): they are the bus's (dcache_rd_din), else the cache's
    input        [31:0] dcache_rd_din,
    input        [31:0] dcache_rd_cache,

    //=========================================================================
    // PA bus to the cache unit: prefetch side
    //=========================================================================
    output logic        icache_req_valid,     // Prefetch request valid
    output logic [31:0] icache_req_phys_addr, // Prefetch physical address
    input               icache_req_accepted,  // Icache accepted request this cycle
    input               icache_req_complete,  // Icache read complete
    input       [127:0] icache_rdata,         // Icache read line

    output reg   [31:0] OPR_R,

    output reg          page_fault,        // Page fault occurred (mem/IO requests only)
    output reg   [2:0]  fault_code,        // Error code for page fault
    output reg   [31:0] cr2_out            // Faulting address (written to CR2)
);

reg                 rd_ind_active;     // BUSOP_RD_IND active (internal; demoted from output)

// Control register bits
wire pg_enable = cr0[31];   // PG - Paging enable
wire wp_enable = cr0[16];   // WP - Write protect

// Compile-time-off sim trace flags to keep hot scheduler paths free of
// per-cycle $test$plusargs overhead under Verilator.
localparam bit TRACE_MEM_EN    = 1'b0;
localparam bit TRACE_PAGING_EN = 1'b0;

reg pf_ack_toggle_r;
reg         pf_fast_pending;  // TLB-hit icache request, independent of demand FSM
wire pf_ack_bypass;
assign pf_ack_toggle = pf_ack_toggle_r ^ pf_ack_bypass;
// Every line response acknowledges through the bypass in its completion
// cycle, and the prefetcher samples pf_rdata only on an ack edge; the other
// acks (queued redirects, faults) carry no data. So the live icache line is
// the only value ever consumed, and no registered copy is kept.
assign pf_rdata = icache_rdata;

wire pf_pending  = (pf_req_toggle != pf_ack_toggle_r);

//=============================================================================
// TLB Interface
//=============================================================================
wire        tlb_hit;
wire [31:0] tlb_physical_addr;
wire        tlb_writable;
wire        tlb_user;
wire        tlb_dirty;
wire        tlb_is_vga_mem;
// Live (combinational) TLB lookup of the demand linear, used at PG_IDLE to
// precompute whether a write will post, so the post-write DLY grace at
// PG_MEM_TLB needs no combinational TLB term on the uc_exec path.
// TLB update signals (from page walker)
logic        tlb_update_valid;
logic [19:0] tlb_update_vpn;
logic [19:0] tlb_update_pfn;
logic        tlb_update_writable;
logic        tlb_update_user;
logic        tlb_update_dirty;

//=============================================================================
// State Machine
//=============================================================================
typedef enum logic [3:0] {
    PG_IDLE,
    PG_MEM_TLB,          // Registered demand-memory TLB/permission cycle
    PG_WALKING,          // Page walk in progress (mem/IO)
    PG_WALK_LOOKUP,      // Wait for lookup slot before launching walked access
    PG_CROSS_WAIT1,      // First half sent to BIU, waiting for completion
    PG_CROSS_PREP2,      // One-cycle handoff before second-half TLB work
    PG_CROSS_TLB2,       // Check TLB for second half
    PG_CROSS_WALK2,      // Page walk for second half
    PG_CROSS_LOOKUP2,    // Wait for lookup slot before second-half launch
    PG_CROSS_WAIT2,      // Second half sent to BIU, waiting for completion
    PG_PF_WALKING,       // Page walk for prefetch TLB miss
    PG_PF_LOOKUP,        // Wait for lookup slot before prefetch launch
    PG_PF_BIU_WAIT,      // Prefetch BIU read in progress
    PG_XPW_BACK          // P2i Lab (xpw): both pages of a write are good: back to the first one's lookup
} pg_state_t;

pg_state_t state;

// TLB lookup address for prefetch/walker and other registered slow paths.
wire [31:0] tlb_lookup_addr;
reg  [31:0] tlb_lookup_addr_r;
assign tlb_lookup_addr = tlb_lookup_addr_r;

wire s_idle = (state == PG_IDLE);
wire invlpg_fire = invlpg_req && invlpg_ack;
wire idle_data_req = s_idle && mem_req && !mem_servicing;
wire idle_inta_req = s_idle && mem_inta_req && !mem_servicing;
wire idle_mem_req = idle_data_req || idle_inta_req;
wire idle_mem_precheck = s_idle && mem_req_precheck && !mem_servicing;
wire idle_mem_capture = idle_mem_precheck || idle_inta_req;
// A direct VIPT miss reaches this registered demand path.  If the normal TLB
// already owns the translation, populate the sidecar so subsequent accesses
// do not repeat the slow fallback. The refill is speculative metadata, so a
// one-bit token carries it into the already-registered authoritative lookup
// cycle rather than extending the live-TLB cone into another M10K input.
// P2i Lab (tlbst, 2026-12-30, Fast core): a page that a program only writes came back into that table through a load alone. Once another page had taken its place, every
// store to it went through this unit, one clock more each (DOOM's walls: one screen page of three). A store's miss brings its page back too, but only the third one in a row
// at the same place of the table, with no look-up in between that found another page there: two pages of the same index that take turns (a copy loop) stay as they were,
// because a load's miss costs more than a store's. What is written is the main TLB's own entry, as for a load. +p2i_tlbst_off (simulation only): the former clocks.
wire tls_take;
`ifdef P2I_CORE_FAST
logic      tlbst_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tlbst_off")) tlbst_off_sim = 1'b1;
// synthesis translate_on
reg  [7:0] tls_ix_r;                                  // the place of the last store that missed
reg  [1:0] tls_n_r;                                   // how many in a row, up to two
reg        tls_lk_r;                                  // the table's output is a look-up's answer
wire       tls_same = (vipt_tlb_linear_q[19:12] == tls_ix_r);
wire       tls_miss = vipt_st_miss && idle_mem_precheck;
always_ff @(posedge clk) begin
    tls_lk_r <= vipt_preread;
    if (tls_miss)
        tls_ix_r <= vipt_tlb_linear_q[19:12];
    if (!reset_n)
        tls_n_r <= 2'd0;
    else if (tls_miss)
        tls_n_r <= !tls_same ? 2'd1 : {tls_n_r[1] || tls_n_r[0], !tls_n_r[1] && !tls_n_r[0]};       // 0, 1, 2, 2
    else if (tls_lk_r && vipt_tlb_hit && tls_same)
        tls_n_r <= 2'd0;
end
assign tls_take = tls_miss && tls_same && tls_n_r[1] && !tlbst_off_sim;
// synthesis translate_off
longint p2i_tls_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (tls_miss) p2i_tls_n[0] <= p2i_tls_n[0] + 1;
    if (tls_take) p2i_tls_n[1] <= p2i_tls_n[1] + 1;
    if (!tls_miss && tls_lk_r && vipt_tlb_hit && tls_same && (tls_n_r != 2'd0)) p2i_tls_n[2] <= p2i_tls_n[2] + 1;
end
final $display("[paging] tlbst coverage: clocks of a store whose page is not in the second table %0d, pages brought back by one %0d, counts ended by another page's look-up %0d", p2i_tls_n[0],
               p2i_tls_n[1], p2i_tls_n[2]);
// synthesis translate_on
`else
assign tls_take = 1'b0;
`endif
wire vipt_refill_capture = (vipt_fallback || tls_take) && idle_mem_precheck && pg_enable &&
                           live_valid;
reg vipt_refill_pending_r;
reg fast_path_pending; // A fast-path BIU request is in flight
wire vipt_refill_valid = vipt_refill_pending_r && tlb_hit;

always_ff @(posedge clk) begin
    if (!reset_n || cr3_write || invlpg_fire) begin
        vipt_refill_pending_r <= 1'b0;
    end else begin
        vipt_refill_pending_r <= vipt_refill_capture;
    end
end
wire idle_pf_req = s_idle && pf_pending && !fast_path_pending && !pf_fast_pending;

reg        req_is_write;     // (P2i Lab, tlbway: declared here, in front of the TLB that uses them)
reg [1:0]  req_cpl;
wire       tlb_ok_mem;       // P2i Lab (tlbway): the TLB allows the registered request: ordinary memory,
wire       tlb_ok_vga;       //   the VGA aperture;
wire       tlb_refused;      // it holds the page and refuses the request;
wire       tlb_ok_pf;        // it holds the prefetch's page and allows it
paging_tlb tlb_inst (
    .clk            (clk),
    .reset_n        (reset_n),
    .ramin          (ramin),                 // P2i Lab (ramin)
    .linear_addr    (tlb_lookup_addr),
    .hit            (tlb_hit),
    .physical_addr  (tlb_physical_addr),
    .writable       (tlb_writable),
    .user           (tlb_user),
    .dirty          (tlb_dirty),
    .is_vga_mem     (tlb_is_vga_mem),
    .req_user       (req_cpl == 2'd3),       // P2i Lab (tlbway)
    .req_write      (req_is_write),
    .req_wp         (wp_enable),
    .pf_at_user     (pf_cpl == 2'd3),
    .ok_mem         (tlb_ok_mem),
    .ok_vga         (tlb_ok_vga),
    .refused        (tlb_refused),
    .ok_pf          (tlb_ok_pf),
    .vipt_preread   (vipt_preread),
    .vipt_linear_addr(vipt_linear_addr),
    .vipt_hit       (vipt_tlb_hit),
    .vipt_physical_addr(vipt_tlb_phys_addr),
    .vipt_pfn_addr  (vipt_tlb_pfn_addr),     // P2i Lab (tlbsel)
    .vipt_linear_q  (vipt_tlb_linear_q),
    .vipt_writable  (vipt_tlb_writable),
    .vipt_user      (vipt_tlb_user),
    .vipt_dirty     (vipt_tlb_dirty),
    .vipt_is_vga_mem(vipt_tlb_is_vga_mem),
    .vipt_raw       (vipt_tlb_raw),          // P2i Lab (xhit)
    .vipt_refill_valid(vipt_refill_valid),
    .vipt_refill_linear(tlb_lookup_addr_r),
    .vipt_refill_pfn(tlb_physical_addr[31:12]),
    .vipt_refill_writable(tlb_writable),
    .vipt_refill_user(tlb_user),
    .vipt_refill_dirty(tlb_dirty),
    .update_valid   (tlb_update_valid),
    .update_vpn     (tlb_update_vpn),
    .update_pfn     (tlb_update_pfn),
    .update_writable(tlb_update_writable),
    .update_user    (tlb_update_user),
    .update_dirty   (tlb_update_dirty),
    .invalidate_all (cr3_write),
    .invalidate_page(invlpg_fire),
    .invalidate_vpn (invlpg_linear[31:12])
);

//=============================================================================
// Page Walker Interface
//=============================================================================
logic       walk_request;
wire        walk_done;
wire        walk_fault;
wire        walk_old;                  // P2i Lab (cr3walk): the walk began before the last load of CR3 or switch of paging (paging_walker.sv)
wire [2:0]  walk_fault_code;
wire [19:0] walk_result_pfn;
wire        walk_result_writable;
wire        walk_result_user;
wire        walk_result_dirty;

wire        walker_mem_rd;
wire        walker_mem_wr;
wire [31:0] walker_mem_addr;
wire [31:0] walker_mem_wdata;
`ifdef P2I_CORE_FAST
assign walker_wr = walker_mem_wr;
`endif

reg        mem_accepted_r;
reg        dcache_req_valid_r;
reg [31:0] dcache_req_phys_addr_r;
reg        dcache_req_write_r;
reg [3:0]  dcache_req_be_r;
// P2i Lab (space, 2026-12-23): +p2i_pgsp_break=N (simulation only): broken versions for the checks of this file's space changes, which say
// which number is theirs
logic [3:0] pgsp_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pgsp_break=%d", pgsp_break_sim)) pgsp_break_sim = 4'd0;
reg [31:0] dcache_req_wdata_r;                                    // (pgwd, below: the former register, for the check)
// synthesis translate_on
// P2i Lab (xraw, timing only, 2026-12-17): the data of an OUT as they came, with their offset and size; their bytes are placed
// behind the register. The first half of an OUT across a double word comes from here too (a double word is placed by its
// offset, a word at offset 3 alike). See mem_wdata in z486.sv.
reg [31:0] dcache_io_raw_r;
reg [1:0]  dcache_io_off_r, dcache_io_size_r;
logic [1:0] xraw_break_sim = 2'd0;   // +p2i_xraw_break=2 (z486.sv)
// synthesis translate_off
initial if (!$value$plusargs("p2i_xraw_break=%d", xraw_break_sim)) xraw_break_sim = 2'd0;
// synthesis translate_on
// synthesis translate_off
wire [31:0] dcache_io_wdata = (xraw_break_sim == 2'd2)   ? dcache_io_raw_r :                                      // (pgwd: for the checks)
                              (dcache_io_size_r == 2'd2) ? split_write_first(dcache_io_raw_r, dcache_io_off_r, 2'd2)
                                                         : shift_write_data(dcache_io_raw_r, dcache_io_size_r, dcache_io_off_r);
// synthesis translate_on
reg        dcache_io_wdata_valid_r;
reg        dcache_req_is_io_r;
reg        dcache_req_is_inta_r;
reg        dcache_req_is_x87_r;
reg        icache_req_valid_r;
reg [31:0] icache_req_phys_addr_r;

// Walker bus read/write tracking: prevents re-emission while op is in flight
reg walk_biu_pending;
assign invlpg_ack = s_idle && !walk_biu_pending;
wire walker_feed_ready = dcache_rq_done_mem && walk_biu_pending;   // P2i Lab (tlbway): a walk's requests are registered ones
// P2i Lab (walkrd, timing only, 2026-12-17): a page entry's read ends with the cache's or the bus's own answer.
// dcache_req_complete also holds the ends of writes and x87 cycles, taken from the request that the paging unit
// shows now, which comes from the TLB in PG_MEM_TLB: that cone stood in front of the walker's pde and pte
// registers and of the table entry's request, though a walk never overlaps it. The entry's data leave out the x87
// port and the sink for the same reason. Check "P2I WALKRD" (simulation, below). +p2i_walkrd_break=1 (simulation
// only, a broken version for it): a read ends a clock too soon, with its request's acceptance.
logic [3:0] walkrd_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_walkrd_break=%d", walkrd_break_sim)) walkrd_break_sim = 4'd0;
// synthesis translate_on
wire walker_rd_ready = (dcache_rd_normal_done || ((walkrd_break_sim == 4'd1) && dcache_req_accepted)) && walk_biu_pending;
// Walker states are mutually exclusive with the PG_IDLE/PG_MEM_TLB
// combinational request paths. Only a retained registered request can block
// walker issue; consulting dcache_req_valid needlessly feeds live TLB results
// back into the walker request registers.
wire walker_issue_ready = (walker_mem_rd || walker_mem_wr) &&
                          !walk_biu_pending && !dcache_req_valid_r;

// P2i Lab (walkq, the Fast core only, 2026-12-16): a shorter page walk (paging_walker's header). Here:
// a demand access that misses the TLB (PG_MEM_TLB) puts the directory entry's read into the request
// registers on that edge, two clocks sooner, and the table entry's read follows the directory entry's
// data (walker_chain). The address register takes the cache's data in every clock of the wait
// (walker_ahead, registered terms only: the request before it has been accepted), so the late
// completion and the entry's Present bit only set the two valid bits.
`ifdef P2I_CORE_FAST
localparam bit WALKQ = 1'b1;
`else
localparam bit WALKQ = 1'b0;
`endif
logic       walkq_off_sim = 1'b0;
logic [3:0] walkq_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_walkq_off")) walkq_off_sim = 1'b1;
    if (!$value$plusargs("p2i_walkq_break=%d", walkq_break_sim)) walkq_break_sim = 4'd0;
end
// synthesis translate_on
wire        walkq = WALKQ && !walkq_off_sim;
wire        walker_chain_wait;
wire [9:0]  walker_chain_index;
wire        walker_ahead = walker_chain_wait && !dcache_req_valid_r;
wire        walker_chain = walker_chain_wait && dcache_rd_normal_done && dcache_rdata_normal[PTE_P];   // (walkrd)
wire [31:0] walkq_pde_addr = {(walkq_break_sim == 4'd4) ? 20'd0 : cr3[31:12], tlb_lookup_addr_r[31:22], 2'b00};

// P2i Lab (cr3walk): paging_walker.sv
reg         pg_was_r;
always_ff @(posedge clk) pg_was_r <= reset_n && pg_enable;
logic [1:0] cr3walk_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_cr3walk_break=%d", cr3walk_break_sim)) cr3walk_break_sim = 2'd0;
longint p2i_cw_n = 0, p2i_cw_f = 0;
always @(posedge clk) if (reset_n) begin
    if (tlb_update_valid && (walker_inst.saved_cr3 !== cr3) && !walker_inst.cr3walk_off_sim)
        $fatal(1, "P2I CR3WALK MISMATCH: page %05x of the tables at %08x enters the TLB, CR3 is %08x", tlb_lookup_addr[31:12], walker_inst.saved_cr3, cr3);
    if ((state == PG_PF_WALKING) && walk_done && walk_fault && !walk_old && !pg_enable && !pf_redirect_queued && !walker_inst.cr3walk_off_sim)
        $fatal(1, "P2I CR3WALK MISMATCH: the tables refuse the prefetch's page %05x though paging is off", tlb_lookup_addr[31:12]);
    if (walk_done && walk_old) begin p2i_cw_n <= p2i_cw_n + 1; if (walk_fault) p2i_cw_f <= p2i_cw_f + 1; end
end
final if (p2i_cw_n > 0) $display("[paging_unit] cr3walk coverage: walks of former tables %0d, refusals %0d", p2i_cw_n, p2i_cw_f);
// synthesis translate_on

paging_walker #(.WALKQ(WALKQ)) walker_inst (
    .clk            (clk),
    .reset_n        (reset_n),
    .walk_request   (walk_request),
    .linear_addr    (tlb_lookup_addr),
    .is_write       (req_is_write),
    .cpl            (req_cpl),
    .cr3            (cr3),
    .wp_enable      (wp_enable),
    .walk_done      (walk_done),
    .walk_fault     (walk_fault),
    .fault_code     (walk_fault_code),
    .result_pfn     (walk_result_pfn),
    .result_writable(walk_result_writable),
    .result_user    (walk_result_user),
    .result_dirty   (walk_result_dirty),
    .mem_rd         (walker_mem_rd),
    .mem_wr         (walker_mem_wr),
    .mem_addr       (walker_mem_addr),
    .mem_wdata      (walker_mem_wdata),
    .mem_data       (dcache_rdata_normal),         // P2i Lab (walkrd)
    .mem_ready      (walker_feed_ready),
    .mem_rd_ready   (walker_rd_ready),
    .mem_pending    (walk_biu_pending),
    .chain_wait     (walker_chain_wait),
    .chain_index    (walker_chain_index),
    .tables_new     (cr3_write || (pg_enable != pg_was_r)),    // P2i Lab (cr3walk)
    .pg_new         (pg_enable != pg_was_r),
    .walk_old       (walk_old)
);

// synthesis translate_off
// P2i Lab (walkrd): while a page entry's read is on its way (opr_is_walk_r, not a write), every end is a read's end
// and the data are the cache's or the bus's.
always @(posedge clk)
    if (reset_n && walk_biu_pending && !walker_mem_wr &&
        ((walker_rd_ready !== walker_feed_ready) ||
         (walker_feed_ready && (dcache_rdata !== dcache_rdata_normal))))
        $fatal(1, "P2I WALKRD MISMATCH: read end %b, request end %b, data %08x / %08x (write %b x87 %b sink %b)",
               walker_rd_ready, walker_feed_ready, dcache_rdata_normal, dcache_rdata, dcache_req_write, dcache_rd_x87, dcache_rd_sink);
// synthesis translate_on

// Permission Checking
wire slow_is_user_mode = (req_cpl == 2'd3);
wire slow_tlb_user_ok = !slow_is_user_mode || tlb_user;
wire slow_tlb_write_ok = !req_is_write || tlb_writable || (!slow_is_user_mode && !wp_enable);
wire slow_tlb_access_ok = slow_tlb_user_ok && slow_tlb_write_ok;

// A write posts in its request cycle only without paging. With paging it
// takes the registered lookup: the TLB has one port, as on the i486. (A store
// whose page the sidecar holds already takes the direct store route.)
wire live_store_posts = !pg_enable;
reg  write_will_post; // registered live_store_posts, valid in the PG_MEM_TLB cycle

// Prefetch is always a read at the current CPL, so only the U/S check matters.
wire pf_tlb_user_ok = (pf_cpl != 2'd3) || tlb_user;

reg [31:0] req_linear;       // Linear address
wire [1:0] req_op_size = dcache_io_size_r;      // Operand size   (pgwd: taken in the same clock as the request)
//  req_is_write declared above (forward declaration for Gowin)
// synthesis translate_off
reg [31:0] req_wdata;        // Write data   (pgwd: the former registers, for the check)
reg [1:0]  p2i_pw_size, p2i_pw_off;
// synthesis translate_on
//  req_cpl declared above (forward declaration for Gowin)
wire [1:0] req_offset = dcache_io_off_r;        // Address offset [1:0]   (pgwd)
reg        req_check_only;   // CW: check write only, no bus write

// Crossing detection (from latched values)
reg        req_crossing;     // Current request crosses DWORD boundary

// Second half tracking
reg [31:0] req_linear2;      // Second half linear address (next page start)
reg        req_is_io;        // IO request (for IO crossing path)

// CR2 register
reg [31:0] cr2_reg;
assign cr2_out = cr2_reg;

reg [1:0]  opr_offset_r;     // OPR_R byte lane offset
reg [1:0]  opr_bytes_r;      // Number of bytes - 1
reg        opr_is_write_r;   // Is write (no OPR_R update on writes)
reg        opr_suppress_r;  // Suppress OPR_R update (INTA first cycle)
reg [1:0]  opr_phys_low_r;   // Physical address [1:0] for byte extraction
reg        opr_is_walk_r;    // Is walker request (no OPR_R)

// PIPT cache completion is deliberately registered through mem_servicing clear.
// Do not feed cache response/tag-compare timing back into the microsequencer.
assign mem_complete_now = 1'b0;
assign mem_read_complete = dcache_read_complete && !opr_is_walk_r &&
                           !opr_is_write_r && !opr_suppress_r;

`Z486_KEEP_NODE wire pf_wait_done = (state == PG_PF_BIU_WAIT) && icache_req_complete;       // P2i Lab (acklast)
assign pf_ack_bypass = ((state == PG_PF_BIU_WAIT) || pf_fast_pending) &&
                       icache_req_complete;

wire idle_mem_crossing = mem_crossing;       // P2i Lab (crossel): from z486.sv, checked there
wire idle_io_crossing = mem_is_io && idle_mem_crossing;
// P2i Lab (xpw, 2026-12-22): a write whose operand goes on in the next page first looks at both pages, as a check-only request does, and
// is made afterwards. Its first half was written before the second page was looked at: when that page refused (read only, or not there),
// the instruction started again behind the page fault and read its own first half back. A read-modify-write then changed those bytes
// twice (ADD, INC, XCHG ... on a page that is copied when it is written), and so did a MOVS onto itself. Found by the random programs
// that also run on the PC's own processor (tests/p2i/p2i_xpw).
// +p2i_xpw_break (simulation only, a broken version for the check "P2I XPW"): no look.
reg  xpw_ok_r;                      // the look is over: both pages take the write
logic xpw_break_sim = 1'b0;
// synthesis translate_off
initial xpw_break_sim = $test$plusargs("p2i_xpw_break");
// synthesis translate_on
wire xpw_look = req_is_write && req_crossing && (req_linear2[12] ^ req_linear[12]) && pg_enable && !xpw_ok_r && !xpw_break_sim;
wire req_look = req_check_only || xpw_look;
// P2i Lab: one pulse per data access that crosses a doubleword boundary: the one-cycle
// handoff between its halves. Port I/O and check-only requests are not memory operands.
assign mem_cross_event = (state == PG_CROSS_PREP2) && !req_is_io && !req_look;
wire [31:0] idle_request_linear = idle_inta_req ? mem_inta_addr : linear_addr;
wire idle_x87_io_req = mem_is_io &&
                       (idle_request_linear[31:3] == 29'h1000_001f) &&
                       (idle_request_linear[1:0] == 2'b00);
wire cache_lookup_granted = 1'b1;
wire idle_mem_ready = s_idle && !mem_servicing;
assign demand_idle = idle_mem_ready;
wire req_tlb_dirty_ok = !req_is_write || tlb_dirty;
wire req_can_translate = !pg_enable || tlb_ok_mem || tlb_ok_vga;     // P2i Lab (tlbway): hit, rights and D bit, way by way
// P2i Lab (cwx2): the second half of a crossing request is in the next page: req_linear2 =
// {req_linear[31:2] + 1, 2'b00} carries into bit 12 only from a page's last doubleword.
wire req_cross_page = req_linear2[12] ^ req_linear[12];
wire req_perm_fault = pg_enable && tlb_refused;                       // (tlbway)
wire [31:0] req_mem_phys = pg_enable ? {tlb_physical_addr[31:12], req_linear[11:0]} : req_linear;
wire req_mem_dcache_candidate = (state == PG_MEM_TLB) && req_can_translate &&
                                !req_perm_fault && !req_look &&
                                cache_lookup_granted;
// P2i Lab (tlbway): the request of the TLB cycle is accepted by the data cache or, in the VGA aperture, by the bus: what they can
// take does not depend on it. A write ends when it is accepted.
wire rq_tlb     = (state == PG_MEM_TLB) && !req_look;                 // (xpw)
wire rq_lin_dev = is_device_page(req_linear[31:12], ramin);
wire rq_rdy_v   = req_is_write ? dcache_rdy_xwr : dcache_rdy_x;
wire rq_rdy_c   = dcache_req_mmio ? dcache_rdy_x : req_is_write ? dcache_rdy_wr : dcache_rdy_rd;
wire req_mem_dcache_accept = rq_tlb && (pg_enable ? ((tlb_ok_mem && rq_rdy_c) || (tlb_ok_vga && rq_rdy_v))
                                                  : (rq_lin_dev ? rq_rdy_v : rq_rdy_c));

wire req_mem_posted_done = req_mem_dcache_accept && req_is_write;
assign mem_write_dly_grace = (state == PG_MEM_TLB) && req_is_write && write_will_post && !req_crossing;
// Fault-capable window of a demand write (see the port comment).  States
// after translation succeeds (WALK_LOOKUP, CROSS_LOOKUP2/WAIT2, IDLE with
// fast_path_pending) cannot fault and are excluded.
assign mem_write_wait = req_is_write && !mem_write_dly_grace &&
                        (state == PG_MEM_TLB   || state == PG_WALKING     ||
                         state == PG_CROSS_WAIT1 || state == PG_CROSS_PREP2 ||
                         state == PG_CROSS_TLB2  || state == PG_CROSS_WALK2 || state == PG_XPW_BACK);
wire posted_write_isw = (state == PG_MEM_TLB) ? req_is_write : dcache_req_write_r;
wire dcache_posted_write_done = (dcache_req_valid_r || req_mem_dcache_candidate) &&
                                posted_write_isw && dcache_req_accepted && dcache_req_complete;
wire cross2_tlb_dirty_ok = !req_is_write || tlb_dirty;
wire cross2_can_translate = !pg_enable || (tlb_hit && slow_tlb_access_ok && cross2_tlb_dirty_ok);
// P2i Lab (tlbrw, a correction, both cores, 2026-12-28): not in the clock behind a walk. The TLB's small memories are written at the walk's end, and the word
// is not good yet in the clock behind that edge (paging_tlb.sv; no timing analysis looks at it). A flush during the prefetch's own walk queues the new line, which
// is asked for in that very clock, often in the same page: it took its physical address, and the kept page pf_xlat_pfn, from a word that was just being
// written. Now it loads the lookup address again and looks one clock later. (The walk's states, from registers: any walk, whether it wrote or not.)
// +p2i_tlbrw_break=1 (simulation only, a broken version for the check "P2I TLBRW"): it does not wait.
logic [1:0] tlbrw_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_tlbrw_break=%d", tlbrw_break_sim)) tlbrw_break_sim = 2'd0;
// synthesis translate_on
reg  walk_was_r;
always_ff @(posedge clk)
    walk_was_r <= (state == PG_WALKING) || (state == PG_CROSS_WALK2) || (state == PG_PF_WALKING);
wire pf_tlb_match = !pg_enable || ((tlb_lookup_addr_r[31:12] == pf_linear_addr[31:12]) && !(walk_was_r && (tlbrw_break_sim != 2'd1)));
// Last prefetch translation. A demand capture reloads the shared registered
// lookup address; this one-entry copy keeps code fetch translating in one
// cycle meanwhile. Like the sidecar, it may outlive the four-way entry until
// INVLPG or a CR3 write.
reg        pf_xlat_valid;
reg [19:0] pf_xlat_vpn;
reg [19:0] pf_xlat_pfn;
reg        pf_xlat_user;
wire pf_xlat_hit = !fast_off && pf_xlat_valid && (pf_xlat_vpn == pf_linear_addr[31:12]) &&
                   ((pf_cpl != 2'd3) || pf_xlat_user);
wire fast_pf_candidate = idle_pf_req && cache_lookup_granted &&
                         (!pg_enable || pf_xlat_hit ||
                          (pf_tlb_match && tlb_ok_pf));              // (tlbway)
wire [31:0] fast_pf_phys = !pg_enable ? pf_linear_addr :
                           pf_xlat_hit ? {pf_xlat_pfn, pf_linear_addr[11:0]} :
                                         {tlb_physical_addr[31:12], pf_linear_addr[11:0]};

always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        pf_xlat_valid <= 1'b0;
        pf_xlat_vpn <= 20'd0;
        pf_xlat_pfn <= 20'd0;
        pf_xlat_user <= 1'b0;
    end else if (cr3_write || invlpg_fire) begin
        pf_xlat_valid <= 1'b0;
    end else if (pg_enable && idle_pf_req && pf_tlb_match && tlb_hit) begin
        pf_xlat_valid <= 1'b1;
        pf_xlat_vpn <= pf_linear_addr[31:12];
        pf_xlat_pfn <= tlb_physical_addr[31:12];
        pf_xlat_user <= tlb_user;
    end
end

// synthesis translate_off
// "P2I TLBRW" (tlbrw): who looks at the TLB in the clock behind the write of the very word that stands at its read port. Counted: the fetches that waited.
longint p2i_trw_n = 0, p2i_trw_w = 0, p2i_trw_f = 0, p2i_trw_c = 0;
always @(posedge clk) if (reset_n && pg_enable) begin
    if (tlb_inst.p2i_rw_we_r != 4'd0) p2i_trw_n <= p2i_trw_n + 1;
    if (tlb_inst.p2i_rw_soon != 4'd0) begin
        p2i_trw_w <= p2i_trw_w + 1;
        if (idle_pf_req && (tlb_lookup_addr_r[31:12] == pf_linear_addr[31:12])) p2i_trw_f <= p2i_trw_f + 1;
        if ((state == PG_CROSS_PREP2) && req_check_only) p2i_trw_c <= p2i_trw_c + 1;
        if (idle_pf_req && pf_tlb_match)
            $fatal(1, "P2I TLBRW MISMATCH: a code fetch of %08x looks at the TLB in the clock behind the write of its word", pf_linear_addr);
        if ((state == PG_MEM_TLB) || ((state == PG_CROSS_TLB2) && !req_is_io))
            $fatal(1, "P2I TLBRW MISMATCH: a data request of %08x looks at the TLB in the clock behind the write of its word (state %0d)", req_linear, state);
        if (vipt_refill_pending_r)
            $fatal(1, "P2I TLBRW MISMATCH: the second table takes the TLB's word of %08x in the clock behind its write", tlb_lookup_addr_r);
    end
end
final $display("[paging_unit] tlbrw coverage: TLB writes %0d, the same word at the read port in the clock behind %0d, a code fetch of that page waited %0d, a check's second half waited %0d",
               p2i_trw_n, p2i_trw_w, p2i_trw_f, p2i_trw_c);
// synthesis translate_on
assign mem_accepted = mem_accepted_r || idle_mem_ready;
logic      pgcap_break_sim = 1'b0;               // (pgcap)
// synthesis translate_off
initial if ($test$plusargs("p2i_pgcap_break")) pgcap_break_sim = 1'b1;
// "P2I PGCAP": a refused fetch's address and code as the former statement took them; an accepted I/O across a double word is no x87 port
reg  [34:0] p2i_pgc_ref;
reg         p2i_pgc_v = 1'b0, p2i_pgc_x = 1'b0;
longint     p2i_pgc_n = 0, p2i_pgc_xn = 0;
always @(posedge clk) begin
    p2i_pgc_v <= reset_n && (state == PG_IDLE) && idle_pf_req && !idle_mem_capture && !fast_pf_candidate && pg_enable && pf_tlb_match && tlb_hit;
    p2i_pgc_ref <= {(pf_cpl == 2'd3), 1'b0, 1'b1, pf_linear_addr};
    p2i_pgc_x <= reset_n && (state == PG_IDLE) && idle_mem_req && mem_is_io && idle_io_crossing;
    if (reset_n && p2i_pgc_v) p2i_pgc_n <= p2i_pgc_n + 1;
    if (reset_n && p2i_pgc_x) p2i_pgc_xn <= p2i_pgc_xn + 1;
    if (reset_n && p2i_pgc_v && (!pf_fault || ({pf_fault_code, pf_fault_addr} !== p2i_pgc_ref)))
        $fatal(1, "P2I PGCAP MISMATCH: a refused fetch: fault %b, code %b address %08x, before %b %08x", pf_fault, pf_fault_code, pf_fault_addr,
               p2i_pgc_ref[34:32], p2i_pgc_ref[31:0]);
    if (reset_n && p2i_pgc_x && dcache_req_is_x87_r)
        $fatal(1, "P2I PGCAP MISMATCH: an I/O across a double word taken for an x87 port at %08x", dcache_req_phys_addr_r);
end
final $display("[paging_unit] pgcap coverage: refused code fetches %0d, I/O across a double word %0d", p2i_pgc_n, p2i_pgc_xn);
// synthesis translate_on
wire        req_mem_present    = (state == PG_MEM_TLB);

wire        early_wr_idx_drive = idle_data_req && mem_write && !mem_is_io;
wire        early_wr_present   = early_wr_idx_drive && !mem_wr_crossing &&       // P2i Lab (crossel)
                                 !mem_check_only && live_store_posts;
// Only a write that can actually post owns the live write-data input. Keeping
// mere request intent out of this select prevents a faulting/missing live
// translation from coupling into an older registered direct request.
// P2i Lab (stdat, timing only, 2026-12-17): the live write data no longer pass here: dcache_wd_live tells the request registers
// of the data cache and of the bus to take mem_wdata itself, and they place its bytes behind them. It needs registers only: a
// live write needs the idle state with no request in service, in which no request register is in use and no translation runs.
// Check "P2I STDAT" (simulation, below).
assign dcache_wd_live = !dcache_req_valid_r && !req_mem_present;
assign dcache_wd_off  = linear_addr[1:0];
assign dcache_wd_size = mem_op_size;
wire        early_idx_drive    = early_wr_idx_drive;
// An early write needs paging off, so its physical address is its linear
// address; a pretranslated read carries its own registered physical address.
wire [31:0] early_phys         = linear_addr;
wire        req_is_vga_mem     = pg_enable ? tlb_is_vga_mem
                                           : is_device_page(req_linear[31:12], ramin);
// P2i Lab (tlbway): each of the idle state's two requests with its own class: mem_req, the late one, last
wire        rq_idle1           = s_idle && !mem_servicing;
wire        rq_ewr1            = rq_idle1 && mem_write && !mem_is_io && !mem_wr_crossing && !mem_check_only && live_store_posts;
wire        rq_pre1            = rq_idle1 && pretrans_valid && !mem_write && !mem_is_io && !idle_mem_crossing;
// P2i Lab (ewrdev, timing only, 2026-12-20): a live write is always the microcode word's own (no read of a load's slow path, of a microcode
// read or of the x87 writes): whether its page is the VGA aperture's is told from the word's address itself (wr_linear), not behind the
// choice between the owners of a request, one gate and one wire over the chip in front of the caches' request and of the stall. Check
// "P2I EWRDEV MISMATCH". +p2i_ewrdev_break (simulation only, a broken version for it): no write goes to the aperture.
logic       ewrdev_break_sim = 1'b0;
wire        rq_ewr_dev         = is_device_page(wr_linear, ramin) && !ewrdev_break_sim;
// synthesis translate_off
initial if ($test$plusargs("p2i_ewrdev_break")) ewrdev_break_sim = 1'b1;
longint p2i_ewd_n = 0, p2i_ewd_v = 0;
always @(posedge clk)
    if (reset_n && mem_req && rq_ewr1) begin
        p2i_ewd_n <= p2i_ewd_n + 1;
        if (rq_ewr_dev) p2i_ewd_v <= p2i_ewd_v + 1;
        if ((wr_linear !== linear_addr[31:12]) || (rq_ewr_dev !== is_device_page(linear_addr[31:12], ramin)))
            $fatal(1, "P2I EWRDEV MISMATCH: a write to page %05x (VGA %b), before %05x", wr_linear, rq_ewr_dev, linear_addr[31:12]);
    end
final $display("[paging_unit] ewrdev coverage: clocks with a live write asked %0d, in the VGA aperture %0d", p2i_ewd_n, p2i_ewd_v);
// synthesis translate_on
wire        rq_pre_dev         = is_device_page(pretrans_phys[31:12], ramin);
wire        early_wr_accept    = mem_req && rq_ewr1 && (rq_ewr_dev ? dcache_rdy_xwr : dcache_req_mmio ? dcache_rdy_x : dcache_rdy_wr);
// A read whose probe-path resolve found a TLB hit but no line presents its
// registered physical address directly: no translation cycle.
wire        pretrans_present   = idle_data_req && pretrans_valid && !mem_write &&
                                 !mem_is_io && !idle_mem_crossing;
wire        pretrans_accept    = mem_req && rq_pre1 && ((rq_pre_dev || dcache_req_mmio) ? dcache_rdy_x : dcache_rdy_rd);   // (tlbway)
wire        early_present      = early_wr_present || pretrans_present;

assign dcache_req_valid = dcache_req_valid_r || req_mem_dcache_candidate || early_present;
// P2i Lab (reqoff, 2026-12-06): the request address as a Shannon expansion on mem_req, its late
// input (z486's mem_req_to_paging carries !gp_fault_trigger, the segment limit check). The old
// chain's selects pretrans_present, early_present and early_idx_drive are idle_data_req (= s_idle
// && mem_req && !mem_servicing) AND terms without mem_req, so with mem_req = 0 all three are 0 and
// the address is the last two legs (ro_frame0 / ro_off0), and with mem_req = 1 they are the same
// terms with s_idle && !mem_servicing in place of idle_data_req (ro_frame1 / ro_off1). mem_req picks
// one last, so the limit check reaches the cache request address through one select instead of the
// priority chain (zt-s1's worst CPU path, -6.396 ns: exec_ind_r -> pm_limit_fault ->
// gp_fault_trigger -> early_wr_idx_drive -> dcache_req_preread_offset[11] -> cache_unit
// dcache_cpu_addr -> l1_cache req_addr_r / req_addr_patch_r). The mem_req = 1 legs are kept nodes,
// so that Quartus does not fold mem_req back into the chain. Check REQOFF (at the end of the module)
// against the old chain on every edge; +p2i_reqoff_break=1 (simulation only, a broken version for
// that check): the mem_req = 1 legs without the pretranslated read.
logic [3:0] reqoff_break_sim = 4'd0;
logic       reqadr_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_reqadr_break=1")) reqadr_break_sim = 1'b1;
initial if (!$value$plusargs("p2i_reqoff_break=%d", reqoff_break_sim)) reqoff_break_sim = 4'd0;
// synthesis translate_on
wire ro_idle1  = s_idle && !mem_servicing;
wire [19:0] ro_frame0 = req_mem_present ? req_linear[31:12] : dcache_req_phys_addr_r[31:12];      // (tlbway: without the TLB's)
wire [11:0] ro_off0   = req_mem_present ? req_linear[11:0] : dcache_req_phys_addr_r[11:0];
// P2i Lab (reqadr, timing only, 2026-12-17): which address an idle unit's request has no longer waits for whether there is one, nor for
// whether it writes, crosses or only checks (behind the microcode word and the operand's size): a request that goes to the cache
// or the bus in its own clock is a read already translated (pretrans_phys) or a write without paging (its linear address), and
// idle_req_addr (z486.sv) is the one or the other by which unit's request is waiting, registers alone. Without a request nobody
// looks at the address. The unit's own registers own it while a request of theirs is there. Checks REQOFF (at the end of the
// module: the former address whenever there is a request or the cache's read port is asked for) and "P2I REQADR" (the two
// requests of registers never wait together). +p2i_reqadr_break=1 (simulation only, a broken version for REQOFF, as
// +p2i_reqoff_break=1): a translated read takes the former request's.
wire ro_own    = ro_idle1 && !dcache_req_valid_r;
`Z486_KEEP_NODE wire [31:0] ro_addr = (ro_own && !((reqadr_break_sim || (reqoff_break_sim == 4'd1)) && pretrans_valid)) ? idle_req_addr
                                             : {ro_frame0, ro_off0};
// P2i Lab (tlbway): the TLB's frame comes last. Its cycle excludes the idle state's two requests, so it stands beside them.
assign dcache_rq_tlb       = req_mem_present && pg_enable;
assign dcache_rq_tlb_frame = tlb_physical_addr[31:12];
assign dcache_rq_oth_frame = ro_addr[31:12];                                                      // (reqadr)
wire [19:0] dcache_req_frame  = dcache_rq_tlb ? dcache_rq_tlb_frame : dcache_rq_oth_frame;
wire [11:0] dcache_req_offset = ro_addr[11:0];
assign dcache_req_phys_addr = {dcache_req_frame, dcache_req_offset};
assign dcache_req_preread_offset = dcache_req_offset;
// Conservatively reserve the preread port for any registered demand request.
// IO-like requests do not consume the cache, but retaining that distinction
// here only lengthens the arbitration cone and cannot improve demand latency.
assign dcache_req_preread_priority = early_idx_drive || pretrans_present || req_mem_present ||
                                     dcache_req_valid_r;
// (P2i Lab, tlbway: no request, or a pretranslated read: 0)
assign dcache_req_write = (mem_req && rq_ewr1) || (req_mem_present ? req_is_write : (dcache_req_write_r && dcache_req_valid_r));
assign dcache_req_be = early_present ? mem_be :
                       req_mem_present ?
                       (req_crossing ? calc_be_first(req_op_size, req_offset) :
                                       calc_be(req_op_size, req_offset)) :
                       dcache_req_be_r;
// P2i Lab (pgwd, space only, 2026-12-23): ONE REGISTER AND ONE PLACER FOR THE DATA OF EVERY REQUEST OF THIS UNIT. The registers of an OUT's data
// (iocap, below) take the word's data, offset and size in every idle clock without a request in service, so in the one in which any request is
// taken, and keep them until its end. A write to memory had the data a second time, and the bytes that go out a third time, placed.
// Whatever goes out is the data turned by the offset, cut to the enabled bytes: a whole operand, the first half of one across two double
// words, or its second half. A walk's entry comes from the walker, which holds it until its write has ended. Between requests nobody looks
// (dcache_wd_live). Check "P2I PGWD" (simulation: the former registers, all 32 bits). +p2i_pgsp_break=N (simulation only, broken versions
// for it): 1, a walk writes the operand's data into its entry; 2, the bytes that are not enabled are not cleared.
wire [1:0]  pw_off = (xraw_break_sim == 2'd2) ? 2'd0 : dcache_io_off_r;
wire [31:0] pw_rot = pw_off[1] ? (pw_off[0] ? {dcache_io_raw_r[7:0],  dcache_io_raw_r[31:8]}  : {dcache_io_raw_r[15:0], dcache_io_raw_r[31:16]})
                               : (pw_off[0] ? {dcache_io_raw_r[23:0], dcache_io_raw_r[31:24]} : dcache_io_raw_r);
wire [3:0]  pw_be  = (req_mem_present ? (req_crossing ? calc_be_first(req_op_size, req_offset) : calc_be(req_op_size, req_offset))
                                      : dcache_req_be_r) | {4{pgsp_break_sim == 4'd2}};
wire [31:0] pw_wd  = pw_rot & {{8{pw_be[3]}}, {8{pw_be[2]}}, {8{pw_be[1]}}, {8{pw_be[0]}}};
wire        pw_wk  = walk_biu_pending && (pgsp_break_sim != 4'd1);
assign dcache_req_wdata = pw_wk ? walker_mem_wdata : pw_wd;
// External direct requests need the same payload but not the cache-admission
// qualifier. Keep the live TLB hit and early-write-present cone off the
// external data register by selecting only from request stage ownership.
// (stdat: the live write's data: dcache_wd_live; pgwd: neither of the two names the live write any more, they are the same)
assign dcache_direct_wdata = dcache_req_wdata;
// synthesis translate_off
wire [31:0] p2i_pw_old  = req_mem_present ? (req_crossing ? split_write_first(req_wdata, p2i_pw_off, p2i_pw_size)
                                                          : shift_write_data(req_wdata, p2i_pw_size, p2i_pw_off))
                                          : dcache_io_wdata_valid_r ? dcache_io_wdata : dcache_req_wdata_r;
wire [31:0] p2i_pw_oldd = dcache_req_valid_r ? (dcache_io_wdata_valid_r ? dcache_io_wdata : dcache_req_wdata_r)
                                             : (req_crossing ? split_write_first(req_wdata, p2i_pw_off, p2i_pw_size)
                                                             : shift_write_data(req_wdata, p2i_pw_size, p2i_pw_off));
longint p2i_pw_n [0:4];
initial for (int k = 0; k < 5; k++) p2i_pw_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    // (a read's data say nothing; they are compared too, but for a walk's reads)
    if (dcache_req_valid && !dcache_wd_live && (dcache_req_write || !walk_biu_pending) &&
        ((dcache_req_wdata !== p2i_pw_old) || (dcache_direct_wdata !== p2i_pw_oldd)))
        $fatal(1, "P2I PGWD MISMATCH: a request's data %08x, before %08x %08x (at %08x, bytes %b, write %b I/O %b walk %b, offset %0d size %0d, state %0d)",
               dcache_req_wdata, p2i_pw_old, p2i_pw_oldd, dcache_req_phys_addr, dcache_req_be, dcache_req_write, dcache_req_is_io,
               walk_biu_pending, dcache_io_off_r, dcache_io_size_r, state);
    if (dcache_rq_x87 && dcache_req_write_r && (x87_req_wdata !== dcache_io_wdata))
        $fatal(1, "P2I PGWD MISMATCH: an x87 port's data %08x, before %08x", x87_req_wdata, dcache_io_wdata);
    if (((state == PG_MEM_TLB) || (state == PG_WALKING) || (state == PG_WALK_LOOKUP) || (state == PG_CROSS_WAIT1) || (state == PG_CROSS_PREP2) ||
         (state == PG_CROSS_TLB2) || (state == PG_CROSS_WALK2) || (state == PG_CROSS_LOOKUP2) || (state == PG_CROSS_WAIT2) ||
         (state == PG_XPW_BACK)) &&
        ({req_op_size, req_offset, dcache_io_raw_r} !== {p2i_pw_size, p2i_pw_off, req_wdata}))
        $fatal(1, "P2I PGWD MISMATCH: the request in service: size %0d offset %0d data %08x, before %0d %0d %08x (state %0d)", req_op_size,
               req_offset, dcache_io_raw_r, p2i_pw_size, p2i_pw_off, req_wdata, state);
    if (dcache_req_valid && !dcache_wd_live && dcache_req_write && dcache_req_accepted) begin
        if (walk_biu_pending) p2i_pw_n[0] <= p2i_pw_n[0] + 1;
        else if (dcache_req_is_io) p2i_pw_n[1] <= p2i_pw_n[1] + 1;
        else if (req_mem_present) p2i_pw_n[2] <= p2i_pw_n[2] + 1;
        else if (opr_offset_r != 2'd0) p2i_pw_n[3] <= p2i_pw_n[3] + 1;
        else p2i_pw_n[4] <= p2i_pw_n[4] + 1;
    end
end
final $display("[paging_unit] pgwd coverage: writes of a walk %0d, of an OUT %0d, from the TLB's clock %0d, second halves %0d, behind a walk %0d",
               p2i_pw_n[0], p2i_pw_n[1], p2i_pw_n[2], p2i_pw_n[3], p2i_pw_n[4]);
// synthesis translate_on
// synthesis translate_off
// P2I STDAT: a write's data as they were selected and placed before, against those that the cache places now.
wire [31:0] p2i_sd_old = (early_wr_present && !dcache_req_valid_r) ? shift_write_data(mem_wdata, mem_op_size, linear_addr[1:0])
                                                                  : dcache_req_wdata;
wire [31:0] p2i_sd_new = dcache_wd_live ? (mem_wdata << {dcache_wd_off, 3'b000}) : dcache_req_wdata;
wire [31:0] p2i_sd_m = {{8{dcache_req_be[3]}}, {8{dcache_req_be[2]}}, {8{dcache_req_be[1]}}, {8{dcache_req_be[0]}}};
always @(posedge clk)
    if (reset_n && dcache_req_valid && dcache_req_write && !dcache_req_is_io &&
        ((p2i_sd_old & p2i_sd_m) !== (p2i_sd_new & p2i_sd_m)))
        $fatal(1, "P2I STDAT MISMATCH: paging request at %08x: %08x bytes %b, before %08x (live %b early %b)",
               dcache_req_phys_addr, p2i_sd_new, dcache_req_be, p2i_sd_old, dcache_wd_live, early_wr_present);
// synthesis translate_on
// P2i Lab (iocap, timing only, 2026-12-20): an OUT's data, offset and size are taken in every idle clock without a request in service:
// whether the word in execution asks for the paging unit (behind its address, the crossing of a double word and the store's page) was
// the enable of these registers. Nobody looks at them without dcache_io_wdata_valid_r, which still asks. Check "P2I XRAW" below.
// +p2i_iocap_break (simulation only, a broken version for it): also while a request is in service.
logic      iocap_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_iocap_break")) iocap_break_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk)
    if (!reset_n) begin
        dcache_io_raw_r  <= 32'h0;
        dcache_io_off_r  <= 2'd0;
        dcache_io_size_r <= 2'd0;
    end else if ((s_idle && !mem_servicing) || iocap_break_sim) begin
        dcache_io_raw_r  <= mem_wdata;
        dcache_io_off_r  <= idle_request_linear[1:0];                             // (an OUT across a double word: linear_addr, the same)
        dcache_io_size_r <= mem_op_size;
    end
assign x87_req_wdata = pw_wd;                           // (xraw, pgwd)
// P2i Lab (x87be, timing only, 2026-12-20): an x87 port request always stands in the request's registers (dcache_req_is_x87_r): its fields
// came to the bridge through the selects of the idle state's two live requests, behind their address. Check "P2I X87BE".
// +p2i_x87be_break (simulation only, a broken version for it): all four bytes are enabled.
logic      x87be_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x87be_break")) x87be_break_sim = 1'b1;
always @(posedge clk)
    if (reset_n && dcache_req_valid && dcache_req_is_x87 && ({x87_req_be, x87_req_data_port, x87_req_write} !==
                                                             {dcache_req_be, dcache_req_phys_addr[2], dcache_req_write}))
        $fatal(1, "P2I X87BE MISMATCH: an x87 port request: bytes %b data %b write %b, the selected request %b %b %b", x87_req_be,
               x87_req_data_port, x87_req_write, dcache_req_be, dcache_req_phys_addr[2], dcache_req_write);
// synthesis translate_on
assign x87_req_be        = dcache_req_be_r | {4{x87be_break_sim}};
assign x87_req_data_port = dcache_req_phys_addr_r[2];
assign x87_req_write     = dcache_req_write_r;
// synthesis translate_off
// P2I XRAW: an OUT's data as the former registers held them, while they are asked for
logic [31:0] p2i_xio_ref;
logic        p2i_xio_v = 1'b0;
always @(posedge clk) begin
    if ((state == PG_IDLE) && idle_mem_capture && (mem_is_io || idle_inta_req)) begin
        p2i_xio_ref <= idle_io_crossing ? split_write_first(mem_wdata, linear_addr[1:0], mem_op_size)
                                        : shift_write_data(mem_wdata, mem_op_size, idle_request_linear[1:0]);
        p2i_xio_v <= 1'b1;
    end else if (dcache_req_accepted)
        p2i_xio_v <= 1'b0;
    if (reset_n && p2i_xio_v && dcache_io_wdata_valid_r && dcache_req_write_r && (dcache_io_wdata !== p2i_xio_ref))
        $fatal(1, "P2I XRAW MISMATCH: an OUT's data %08x, before %08x (size %0d offset %0d), the register's own", dcache_io_wdata,
               p2i_xio_ref, dcache_io_size_r, dcache_io_off_r);
    if (reset_n && p2i_xio_v && dcache_req_valid_r && dcache_req_write_r && (dcache_direct_wdata !== p2i_xio_ref))
        $fatal(1, "P2I XRAW MISMATCH: an OUT's data %08x, before %08x (size %0d offset %0d)",
               dcache_direct_wdata, p2i_xio_ref, dcache_io_size_r, dcache_io_off_r);
end
// synthesis translate_on
assign dcache_req_is_io = (early_present || req_mem_present) ? 1'b0 : dcache_req_is_io_r;
assign dcache_req_is_inta = (early_present || req_mem_present) ? 1'b0 : dcache_req_is_inta_r;
assign dcache_req_is_x87 = (early_present || req_mem_present) ? 1'b0 : dcache_req_is_x87_r;
wire        early_is_vga_mem   = pretrans_present ? is_device_page(pretrans_phys[31:12], ramin)
                                                  : is_device_page(linear_addr[31:12], ramin);
assign dcache_req_is_vga_mem = early_present ? early_is_vga_mem :
                               req_mem_present ? req_is_vga_mem :
                               is_device_page(dcache_req_phys_addr_r[31:12], ramin);
// P2i Lab (tlbway): the request's class. The three sources exclude one another: the registers hold a request only while one is in
// service and no TLB cycle runs, the idle state's own two need the idle state with none in service.
wire   rq_reg     = dcache_req_valid_r && !req_mem_present;
wire   rq_reg_mem = rq_reg && !dcache_req_is_io_r && !dcache_req_is_inta_r && !dcache_req_is_x87_r;
wire   rq_reg_dev = is_device_page(dcache_req_phys_addr_r[31:12], ramin);
assign dcache_rq_reg_c  = rq_reg_mem && !rq_reg_dev;
assign dcache_rq_reg_v  = rq_reg_mem && rq_reg_dev;
assign dcache_rq_reg_wr = dcache_req_write_r;
assign dcache_rq_io     = rq_reg && (dcache_req_is_io_r || dcache_req_is_inta_r);
assign dcache_rq_x87    = rq_reg && dcache_req_is_x87_r;
// +p2i_reqcls_break=N (simulation only, broken versions for the check "P2I REQCLS"): 1, a write to the VGA aperture without
// paging goes to the cache; 2, so does a pretranslated read; 3, the registers keep an accepted request's end to themselves.
logic [1:0] reqcls_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_reqcls_break=%d", reqcls_break_sim)) reqcls_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire rq_e_c = (rq_pre1 && (!rq_pre_dev || (reqcls_break_sim == 2'd2))) ||
                              (rq_ewr1 && (!rq_ewr_dev || (reqcls_break_sim == 2'd1)));
`Z486_KEEP_NODE wire rq_e_v = (rq_pre1 && rq_pre_dev && (reqcls_break_sim != 2'd2)) ||
                              (rq_ewr1 && rq_ewr_dev && (reqcls_break_sim != 2'd1));
assign dcache_req_c = dcache_rq_reg_c || (mem_req && rq_e_c) || (rq_tlb && (pg_enable ? tlb_ok_mem : !rq_lin_dev));
assign dcache_req_v = dcache_rq_reg_v || (mem_req && rq_e_v) || (rq_tlb && (pg_enable ? tlb_ok_vga : rq_lin_dev));
// synthesis translate_off
// P2I REQCLS: the class, the acceptance and the end of the request, against what the selected request gave
wire p2i_rq_mem = dcache_req_valid && !dcache_req_is_io && !dcache_req_is_inta && !dcache_req_is_x87;
always @(posedge clk) if (reset_n) begin
    if ({dcache_req_c, dcache_req_v, dcache_rq_io, dcache_rq_x87} !==
        {p2i_rq_mem && !dcache_req_is_vga_mem, p2i_rq_mem && dcache_req_is_vga_mem,
         dcache_req_valid && (dcache_req_is_io || dcache_req_is_inta), dcache_req_valid && dcache_req_is_x87})
        $fatal(1, "P2I REQCLS MISMATCH: cache %b VGA %b I/O %b x87 %b, request %b at %08x (I/O %b INTA %b x87 %b VGA %b) state %0d",
               dcache_req_c, dcache_req_v, dcache_rq_io, dcache_rq_x87, dcache_req_valid, dcache_req_phys_addr, dcache_req_is_io,
               dcache_req_is_inta, dcache_req_is_x87, dcache_req_is_vga_mem, state);
    if (dcache_req_valid && (dcache_req_write !== (pretrans_present ? 1'b0 : early_wr_present ? 1'b1 :
                                                   req_mem_present ? req_is_write : dcache_req_write_r)))
        $fatal(1, "P2I REQCLS MISMATCH: write %b at %08x", dcache_req_write, dcache_req_phys_addr);
    if (({req_mem_dcache_accept, early_wr_accept, pretrans_accept} !==
         {req_mem_dcache_candidate && dcache_req_accepted, early_wr_present && dcache_req_accepted,
          pretrans_present && dcache_req_accepted}) ||
        (dcache_req_valid_r && (dcache_rq_reg_acc !== dcache_req_accepted)))
        $fatal(1, "P2I REQCLS MISMATCH: accepted TLB %b write %b pretranslated %b registers %b, the bus unit %b (candidate %b early %b %b registers %b) state %0d",
               req_mem_dcache_accept, early_wr_accept, pretrans_accept, dcache_rq_reg_acc, dcache_req_accepted,
               req_mem_dcache_candidate, early_wr_present, pretrans_present, dcache_req_valid_r, state);
    if (req_mem_posted_done !== (req_mem_dcache_candidate && dcache_req_accepted && req_is_write && dcache_req_complete))
        $fatal(1, "P2I REQCLS MISMATCH: a write's end %b, accepted %b complete %b", req_mem_posted_done, dcache_req_accepted,
               dcache_req_complete);
    if ((fast_path_pending || walk_biu_pending || (state == PG_CROSS_WAIT1) || (state == PG_CROSS_WAIT2)) &&
        (dcache_rq_done !== dcache_req_complete))
        $fatal(1, "P2I REQCLS MISMATCH: the end %b of the request in service, the bus unit %b (state %0d)", dcache_rq_done,
               dcache_req_complete, state);
    if ((walk_biu_pending || (state == PG_CROSS_WAIT1) || (state == PG_CROSS_WAIT2)) && (dcache_rq_done_mem !== dcache_rq_done))
        $fatal(1, "P2I WALKEND MISMATCH: the end %b, with the x87's %b (walk %b, state %0d)", dcache_rq_done_mem, dcache_rq_done,
               walk_biu_pending, state);
end
// synthesis translate_on
assign icache_req_valid = icache_req_valid_r || fast_pf_candidate;
assign icache_req_phys_addr = icache_req_valid_r ? icache_req_phys_addr_r : fast_pf_phys;

// Keep the registered TLB lookup address on a dedicated write-enable path.
wire idle_mem_precheck_capture = idle_mem_precheck && !mem_is_io;
wire idle_pf_lookup_capture = pg_enable && idle_pf_req && !pf_tlb_match;
// P2i Lab (tlbrw): a check's second half behind a walk goes through PG_CROSS_PREP2, which loads its address: the walk's end no longer does.
wire cross2_lookup_load = (state == PG_CROSS_PREP2);

logic        tlb_lookup_addr_load;
logic [31:0] tlb_lookup_addr_next;
always_comb begin
    tlb_lookup_addr_load = 1'b0;
    tlb_lookup_addr_next = tlb_lookup_addr_r;

    if (idle_mem_precheck_capture) begin
        tlb_lookup_addr_load = 1'b1;
        tlb_lookup_addr_next = linear_addr;
    end else if (idle_pf_lookup_capture) begin
        tlb_lookup_addr_load = 1'b1;
        tlb_lookup_addr_next = pf_linear_addr;
    end else if (cross2_lookup_load) begin
        tlb_lookup_addr_load = 1'b1;
        tlb_lookup_addr_next = req_linear2;
    end else if (state == PG_XPW_BACK) begin                                           // (xpw)
        tlb_lookup_addr_load = 1'b1;
        tlb_lookup_addr_next = req_linear;
    end
end

always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n)
        tlb_lookup_addr_r <= 32'h0;
    else if (tlb_lookup_addr_load)
        tlb_lookup_addr_r <= tlb_lookup_addr_next;
end

// TLB update on successful page walk
always_comb begin
    tlb_update_valid = walk_done && !walk_fault && !(walk_old && (cr3walk_break_sim != 2'd1));     // (cr3walk)
    tlb_update_vpn = tlb_lookup_addr[31:12];
    tlb_update_pfn = walk_result_pfn;
    tlb_update_writable = walk_result_writable;
    tlb_update_user = walk_result_user;
    tlb_update_dirty = walk_result_dirty;
end

function automatic [1:0] op_size_bytes_m1(input [1:0] op_size);
    op_size_bytes_m1 = (op_size == 2'd0) ? 2'd0 :
                       (op_size == 2'd1) ? 2'd1 : 2'd3;
endfunction

// Compute number of bytes in first half of crossing access
// Returns bytes before DWORD boundary
function automatic [1:0] first_half_bytes(input [1:0] offset);
    // Bytes remaining in current DWORD = 4 - offset
    // Since we only call this when crossing is true, first half is always (4 - offset)
    first_half_bytes = 2'd0 - offset;  // 4 - offset (2-bit wrap gives correct value)
endfunction

// Compute number of bytes in second half of crossing access
function automatic [1:0] second_half_bytes(input [1:0] offset, input [1:0] op_size);
    logic [2:0] total = (op_size == 2'd0) ? 3'd1 : (op_size == 2'd1) ? 3'd2 : 3'd4;
    logic [2:0] first = {1'b0, first_half_bytes(offset)};
    second_half_bytes = total[1:0] - first[1:0];
endfunction

// P2i Lab: the OPR_R read write-back with each data source's bytes placed first (timing study
// 5, lt5-3). bus_unit's dcache_rdata = x87_sink ? FFFFFFFF : x87_read_complete ? x87_rdata :
// normal_rdata went through the byte extraction below, so the late x87_read_complete (the x87
// direct-command select, through stall_mem) and x87_sink (through the demand request) stood in
// front of it. Each source is now placed on its own (opr_pl_norm, opr_pl_x87, opr_pl_ones) and
// the two selects choose among the placed words at the last level (opr_rd_word, the same
// priority: the sink first, then the x87 completion). opr_r_placed is the old task
// write_opr_r_bytes as a function: cur with the task's byte updates (the bytes the task leaves
// alone, its empty default arms included, keep cur). Its selects are registered and do not
// depend on the data select, so the select of the placements equals the placement of the
// select. The write-back writes only the bytes the old task wrote (opr_wr_mask, registered
// selects only) and the placements take cur = 0 (a byte inside the mask never comes from cur):
// the other bytes keep OPR_R through their clock enable, as with the old partial writes, and
// the hold stays out of the data path behind the late selects. Written with if/else chains (no
// case inside a function for Quartus 17). Checked in simulation below ("P2I OPRRD MISMATCH").
function automatic [31:0] opr_r_placed(
    input [31:0] cur,          // OPR_R now
    input [31:0] din,          // Read data
    input [1:0]  phys_low,     // Physical address [1:0] for byte extraction
    input [1:0]  opr_offset,   // Where in OPR_R to write
    input [1:0]  opr_bytes     // Number of bytes - 1
);
    logic [31:0] extracted;
    logic [31:0] placed;
    // First extract the relevant bytes from din based on physical address alignment
    if (phys_low == 2'b00)
        extracted = din;
    else if (phys_low == 2'b01)
        extracted = {8'h0, din[31:8]};
    else if (phys_low == 2'b10)
        extracted = {16'h0, din[31:16]};
    else
        extracted = {24'h0, din[31:24]};
    // Then place them at opr_offset; every other byte keeps cur. A read starting at OPR_R
    // byte 0 zero-extends its fragment (only its bytes: see the old task's note in the check).
    placed = cur;
    if (opr_offset == 2'd0) begin
        if (opr_bytes == 2'd0)
            placed = {24'h0, extracted[7:0]};
        else if (opr_bytes == 2'd1)
            placed = {16'h0, extracted[15:0]};
        else if (opr_bytes == 2'd2)
            placed = {8'h0, extracted[23:0]};
        else
            placed = extracted;
    end else if (opr_offset == 2'd1) begin
        if (opr_bytes == 2'd0)
            placed[15:8] = extracted[7:0];      // 1 byte at [1]
        else if (opr_bytes == 2'd1)
            placed[23:8] = extracted[15:0];     // 2 bytes at [1:2]
        else if (opr_bytes == 2'd2)
            placed[31:8] = extracted[23:0];     // 3 bytes at [1:3]
        // 4 bytes at [1]: cur (the task's empty default arm)
    end else if (opr_offset == 2'd2) begin
        if (opr_bytes == 2'd0)
            placed[23:16] = extracted[7:0];     // 1 byte at [2]
        else if (opr_bytes == 2'd1)
            placed[31:16] = extracted[15:0];    // 2 bytes at [2:3]
        // 3 or 4 bytes at [2]: cur (the task's empty default arm)
    end else begin
        placed[31:24] = extracted[7:0];         // 1 byte at [3]
    end
    opr_r_placed = placed;
endfunction

// P2i Lab: the bytes of OPR_R the old task writes (those opr_r_placed does not take from cur):
// offset 0 all four (zero extension); offset 1 byte 1, bytes 1-2 or bytes 1-3 for 1, 2 or 3
// bytes, none for 4; offset 2 byte 2 or bytes 2-3 for 1 or 2 bytes, none for 3 or 4; offset 3
// byte 3.
wire [3:0]  opr_wr_mask = (opr_offset_r == 2'd0) ? 4'b1111 :
                          (opr_offset_r == 2'd1) ? ((opr_bytes_r == 2'd0) ? 4'b0010 :
                                                    (opr_bytes_r == 2'd1) ? 4'b0110 :
                                                    (opr_bytes_r == 2'd2) ? 4'b1110 : 4'b0000) :
                          (opr_offset_r == 2'd2) ? ((opr_bytes_r == 2'd0) ? 4'b0100 :
                                                    (opr_bytes_r == 2'd1) ? 4'b1100 : 4'b0000) :
                                                   4'b1000;
// P2i Lab: the three placed words (cur = 0: only the bytes in opr_wr_mask are written) and the
// late selects at the last level.
wire [31:0] opr_pl_norm = opr_r_placed(32'h0, dcache_rdata_normal,
                                       opr_phys_low_r, opr_offset_r, opr_bytes_r);
wire [31:0] opr_pl_x87  = opr_r_placed(32'h0, dcache_rdata_x87,
                                       opr_phys_low_r, opr_offset_r, opr_bytes_r);
wire [31:0] opr_pl_ones = opr_r_placed(32'h0, 32'hFFFF_FFFF,
                                       opr_phys_low_r, opr_offset_r, opr_bytes_r);
// P2i Lab (timing study 8, sinkloc): bus_unit's x87_sink = ENABLE_X87 && x87_off &&
// dcache_req_valid && dcache_req_is_x87, whose last two terms are this unit's own outputs (memory.sv
// passes them unchanged), formed here so that the late early_present (through dcache_req_valid /
// dcache_req_is_x87) no longer makes the round trip through the memory unit before the OPR_R
// write-back. Check SINKLOC below.
// P2i Lab (sinkreg, timing only, 2026-12-17): early_present, whose mem_req waits for the segment limit check, is not asked any
// more: it needs the idle state with no request in service, so it never meets a registered request. The same check compares
// with bus_unit's x87_sink on every edge. +p2i_sinkreg_break=1 (simulation only): also taken with the x87 switched on.
logic sinkreg_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sinkreg_break")) sinkreg_break_sim = 1'b1;
// synthesis translate_on
wire opr_sink = (x87_sink_en || sinkreg_break_sim) && dcache_req_valid_r && dcache_req_is_x87_r && !req_mem_present;
// synthesis translate_off
always @(posedge clk)
    if ((^{opr_sink, dcache_rd_sink} !== 1'bx) && (opr_sink !== dcache_rd_sink))
        $fatal(1, "P2I SINKLOC MISMATCH: local sink %b, dcache_rd_sink %b (valid %b x87 %b en %b)",
               opr_sink, dcache_rd_sink, dcache_req_valid, dcache_req_is_x87, x87_sink_en);
// synthesis translate_on
wire [31:0] opr_rd_word = opr_sink ? opr_pl_ones :
                          dcache_rd_x87  ? opr_pl_x87 : opr_pl_norm;
// P2i Lab (oprlate, timing only, 2026-12-17): OPR_R's bytes from the data cache: each byte of OPR_R is one of the word's four
// bytes or 0, by two select bits and an enable that come from the request's registers (opr_lane: the place of opr_r_placed
// turned round); so the cache's word passes one LUT for the byte and one that joins it with everything else: the bus's data,
// the x87's, all ones, and the fast paths' word. Five LUTs stood there. Checks "P2I OPRLATE" and "P2I OPRRD" (simulation).
// +p2i_oprlate_break=2, 3 (simulation only, broken versions for them): 2, a fragment that starts at OPR_R's byte 0 does not
// clear the bytes above it; 3, the bus's data not taken.
function automatic logic [2:0] opr_lane(      // {the byte comes from the word, its number there}
    input [1:0] k,                            // OPR_R's byte
    input [1:0] phys_low,
    input [1:0] opr_offset,
    input [1:0] opr_bytes
);
    logic [2:0] n;                            // the fragment's byte (k - offset)
    logic [2:0] s;                            // its place in the word
    logic       v;
    n = {1'b0, k} - {1'b0, opr_offset};
    s = {1'b0, n[1:0]} + {1'b0, phys_low};
    v = !n[2] && (n[1:0] <= opr_bytes) && !s[2] &&
        !((opr_offset == 2'd1) && (opr_bytes == 2'd3)) && !((opr_offset == 2'd2) && (opr_bytes >= 2'd2));
    if (opr_offset == 2'd3) v = (k == 2'd3) && !s[2];
    opr_lane = {v, s[1:0]};
endfunction
function automatic logic [7:0] opr_byte_of(input [31:0] w, input [1:0] n);
    opr_byte_of = n[1] ? (n[0] ? w[31:24] : w[23:16]) : (n[0] ? w[15:8] : w[7:0]);
endfunction
logic [1:0] oprlate_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_oprlate_break=%d", oprlate_break_sim)) oprlate_break_sim = 2'd0;
// synthesis translate_on
wire [2:0] ol0 = opr_lane(2'd0, opr_phys_low_r, opr_offset_r, opr_bytes_r);
wire [2:0] ol1 = opr_lane(2'd1, opr_phys_low_r, opr_offset_r, opr_bytes_r);
wire [2:0] ol2 = opr_lane(2'd2, opr_phys_low_r, opr_offset_r, opr_bytes_r);
wire [2:0] ol3 = opr_lane(2'd3, opr_phys_low_r, opr_offset_r, opr_bytes_r);
`Z486_KEEP_NODE wire [31:0] opr_c = {opr_byte_of(dcache_rd_cache, ol3[1:0]), opr_byte_of(dcache_rd_cache, ol2[1:0]),
                                     opr_byte_of(dcache_rd_cache, ol1[1:0]), opr_byte_of(dcache_rd_cache, ol0[1:0])};
wire [31:0] opr_b = {opr_byte_of(dcache_rd_din, ol3[1:0]), opr_byte_of(dcache_rd_din, ol2[1:0]),
                     opr_byte_of(dcache_rd_din, ol1[1:0]), opr_byte_of(dcache_rd_din, ol0[1:0])};
wire [3:0]  ol_v = {ol3[2], ol2[2], ol1[2], ol0[2]};
wire        opr_take_c = !opr_sink && !dcache_rd_x87 && !dcache_rd_bus && !fast_opr_commit;
`Z486_KEEP_NODE wire [3:0]  opr_gc = {4{opr_take_c}} & ol_v;
// P2i Lab (oprx87, space only, 2026-12-23): the x87's data need no placing: its ports are read at double words' addresses only (idle_x87_io_req) and
// into OPR_R's byte 0, so that a byte is the port's own or, above the operand's size, 0 (ol_v); a switched-off x87's all ones alike.
// Check "P2I OPRLATE" (below). +p2i_pgsp_break=3 (simulation only, a broken version for it): a double word's upper half
// is not taken. (The x87 clears the bytes above the size itself, too.)
wire [3:0]  ol_x = ol_v & ~{{2{(pgsp_break_sim == 4'd3) && dcache_rd_x87}}, 2'b00};
`Z486_KEEP_NODE wire [31:0] opr_oth = {{8{ol_x[3]}}, {8{ol_x[2]}}, {8{ol_x[1]}}, {8{ol_x[0]}}} &
                                      ({32{opr_sink}} | (dcache_rd_x87 ? dcache_rdata_x87 :
                                                         (dcache_rd_bus && (oprlate_break_sim != 2'd3)) ? opr_b : 32'd0));
// P2i Lab (tim25, timing only, 2026-12-31): whether a fast path delivers the word, the last signal here, chooses in this gate itself; it stood behind an inverter and an enable (opr_go, opr_gd): the slowest way of two compiles.
`Z486_KEEP_NODE wire [31:0] opr_rst = fast_opr_commit ? (fast_opr_oth | ({{8{fast_opr_dg[3]}}, {8{fast_opr_dg[2]}}, {8{fast_opr_dg[1]}}, {8{fast_opr_dg[0]}}} & fast_opr_din)) : opr_oth;   // (oprone, dinopr)
`Z486_KEEP_NODE wire [3:0]  opr_gl  = {4{fast_opr_commit}} & fast_opr_lg;
`Z486_KEEP_NODE wire [31:0] opr_lv  = fast_opr_live;
wire [31:0] opr_d = ({{8{opr_gc[3]}}, {8{opr_gc[2]}}, {8{opr_gc[1]}}, {8{opr_gc[0]}}} & opr_c) | opr_rst |
                    ({{8{opr_gl[3]}}, {8{opr_gl[2]}}, {8{opr_gl[1]}}, {8{opr_gl[0]}}} & opr_lv);
wire [3:0]  opr_wm = (oprlate_break_sim == 2'd2) ? (opr_wr_mask & (ol_v | {4{dcache_rd_x87}})) : opr_wr_mask;
wire [3:0]  opr_we = {4{fast_opr_commit}} |
                     ({4{dcache_read_complete && !opr_is_walk_r && !opr_is_write_r && !opr_suppress_r}} & opr_wm);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && fast_opr_commit && !fast_opr_junk && (opr_d !== fast_opr_data))
        $fatal(1, "P2I OPRONE MISMATCH: OPR_R takes %08x, before %08x (live %08x, bytes %b, the rest %08x)", opr_d, fast_opr_data,
               fast_opr_live, fast_opr_lg, fast_opr_oth);
always @(posedge clk)
    if (reset_n && dcache_read_complete && !opr_is_walk_r && !opr_is_write_r && !opr_suppress_r && !fast_opr_commit &&
        (((opr_d ^ opr_rd_word) & {{8{opr_wr_mask[3]}}, {8{opr_wr_mask[2]}}, {8{opr_wr_mask[1]}}, {8{opr_wr_mask[0]}}}) !== 32'd0))
        $fatal(1, "P2I OPRLATE MISMATCH: OPR_R takes %08x, before %08x (bytes %b, place %0d offset %0d count %0d, bus %b x87 %b sink %b)",
               opr_d, opr_rd_word, opr_wr_mask, opr_phys_low_r, opr_offset_r, opr_bytes_r, dcache_rd_bus, dcache_rd_x87, opr_sink);
// synthesis translate_on

// synthesis translate_off
// P2i Lab: check of the OPR_R read write-back ("P2I OPRRD MISMATCH"), every edge with reset_n
// high:
// (a) dcache_rdata equals the select of the pieces the paging unit now receives (sink ?
//     FFFFFFFF : x87 ? x87 data : normal data): bus_unit's own select, wired through memory.sv
//     and z486.sv;
// (b) in a cycle in which the old code wrote OPR_R (dcache_read_complete && !walk && !write &&
//     !suppress), the new value (per byte: opr_wr_mask ? opr_rd_word : OPR_R) equals
//     opr_r_placed(OPR_R, dcache_rdata itself) (the select of the placed words = the placement
//     of the selected word in the mask's bytes, and the placement keeps OPR_R in the others);
// (c) a reference register p2i_opr_ref: each edge it copies the real OPR_R, then applies the
//     old statements (the old task, verbatim below as p2i_oprrd_old_bytes, on dcache_rdata under
//     the old condition, then the fast_opr_commit override): the old next-state function on the
//     real current state. From the second edge after a reset OPR_R must equal it (nothing is
//     compared before the first reset);
// (d) the mask's invariant: opr_wr_mask = the bytes in which opr_r_placed(0, 0, ...) and
//     opr_r_placed(FFFFFFFF, 0, ...) agree (a byte from the data or zeroed agrees, a byte kept
//     from cur differs), so a byte inside the mask never comes from cur.
// All four look at the real current state only, so testbench writes and values before the
// first reset do not matter.
logic [31:0] p2i_opr_ref;
task automatic p2i_oprrd_old_bytes(
    input [31:0] din,
    input [1:0]  phys_low,     // Physical address [1:0] for byte extraction
    input [1:0]  opr_offset,   // Where in OPR_R to write
    input [1:0]  opr_bytes     // Number of bytes - 1
);
    // First extract the relevant bytes from bus_din based on physical address alignment
    logic [31:0] extracted;
    case (phys_low)
        2'b00: extracted = din;
        2'b01: extracted = {8'h0, din[31:8]};
        2'b10: extracted = {16'h0, din[31:16]};
        2'b11: extracted = {24'h0, din[31:24]};
    endcase

    // Now place extracted bytes into OPR_R at opr_offset
    case (opr_offset)
        2'd0: begin
            // A read starting at OPR_R byte 0 zero-extends the fetched
            // fragment (only its bytes: an aligned word read must not keep
            // the dword's upper half). Leaving upper bytes untouched leaks
            // stale data into 8/16-bit operands such as far pointers and
            // selectors, and a 16-bit RETF to an outer 32-bit stack would
            // take ESP[31:16] from the SS slot beside SP.
            case (opr_bytes)
                2'd0: p2i_opr_ref <= {24'h0, extracted[7:0]};
                2'd1: p2i_opr_ref <= {16'h0, extracted[15:0]};
                2'd2: p2i_opr_ref <= {8'h0, extracted[23:0]};
                default: p2i_opr_ref <= extracted;
            endcase
        end
        2'd1: begin
            case (opr_bytes)
                2'd0: p2i_opr_ref[15:8]  <= extracted[7:0];    // 1 byte at [1]
                2'd1: p2i_opr_ref[23:8]  <= extracted[15:0];   // 2 bytes at [1:2]
                2'd2: p2i_opr_ref[31:8]  <= extracted[23:0];   // 3 bytes at [1:3]
                default: ;
            endcase
        end
        2'd2: begin
            case (opr_bytes)
                2'd0: p2i_opr_ref[23:16] <= extracted[7:0];    // 1 byte at [2]
                2'd1: p2i_opr_ref[31:16] <= extracted[15:0];   // 2 bytes at [2:3]
                default: ;
            endcase
        end
        2'd3: begin
            p2i_opr_ref[31:24] <= extracted[7:0];               // 1 byte at [3]
        end
    endcase
endtask
wire [31:0] p2i_oprrd_mux = dcache_rd_sink ? 32'hFFFF_FFFF :
                            dcache_rd_x87  ? dcache_rdata_x87 : dcache_rdata_normal;
wire        p2i_oprrd_wr  = dcache_read_complete && !opr_is_walk_r &&
                            !opr_is_write_r && !opr_suppress_r;
wire [31:0] p2i_oprrd_next = {opr_wr_mask[3] ? opr_rd_word[31:24] : OPR_R[31:24],
                              opr_wr_mask[2] ? opr_rd_word[23:16] : OPR_R[23:16],
                              opr_wr_mask[1] ? opr_rd_word[15:8]  : OPR_R[15:8],
                              opr_wr_mask[0] ? opr_rd_word[7:0]   : OPR_R[7:0]};
wire [31:0] p2i_oprrd_c0 = opr_r_placed(32'h0, 32'h0, opr_phys_low_r, opr_offset_r,
                                        opr_bytes_r);
wire [31:0] p2i_oprrd_c1 = opr_r_placed(32'hFFFF_FFFF, 32'h0, opr_phys_low_r, opr_offset_r,
                                        opr_bytes_r);
wire [3:0]  p2i_oprrd_wrb = {p2i_oprrd_c0[31:24] == p2i_oprrd_c1[31:24],
                             p2i_oprrd_c0[23:16] == p2i_oprrd_c1[23:16],
                             p2i_oprrd_c0[15:8]  == p2i_oprrd_c1[15:8],
                             p2i_oprrd_c0[7:0]   == p2i_oprrd_c1[7:0]};
int         p2i_oprrd_n = 0;        // 0 before the first reset, 1 reset / first edge after, 2 compare
logic [5:0] p2i_oprrd_last;         // last edge: wr, sink, x87, fast, offset, for the message
int         p2i_oprrd_wr_n = 0;     // coverage: OPR_R read write-backs (W cycles)
int         p2i_oprrd_x87_n = 0;    //   of x87 port data
int         p2i_oprrd_sink_n = 0;   //   of 486SX sink data
int         p2i_oprrd_cross_n = 0;  //   second parts of crossing reads (opr_offset_r 1-3)
int         p2i_oprrd_lane_n = 0;   //   from lanes 1-3 (opr_phys_low_r != 0)
always @(posedge clk) begin
    p2i_opr_ref <= OPR_R;   // one step: the old statements below on the real state
    if (!reset_n) begin
        p2i_opr_ref <= 32'h0;
    end else begin
        if (dcache_read_complete && opr_is_walk_r) begin
            // walker data: no OPR_R write
        end else if (dcache_read_complete && !opr_is_write_r && !opr_suppress_r) begin
            p2i_oprrd_old_bytes(dcache_rdata, opr_phys_low_r, opr_offset_r, opr_bytes_r);
        end
        if (fast_opr_commit)
            p2i_opr_ref <= fast_opr_junk ? opr_d : fast_opr_data;     // (a clock in which nothing comes: what stands there says nothing)
    end
    p2i_oprrd_last <= {p2i_oprrd_wr, dcache_rd_sink, dcache_rd_x87, fast_opr_commit,
                       opr_offset_r};
    if (!reset_n)
        p2i_oprrd_n <= 1;
    else if (p2i_oprrd_n == 1)
        p2i_oprrd_n <= 2;
    if (reset_n) begin
        if (!$isunknown({dcache_rd_sink, dcache_rd_x87}) && (dcache_rdata !== p2i_oprrd_mux))
            $fatal(1, "P2I OPRRD MISMATCH: dcache_rdata %08x, pieces %08x (sink %0d x87 %0d x87 data %08x normal %08x)",
                   dcache_rdata, p2i_oprrd_mux, dcache_rd_sink, dcache_rd_x87, dcache_rdata_x87,
                   dcache_rdata_normal);
        if (p2i_oprrd_wr &&
            (p2i_oprrd_next !== opr_r_placed(OPR_R, dcache_rdata, opr_phys_low_r, opr_offset_r,
                                             opr_bytes_r)))
            $fatal(1, "P2I OPRRD MISMATCH: write-back %08x, placed dcache_rdata %08x (OPR_R %08x rdata %08x mask %b sink %0d x87 %0d lane %0d offset %0d bytes %0d)",
                   p2i_oprrd_next,
                   opr_r_placed(OPR_R, dcache_rdata, opr_phys_low_r, opr_offset_r, opr_bytes_r),
                   OPR_R, dcache_rdata, opr_wr_mask, dcache_rd_sink, dcache_rd_x87,
                   opr_phys_low_r, opr_offset_r, opr_bytes_r + 1);
        if (!$isunknown({opr_phys_low_r, opr_offset_r, opr_bytes_r}) &&
            (opr_wr_mask !== p2i_oprrd_wrb))
            $fatal(1, "P2I OPRRD MISMATCH: byte mask %b, bytes the placement writes %b (offset %0d bytes %0d)",
                   opr_wr_mask, p2i_oprrd_wrb, opr_offset_r, opr_bytes_r + 1);
        if ((p2i_oprrd_n == 2) && (OPR_R !== p2i_opr_ref))
            $fatal(1, "P2I OPRRD MISMATCH: OPR_R %08x, old %08x (last edge: wr %0d sink %0d x87 %0d fast %0d offset %0d)",
                   OPR_R, p2i_opr_ref, p2i_oprrd_last[5], p2i_oprrd_last[4], p2i_oprrd_last[3],
                   p2i_oprrd_last[2], p2i_oprrd_last[1:0]);
        if (p2i_oprrd_wr) begin
            p2i_oprrd_wr_n <= p2i_oprrd_wr_n + 1;
            if (dcache_rd_sink)
                p2i_oprrd_sink_n <= p2i_oprrd_sink_n + 1;
            else if (dcache_rd_x87)
                p2i_oprrd_x87_n <= p2i_oprrd_x87_n + 1;
            if (opr_offset_r != 2'd0)
                p2i_oprrd_cross_n <= p2i_oprrd_cross_n + 1;
            if (opr_phys_low_r != 2'd0)
                p2i_oprrd_lane_n <= p2i_oprrd_lane_n + 1;
        end
    end
end
final $display("[paging_unit] oprrd coverage: OPR_R read write-backs %0d (x87 port data %0d, 486SX sink %0d, second parts %0d, lanes 1-3 %0d)",
               p2i_oprrd_wr_n, p2i_oprrd_x87_n, p2i_oprrd_sink_n, p2i_oprrd_cross_n,
               p2i_oprrd_lane_n);
// synthesis translate_on

//=============================================================================
// P2i Lab (msend, timing only, 2026-12-23): THE END OF THE REQUEST IN SERVICE, THE STORE PORT IN ITS LAST GATE. A write of the request's
// registers, of the TLB cycle or of a word without paging ends when the data cache takes it, and a direct store of the same clock keeps it
// from that. Whether there is one (fast_store_valid) is known behind the page's match, every stall and the x87's release: it went through
// the bus unit's ends, this unit's and the states' before it reached mem_servicing: the slowest path of one compile. Now it is the last gate:
// ms_keep, the request that is or comes into service and that nothing else ends; ms_wr, the end that the write port gives when it is free.
// The state machine below keeps the former register for the check "P2I MSEND" (nothing else reads it: it is no gate).
// +p2i_msend_break=N (simulation only, broken versions for it): 1, the store port is not looked at; 2, the cache's end of a write is missed.
// (1 is never seen: a direct store needs an idle paging unit (paging_demand_idle) or shares the L1 with a write that ends in the same clock:
// the store port's gate is a guard.)
//=============================================================================
logic [1:0] msend_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_msend_break=%d", msend_break_sim)) msend_break_sim = 2'd0;
// synthesis translate_on
reg         ms_ref;                                                                         // the former register
wire        ms_reg    = fast_path_pending || (state == PG_CROSS_WAIT2);                     // a request of the registers, its last part
wire        ms_tlb_wr = (state == PG_MEM_TLB) && !req_look && !req_crossing && req_is_write;  // the TLB cycle's write, whole
wire        ms_walked = ((state == PG_WALKING) && (walk_fault || (req_look && !req_crossing))) ||
                        ((state == PG_CROSS_WALK2) && (walk_fault || req_check_only));
wire        ms_end_o  = (ms_reg && dcache_rq_end_o) ||
                        (mem_req && rq_ewr1 && (rq_ewr_dev ? dcache_rdy_xwr : (dcache_req_mmio && dcache_rdy_x))) ||
                        (ms_tlb_wr && (pg_enable ? ((tlb_ok_mem && dcache_req_mmio && dcache_rdy_x) || (tlb_ok_vga && dcache_rdy_xwr))
                                                 : (rq_lin_dev ? dcache_rdy_xwr : (dcache_req_mmio && dcache_rdy_x)))) ||
                        ((state == PG_MEM_TLB) && (req_perm_fault || (req_look && req_can_translate && !req_crossing))) ||
                        (walk_done && ms_walked) ||
                        ((state == PG_CROSS_TLB2) && !req_is_io &&
                         ((!pg_enable || tlb_ok_mem || tlb_ok_vga) ? req_check_only : tlb_refused));
`Z486_KEEP_NODE wire ms_keep = (mem_servicing || idle_mem_req) && !ms_end_o;
`Z486_KEEP_NODE wire ms_wr   = dcache_wr_ready && !dcache_req_mmio && (msend_break_sim != 2'd2) &&
                               ((ms_reg && dcache_rq_reg_c && dcache_rq_reg_wr) ||
                                (mem_req && rq_ewr1 && !rq_ewr_dev) ||
                                (ms_tlb_wr && (pg_enable ? tlb_ok_mem : !rq_lin_dev)));
always_ff @(posedge clk or negedge reset_n)
    if (!reset_n) mem_servicing <= 1'b0;
    else          mem_servicing <= ms_keep && !(ms_wr && !(dcache_st_take && (msend_break_sim != 2'd1)));
// synthesis translate_off
longint p2i_mse_n = 0, p2i_mse_x = 0;
always @(posedge clk) if (reset_n) begin
    if (mem_servicing !== ms_ref)
        $fatal(1, "P2I MSEND MISMATCH: a request in service %b, before %b (state %0d)", mem_servicing, ms_ref, state);
    if (ms_keep && ms_wr && !dcache_st_take) p2i_mse_n <= p2i_mse_n + 1;
    if (ms_keep && ms_wr && dcache_st_take) p2i_mse_x <= p2i_mse_x + 1;
end
final $display("[paging_unit] msend coverage: writes that the data cache takes %0d, beside a direct store %0d", p2i_mse_n, p2i_mse_x);
// synthesis translate_on

//=============================================================================
// Main State Machine
//=============================================================================
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        state <= PG_IDLE;
        ms_ref <= 1'b0;
        mem_accepted_r <= 1'b0;
        pf_ack_toggle_r <= 1'b0;
        pf_fast_pending <= 1'b0;
        dcache_req_valid_r <= 1'b0;
        dcache_req_is_io_r <= 1'b0;
        dcache_req_is_inta_r <= 1'b0;
        dcache_req_is_x87_r <= 1'b0;
        icache_req_valid_r <= 1'b0;
        icache_req_phys_addr_r <= 32'h0;
        page_fault <= 1'b0;
        pf_fault <= 1'b0;
        pf_fault_code <= 3'b000;
        pf_fault_addr <= 32'h0;
        fault_code <= 3'b000;
        rd_ind_active <= 1'b0;
        req_linear <= 32'h0;
        req_is_write <= 1'b0;
        // synthesis translate_off
        req_wdata <= 32'h0;                    // (pgwd)
        p2i_pw_size <= 2'b0;
        p2i_pw_off <= 2'b0;
        // synthesis translate_on
        req_cpl <= 2'b0;
        req_crossing <= 1'b0;
        req_linear2 <= 32'h0;
        req_check_only <= 1'b0;
        xpw_ok_r <= 1'b0;
        cr2_reg <= 32'h0;
        walk_request <= 1'b0;
        walk_biu_pending <= 1'b0;
        OPR_R <= 32'h0;
        opr_offset_r <= 2'b0;
        opr_bytes_r <= 2'b0;
        opr_is_write_r <= 1'b0;
        opr_suppress_r <= 1'b0;
        opr_phys_low_r <= 2'b0;
        opr_is_walk_r <= 1'b0;
        fast_path_pending <= 1'b0;
        mem_dly_grace <= 1'b0;
        write_will_post <= 1'b0;
        mem_opt_wait <= 1'b0;
        dcache_req_phys_addr_r <= 32'h0;
        dcache_req_write_r <= 1'b0;
        dcache_req_be_r <= 4'h0;
        // synthesis translate_off
        dcache_req_wdata_r <= 32'h0;           // (pgwd)
        // synthesis translate_on
        dcache_io_wdata_valid_r <= 1'b0;
    end else begin
        // Default: clear one-shot signals
        mem_dly_grace <= 1'b0;
        write_will_post <= 1'b0;
        // Optimistic read tracking: completion (this includes a hit during the
        // grace cycle itself) clears the wait; an expired grace without
        // completion turns into a hard wait until the miss/fill finishes.
        if (dcache_rq_done && fast_path_pending)                       // (tlbway: here and below, the end of the request in service)
            mem_opt_wait <= 1'b0;
        else if (mem_dly_grace)
            mem_opt_wait <= 1'b1;
        // P2i Lab (tlbway): the registered request's own acceptance; they are free in the TLB cycle
        if ((dcache_rq_reg_acc && (reqcls_break_sim != 2'd3)) || req_mem_present) begin
            dcache_req_valid_r <= 1'b0;
            dcache_io_wdata_valid_r <= 1'b0;
            dcache_req_is_io_r <= 1'b0;
            dcache_req_is_inta_r <= 1'b0;
            dcache_req_is_x87_r <= 1'b0;
        end
        if (icache_req_accepted)
            icache_req_valid_r <= 1'b0;
        page_fault <= 1'b0;
        pf_fault <= 1'b0;
        fault_code <= 3'b000;
        walk_request <= 1'b0;
        mem_accepted_r <= 1'b0;

        // A translated icache request is independent of the demand-memory
        // state machine. This allows a redirect fetch and a posted stack store
        // (CALL) to launch together through the split I/D caches.
        if (fast_pf_candidate && icache_req_accepted)
            pf_fast_pending <= 1'b1;
        if (pf_fast_pending && icache_req_complete) begin
            pf_ack_toggle_r <= ~pf_ack_toggle_r;
            pf_fast_pending <= 1'b0;
        end

        // Clear walker pending on completion
        if (dcache_rq_done_mem && walk_biu_pending)                    // (walkend)
            walk_biu_pending <= 1'b0;

        // P2i Lab (walkq): the table entry's read, behind the directory entry's data. The other
        // request registers still hold the walker's read (a dword, no I/O, opr_is_walk_r).
        if (walker_ahead)
            dcache_req_phys_addr_r <= {dcache_rdata_normal[31:12], walker_chain_index, 2'b00};
        if (walker_chain) begin
            dcache_req_valid_r <= 1'b1;
            walk_biu_pending <= 1'b1;
        end

        //=====================================================================
        // BIU completion: write OPR_R / pf_rdata / walker data
        //=====================================================================
        // read_complete already fully qualifies a valid read response. Do not
        // nest OPR_R writeback under the broader request-complete signal: that
        // signal also contains the unrelated same-cycle write-accept path and
        // would pull live address/TLB arbitration into the readback register.
        if (dcache_read_complete && opr_is_walk_r) begin
            // Walker: raw data routed to walker via dcache_rdata (combinational)
            // synthesis translate_off
            if (TRACE_PAGING_EN)
                $display("BIU WALK DONE: data=%08x", dcache_rdata);
            // synthesis translate_on
        end else if (dcache_read_complete && !opr_is_write_r && !opr_suppress_r) begin
            // Memory/IO/INTA read: byte-lane extraction (suppressed for first INTA dummy)
            // P2i Lab: each source placed first, the x87 / 486SX selects last (opr_rd_word),
            // written in the bytes the old task wrote (opr_wr_mask); the others keep OPR_R
            // (oprlate: written below, with the fast paths' word)
            // synthesis translate_off
            if (TRACE_MEM_EN)
                $display("PG MEM RD done: din=%08x phys_low=%0d offset=%0d bytes=%0d",
                         dcache_rdata, opr_phys_low_r, opr_offset_r, opr_bytes_r + 1);
            // synthesis translate_on
        end

        // RD_FAST commits on the ending edge of its own uStep. The following
        // ordinary microinstruction therefore reads normal registered OPR_R.
        // (P2i Lab, oprlate: opr_d and opr_we above hold it and the read's bytes)
        if (opr_we[0]) OPR_R[7:0]   <= opr_d[7:0];
        if (opr_we[1]) OPR_R[15:8]  <= opr_d[15:8];
        if (opr_we[2]) OPR_R[23:16] <= opr_d[23:16];
        if (opr_we[3]) OPR_R[31:24] <= opr_d[31:24];

        if (dcache_rq_done) begin
            // Clear fast_path_pending and ack mem toggle for non-crossing fast path
            if (fast_path_pending) begin
                fast_path_pending <= 1'b0;
                ms_ref <= 1'b0;
            end
        end

        case (state)
            PG_IDLE: begin
                if (idle_mem_capture) begin
                    // Read/write response metadata belongs to the request,
                    // not to the later cache-accept outcome. Capture it here
                    // so live translation/address logic cannot select this FF.
                    opr_is_write_r <= idle_inta_req ? 1'b0 : mem_write;
                    if (mem_is_io || idle_inta_req) begin
                        if (!idle_io_crossing) begin
                            // IO/INTA fast path data (cannot segment-fault)
                            dcache_req_phys_addr_r <= idle_request_linear;
                            dcache_req_write_r <= mem_write;
                            dcache_req_be_r <= mem_be;
                            dcache_io_wdata_valid_r <= 1'b1;                              // (iocap: the data, below)
                            dcache_req_is_x87_r <= !idle_inta_req && idle_x87_io_req;
                            // First INTA cycle (addr=4) is dummy — suppress OPR_R update.
                            // Second INTA (addr=0) delivers the vector to OPR_R.
                            latch_biu_meta(2'd0, op_size_bytes_m1(mem_op_size),
                                           idle_request_linear[1:0],
                                           idle_inta_req && (idle_request_linear[2:0] == 3'd4),
                                           1'b0);
                        end else begin
                            // IO crossing: split into two DWORD-aligned bus cycles
                            latch_mem_request(linear_addr, 1'b1);
                            req_is_io <= 1'b1;
                            // First half data
                            dcache_req_phys_addr_r <= linear_addr;
                            dcache_req_write_r <= mem_write;
                            dcache_req_be_r <= calc_be_first(mem_op_size, linear_addr[1:0]);
                            dcache_io_wdata_valid_r <= 1'b1;                              // (iocap)
                            dcache_req_is_x87_r <= 1'b0;                                  // (pgcap)
                            latch_biu_meta(2'd0, first_half_bytes(linear_addr[1:0]) - 2'd1,
                                           linear_addr[1:0], 1'b0, 1'b0);
                        end
                    end else begin
                        // synthesis translate_off
                        if (TRACE_PAGING_EN && idle_mem_req)
                            $display("PG_UNIT CAPTURE: linear=%08x size=%0d wr=%0d crossing=%0d",
                                     linear_addr, mem_op_size, mem_write, idle_mem_crossing);
                        // synthesis translate_on

                        latch_mem_request(linear_addr, idle_mem_crossing);
                        rd_ind_active <= mem_rd_ind;
                    end
                end

                // P2i Lab (pgcap, timing only, 2026-12-20): the address and the code that a refused fetch reports are taken in every
                // clock in which a fetch waits here; only pf_fault still asks whether the data side wants the unit (behind its
                // segment check). The prefetch reads them with pf_fault alone, in the clock after this one. Check "P2I PGCAP".
                // +p2i_pgcap_break (simulation only, a broken version for it): they are left as they were.
                if (idle_pf_req && !pgcap_break_sim) begin
                    pf_fault_addr <= pf_linear_addr;
                    pf_fault_code <= {(pf_cpl == 2'd3), 1'b0, 1'b1};
                end
                if (idle_pf_req && !idle_mem_capture) begin
                    if (fast_pf_candidate) begin
                        // Completion is tracked by pf_fast_pending, allowing
                        // demand translation to proceed in parallel.
                    end else if (pg_enable && pf_tlb_match && tlb_hit) begin
                        // Permission fail: silently fault, ack prefetch. (pgcap: the address and the code, above)
                        pf_fault <= 1'b1;
                        pf_ack_toggle_r <= ~pf_ack_toggle_r;
                    end else if (pf_tlb_match) begin
                        // TLB miss: start page walk for prefetch
                        // For prefetch walks, use supervisor read permissions
                        req_is_write <= 1'b0;
                        req_cpl <= pf_cpl;
                        walk_request <= 1'b1;
                        state <= PG_PF_WALKING;
                    end
                end

                // Fault-gated control/state updates for the captured request.
                if (idle_mem_req) begin
                    mem_accepted_r <= 1'b1;
                    ms_ref <= 1'b1;
                    if (mem_is_io || idle_inta_req) begin
                        dcache_req_valid_r <= 1'b1;
                        if (!idle_io_crossing) begin
                            dcache_req_is_io_r <= mem_is_io;
                            dcache_req_is_inta_r <= idle_inta_req;
                            fast_path_pending <= 1'b1;
                        end else begin
                            dcache_req_is_io_r <= 1'b1;                                   // (pgcap: not an x87 port, above)
                            dcache_req_is_inta_r <= 1'b0;
                            state <= PG_CROSS_WAIT1;
                        end
                    end else if (pretrans_accept) begin
                        latch_biu_meta(2'd0, op_size_bytes_m1(mem_op_size),
                                       linear_addr[1:0], 1'b0, 1'b0);
                        fast_path_pending <= 1'b1;
                    end else if (early_wr_accept) begin
                        latch_biu_meta(2'd0, op_size_bytes_m1(mem_op_size),
                                       linear_addr[1:0], 1'b0, 1'b0);
                        ms_ref <= 1'b0;
                    end else begin
                        state <= PG_MEM_TLB;
                        // Loop 1: precompute (from the live TLB) whether this
                        // memory write will post next cycle, so the post-write
                        // DLY grace carries no live TLB cone into uc_exec.
                        write_will_post <= mem_write && live_store_posts;
                    end
                end
            end

            PG_MEM_TLB: begin
                if (req_perm_fault) begin
                    raise_perm_fault(req_linear, req_is_write, slow_is_user_mode);
                end else if (req_can_translate) begin
                    if (req_look) begin                                // (xpw)
                        // P2i Lab (cwx, 2026-12-11): a check that crosses a doubleword goes through
                        // PG_CROSS_PREP2, which loads the second half's address into the TLB lookup
                        // (cross2_lookup_load), as a write's second half does. Straight to
                        // PG_CROSS_TLB2, it looked at the first half's page again: a check of a
                        // doubleword ending in an absent page passed (ENTER; the direct x87 m64 / m80
                        // stores, whose write then faulted after the command: gen_pf_matrix.py *_l).
                        // After a walk too (tlbrw).
                        // P2i Lab (cwx2, 2026-12-12): only a check whose second half is in the next
                        // page (req_cross_page), paging on. Otherwise the TLB lookup already holds
                        // the second half's page, or paging is off and no page is looked at:
                        // PG_CROSS_TLB2 at once is right there, one cycle sooner, as before cwx
                        // (which added that cycle to every check crossing a doubleword, in real
                        // mode too).
                        if (req_crossing && req_cross_page && pg_enable)
                            state <= PG_CROSS_PREP2;
                        else if (req_crossing)
                            state <= PG_CROSS_TLB2;
                        else
                            complete_mem_request();
                    end else if (req_mem_dcache_accept) begin
                        if (req_crossing) begin
                            latch_biu_meta(2'd0, first_half_bytes(req_offset) - 2'd1,
                                           req_offset, 1'b0, 1'b0);
                            state <= req_mem_posted_done ? PG_CROSS_PREP2 : PG_CROSS_WAIT1;
                        end else begin
                            latch_biu_meta(2'd0, op_size_bytes_m1(req_op_size),
                                           req_offset, 1'b0, 1'b0);
                            if (req_mem_posted_done) begin
                                ms_ref <= 1'b0;
                                fast_path_pending <= 1'b0;
                                state <= PG_IDLE;
                            end else begin
                                fast_path_pending <= 1'b1;
                                state <= PG_IDLE;
                                mem_dly_grace <= !rd_ind_active;    // for optimistic read release
                            end
                        end
                    end
                end else begin
                    walk_request <= 1'b1;
                    state <= PG_WALKING;
                    if (walkq) begin            // the directory entry's read (the address: below)
                        dcache_req_valid_r <= 1'b1;
                        walk_biu_pending <= 1'b1;
                        latch_biu_meta(2'd0, 2'd0, 2'b00, 1'b0, 1'b1);
                        opr_is_write_r <= 1'b0;
                    end
                end
                // P2i Lab (walkq): no request register is in use in this state (check WALKQ REG), so
                // the directory entry's read is made ready whether the TLB hits or not.
                if (walkq) begin
                    dcache_req_phys_addr_r <= walkq_pde_addr;
                    dcache_req_write_r <= 1'b0;
                    dcache_req_be_r <= 4'b1111;
                end
            end

            PG_WALKING: begin
                if (walker_issue_ready && cache_lookup_granted)
                    emit_walker_biu_req();

                if (walk_done) begin
                    if (walk_fault) begin
                        raise_walk_fault(req_linear, walk_fault_code);
                    end else if (req_look) begin                       // (xpw)
                        if (req_crossing) begin
                            // P2i Lab (tlbrw): one clock between the TLB's write and the second half's look: inside one page that is the same word
                            state <= (tlbrw_break_sim == 2'd2) ? PG_CROSS_TLB2 : PG_CROSS_PREP2;
                        end else begin
                            complete_mem_request();
                        end
                    end else if (cache_lookup_granted) begin
                        automatic logic [31:0] phys = {walk_result_pfn, req_linear[11:0]};
                        if (req_crossing) begin
                            emit_first_half(phys);
                            state <= PG_CROSS_WAIT1;
                        end else begin
                            emit_single(phys);
                            // Don't ack yet - ack on dcache_req_complete via fast_path_pending
                            fast_path_pending <= 1'b1;
                            state <= PG_IDLE;
                        end
                    end else begin
                        state <= PG_WALK_LOOKUP;
                    end
                end
            end

            PG_WALK_LOOKUP: begin
                if (cache_lookup_granted) begin
                    automatic logic [31:0] phys = {walk_result_pfn, req_linear[11:0]};
                    if (req_crossing) begin
                        emit_first_half(phys);
                        state <= PG_CROSS_WAIT1;
                    end else begin
                        emit_single(phys);
                        fast_path_pending <= 1'b1;
                        state <= PG_IDLE;
                    end
                end
            end

            PG_CROSS_WAIT1: begin
                if (dcache_rq_done_mem) begin                          // (walkend)
                    state <= PG_CROSS_PREP2;
                end
            end

            PG_CROSS_PREP2: begin
                // Break the same-cycle cache-complete -> next TLB lookup enable path.
                state <= PG_CROSS_TLB2;
            end

            PG_CROSS_TLB2: begin
                if (req_is_io) begin
                    // IO crossing: no TLB needed, emit second half directly
                    emit_second_half(req_linear2);
                    dcache_req_is_io_r <= 1'b1;
                    state <= PG_CROSS_WAIT2;
                end else if (!pg_enable) begin
                    if (req_check_only) begin
                        complete_mem_request();
                    end else if (cache_lookup_granted) begin
                        emit_second_half(req_linear2);
                        state <= PG_CROSS_WAIT2;
                    end
                end else if (tlb_ok_mem || tlb_ok_vga) begin                                          // (tlbway)
                    if (req_check_only) begin
                        complete_mem_request();
                    end else if (xpw_look) begin                       // (xpw)
                        xpw_ok_r <= 1'b1;
                        state <= PG_XPW_BACK;
                    end else if (cache_lookup_granted) begin
                        emit_second_half(tlb_physical_addr);
                        state <= PG_CROSS_WAIT2;
                    end
                end else if (tlb_refused) begin
                    raise_perm_fault(req_linear2, req_is_write, slow_is_user_mode);
                end else begin
                    walk_request <= 1'b1;
                    state <= PG_CROSS_WALK2;
                end
            end

            PG_CROSS_WALK2: begin
                if (walker_issue_ready && cache_lookup_granted)
                    emit_walker_biu_req();

                if (walk_done) begin
                    if (walk_fault) begin
                        raise_walk_fault(req_linear2, walk_fault_code);
                    end else if (req_check_only) begin
                        complete_mem_request();
                    end else if (xpw_look) begin                       // (xpw)
                        xpw_ok_r <= 1'b1;
                        state <= PG_XPW_BACK;
                    end else if (cache_lookup_granted) begin
                        automatic logic [31:0] phys2 = {walk_result_pfn, req_linear2[11:0]};
                        emit_second_half(phys2);
                        state <= PG_CROSS_WAIT2;
                    end else begin
                        state <= PG_CROSS_LOOKUP2;
                    end
                end
            end

            PG_CROSS_LOOKUP2: begin
                if (cache_lookup_granted) begin
                    automatic logic [31:0] phys2 = {walk_result_pfn, req_linear2[11:0]};
                    emit_second_half(phys2);
                    state <= PG_CROSS_WAIT2;
                end
            end

            PG_CROSS_WAIT2: begin
                if (dcache_rq_done_mem)                                // (walkend)
                    complete_mem_request();
            end

            // P2i Lab (xpw): the lookup register takes the first page again (tlb_lookup_addr_load); the write follows as before.
            PG_XPW_BACK: state <= PG_MEM_TLB;

            PG_PF_WALKING: begin
                if (walker_issue_ready && cache_lookup_granted)
                    emit_walker_biu_req();

                if (walk_done) begin
                    if (pf_redirect_queued) begin
                        pf_ack_toggle_r <= ~pf_ack_toggle_r;
                        state <= PG_IDLE;
                    end else if (walk_old && (cr3walk_break_sim != 2'd2)) begin
                        state <= PG_IDLE;                      // P2i Lab (cr3walk): the former tables' answer: the line is looked up again
                    end else if (walk_fault) begin
                        // Prefetch page fault: silently ack with fault flag.
                        // The fetch's own address: the lookup register is
                        // re-selected each cycle and may hold another by now.
                        ack_prefetch_fault(pf_linear_addr, walk_fault_code);
                        state <= PG_IDLE;
                    end else if (cache_lookup_granted) begin
                        // Walk succeeded, emit BIU request with translated address
                        automatic logic [31:0] pf_phys = {walk_result_pfn, pf_linear_addr[11:0]};
                        emit_pf_biu_req(pf_phys);
                        state <= PG_PF_BIU_WAIT;
                    end else begin
                        state <= PG_PF_LOOKUP;
                    end
                end
            end

            PG_PF_LOOKUP: begin
                if (pf_redirect_queued) begin
                    pf_ack_toggle_r <= ~pf_ack_toggle_r;
                    state <= PG_IDLE;
                end else if (cache_lookup_granted) begin
                    automatic logic [31:0] pf_phys = {walk_result_pfn, pf_linear_addr[11:0]};
                    emit_pf_biu_req(pf_phys);
                    state <= PG_PF_BIU_WAIT;
                end
            end

            PG_PF_BIU_WAIT: begin
                if (icache_req_complete)
                    pf_ack_toggle_r <= ~pf_ack_toggle_r; // registered ack
            end

            default: state <= PG_IDLE;
        endcase
        // P2i Lab (acklast): out of PG_PF_BIU_WAIT; behind the case, so that the cache's hit comes last in the state
        if (pf_wait_done)
            state <= PG_IDLE;
    end
end

// Latch mem request parameters (shared by crossing and TLB miss paths)
task automatic latch_mem_request(input [31:0] addr, input crossing);
    req_linear <= addr;
    req_is_write <= is_write_access;
    // synthesis translate_off
    p2i_pw_size <= mem_op_size;                                                        // (pgwd)
    req_wdata <= mem_wdata;
    p2i_pw_off <= addr[1:0];
    // synthesis translate_on
    req_cpl <= cpl;
    req_crossing <= crossing;
    req_check_only <= mem_check_only;
    xpw_ok_r <= 1'b0;                                                                  // (xpw)
    req_linear2 <= {addr[31:2] + 30'd1, 2'b00};
    req_is_io <= 1'b0;
endtask

task automatic latch_biu_meta(
    input [1:0] opr_offset,
    input [1:0] opr_bytes,
    input [1:0] phys_low,
    input       suppress,
    input       is_walk
);
    opr_offset_r <= opr_offset;
    opr_bytes_r <= opr_bytes;
    opr_suppress_r <= suppress;
    opr_phys_low_r <= phys_low;
    opr_is_walk_r <= is_walk;
endtask

task automatic complete_mem_request();
    ms_ref <= 1'b0;
    state <= PG_IDLE;
endtask

task automatic raise_perm_fault(
    input [31:0] fault_addr,
    input        fault_is_write,
    input        fault_is_user
);
    cr2_reg <= fault_addr;
    page_fault <= 1'b1;
    fault_code <= {fault_is_user, fault_is_write, 1'b1};
    complete_mem_request();
endtask

task automatic raise_walk_fault(
    input [31:0] fault_addr,
    input [2:0]  walk_code
);
    cr2_reg <= fault_addr;
    page_fault <= 1'b1;
    fault_code <= walk_code;
    complete_mem_request();
endtask

task automatic ack_prefetch_fault(
    input [31:0] fault_addr,
    input [2:0]  walk_code
);
    pf_fault <= 1'b1;
    pf_fault_addr <= fault_addr;
    pf_fault_code <= walk_code;
    pf_ack_toggle_r <= ~pf_ack_toggle_r;
endtask

task automatic emit_walker_biu_req();
    dcache_req_valid_r <= 1'b1;
    dcache_req_phys_addr_r <= walker_mem_addr;
    dcache_req_write_r <= walker_mem_wr;
    dcache_req_be_r <= 4'b1111;
    // synthesis translate_off
    dcache_req_wdata_r <= walker_mem_wdata;                                            // (pgwd)
    // synthesis translate_on
    dcache_io_wdata_valid_r <= 1'b0;
    dcache_req_is_io_r <= 1'b0;
    dcache_req_is_inta_r <= 1'b0;
    opr_is_write_r <= 1'b0;
    latch_biu_meta(2'd0, 2'd0, 2'b00, 1'b0, 1'b1);
    walk_biu_pending <= 1'b1;
endtask

// Emit a single non-crossing request
task automatic emit_single(input [31:0] phys_addr);
    dcache_req_valid_r <= 1'b1;
    dcache_req_phys_addr_r <= phys_addr;
    dcache_req_write_r <= req_is_write;
    // req_offset == phys_addr[1:0] (paging preserves bits [11:0])
    dcache_req_be_r <= calc_be(req_op_size, req_offset);
    // synthesis translate_off
    dcache_req_wdata_r <= shift_write_data(req_wdata, p2i_pw_size, p2i_pw_off);        // (pgwd)
    // synthesis translate_on
    dcache_io_wdata_valid_r <= 1'b0;
    dcache_req_is_io_r <= 1'b0;
    dcache_req_is_inta_r <= 1'b0;
    latch_biu_meta(2'd0, op_size_bytes_m1(req_op_size),
                   req_offset, 1'b0, 1'b0);
    // synthesis translate_off
    if (TRACE_PAGING_EN)
        $display("PG_UNIT EMIT SINGLE: phys=%08x be=%04b wr=%0d",
                 phys_addr, calc_be(req_op_size, req_offset), req_is_write);
    // synthesis translate_on
endtask

// Emit first half of a crossing request
task automatic emit_first_half(input [31:0] phys_addr);
    dcache_req_valid_r <= 1'b1;
    dcache_req_phys_addr_r <= phys_addr;
    dcache_req_write_r <= req_is_write;
    dcache_req_be_r <= calc_be_first(req_op_size, req_offset);
    // synthesis translate_off
    dcache_req_wdata_r <= split_write_first(req_wdata, p2i_pw_off, p2i_pw_size);       // (pgwd)
    // synthesis translate_on
    dcache_io_wdata_valid_r <= 1'b0;
    dcache_req_is_io_r <= 1'b0;
    dcache_req_is_inta_r <= 1'b0;
    latch_biu_meta(2'd0, first_half_bytes(req_offset) - 2'd1,
                   req_offset, 1'b0, 1'b0);
    // synthesis translate_off
    if (TRACE_PAGING_EN)
        $display("PG_UNIT EMIT FIRST: phys=%08x be=%04b wr=%0d offset=%0d",
                 phys_addr, calc_be_first(req_op_size, req_offset), req_is_write, req_offset);
    // synthesis translate_on
endtask

// Emit second half of a crossing request
task automatic emit_second_half(input [31:0] phys_addr);
    automatic logic [1:0] fb = first_half_bytes(req_offset);
    dcache_req_valid_r <= 1'b1;
    dcache_req_phys_addr_r <= phys_addr;
    dcache_req_write_r <= req_is_write;
    dcache_req_be_r <= calc_be_second(req_op_size, req_offset);
    // synthesis translate_off
    dcache_req_wdata_r <= split_write_second(req_wdata, p2i_pw_off, p2i_pw_size);      // (pgwd)
    // synthesis translate_on
    dcache_io_wdata_valid_r <= 1'b0;
    dcache_req_is_io_r <= 1'b0;
    dcache_req_is_inta_r <= 1'b0;
    latch_biu_meta(fb, second_half_bytes(req_offset, req_op_size) - 2'd1,
                   2'b00, 1'b0, 1'b0);
    // synthesis translate_off
    if (TRACE_PAGING_EN)
        $display("PG_UNIT EMIT SECOND: phys=%08x be=%04b wr=%0d opr_offset=%0d",
                 phys_addr, calc_be_second(req_op_size, req_offset), req_is_write, fb);
    // synthesis translate_on
endtask

// Emit prefetch BIU request (always DWORD read, no crossing)
task automatic emit_pf_biu_req(input [31:0] phys_addr);
    icache_req_valid_r <= 1'b1;
    icache_req_phys_addr_r <= phys_addr;
endtask

// synthesis translate_off
always_ff @(posedge clk)
    if (reset_n && fast_opr_commit && dcache_read_complete && !opr_is_walk_r &&
        !opr_is_write_r && !opr_suppress_r)
        $fatal(1, "simultaneous demand and RD_FAST OPR_R commits");
// synthesis translate_on

// synthesis translate_off
// P2i Lab: REQOFF check (reqoff), every clock edge out of reset: the request address equals the old
// priority chain over pretrans_present, early_present, early_idx_drive and req_mem_present (a
// combinational identity on the current signals). Coverage: edges presenting a pretranslated read
// (the case +p2i_reqoff_break=1 breaks).
wire [19:0] p2i_ro_frame_old = pretrans_present ? pretrans_phys[31:12] :
                               early_present    ? early_phys[31:12] :
                               req_mem_present  ? req_mem_phys[31:12] :
                                                  dcache_req_phys_addr_r[31:12];
wire [11:0] p2i_ro_off_old   = pretrans_present ? pretrans_phys[11:0] :
                               early_idx_drive  ? linear_addr[11:0] :
                               req_mem_present  ? req_linear[11:0] :
                                                  dcache_req_phys_addr_r[11:0];
integer p2i_ro_pre_n = 0;
always @(posedge clk) begin
    if (reset_n && ((dcache_req_valid && ({dcache_req_frame, dcache_req_offset} !== {p2i_ro_frame_old, p2i_ro_off_old})) ||      // (reqadr)
                    (dcache_req_preread_priority && (dcache_req_offset !== p2i_ro_off_old))))
        $fatal(1, "P2I REQOFF: address %05x%03x, old %05x%03x (mem_req %b pretrans %b early %b idx %b mem %b)",
               dcache_req_frame, dcache_req_offset, p2i_ro_frame_old, p2i_ro_off_old, mem_req,
               pretrans_present, early_present, early_idx_drive, req_mem_present);
    if (reset_n && pretrans_present)
        p2i_ro_pre_n <= p2i_ro_pre_n + 1;
end
final $display("[paging_unit] reqoff coverage: edges presenting a pretranslated read %0d", p2i_ro_pre_n);
// synthesis translate_on

// synthesis translate_off
// P2I XPW: the first half of a write that goes on in the next page, paging on: that page has been looked at; and its second half is
// not refused any more. Coverage: such writes, those refused at the second page, looks that walked for it.
longint p2i_xpw_n = 0, p2i_xpw_f = 0, p2i_xpw_w = 0;
wire    p2i_xpw_wr = req_is_write && !req_check_only && !req_is_io && req_crossing && req_cross_page && pg_enable;
always @(posedge clk) if (reset_n) begin
    if ((state == PG_CROSS_PREP2) && p2i_xpw_wr && !xpw_look) begin
        p2i_xpw_n <= p2i_xpw_n + 1;
        if (!xpw_ok_r)
            $fatal(1, "P2I XPW: a write at %08x wrote its first half before its second page was looked at", req_linear);
    end
    if (((state == PG_CROSS_TLB2) || (state == PG_CROSS_WALK2)) && p2i_xpw_wr) begin
        if ((state == PG_CROSS_TLB2) ? tlb_refused : (walk_done && walk_fault)) begin
            p2i_xpw_f <= p2i_xpw_f + 1;
            if (!xpw_look)
                $fatal(1, "P2I XPW: a write at %08x was refused at its second page behind its first half", req_linear);
        end
        if ((state == PG_CROSS_WALK2) && walk_done) p2i_xpw_w <= p2i_xpw_w + 1;
    end
end
final $display("[paging_unit] xpw coverage: writes into two pages %0d, refused at the second %0d, walks for it %0d", p2i_xpw_n, p2i_xpw_f, p2i_xpw_w);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (walkq): checks, both walks. "P2I WALKQ REG": the request registers are free in PG_MEM_TLB, and
// the table entry's read is a walker's read. "P2I WALKQ MISMATCH", at the end of each walk: the entries
// were read at the addresses the request and the directory entry give, and the entries written are
// those with a bit to set (both for the former walk), each with its bits set. Coverage: walks by the
// number of entries they wrote.
logic [31:0] p2i_wq_r0, p2i_wq_r1, p2i_wq_a0, p2i_wq_a1, p2i_wq_d0, p2i_wq_d1;
integer      p2i_wq_rn = 0, p2i_wq_wn = 0;
integer      p2i_wq_n = 0, p2i_wq_n0 = 0, p2i_wq_n1 = 0, p2i_wq_n2 = 0, p2i_wq_nf = 0, p2i_wq_np = 0;
wire         p2i_wq_acc = dcache_req_valid_r && dcache_req_accepted && walk_biu_pending;
wire         p2i_wq_s0 = !walker_inst.walkq || !walker_inst.pde[PTE_A];
wire         p2i_wq_s1 = !walker_inst.walkq || !walker_inst.pte[PTE_A] ||
                         (walker_inst.saved_is_write && !walker_inst.pte[PTE_D]);
wire [31:0]  p2i_wq_e0 = walker_inst.pde | (32'h1 << PTE_A);
wire [31:0]  p2i_wq_e1 = walker_inst.pte | (32'h1 << PTE_A) | (walker_inst.saved_is_write ? (32'h1 << PTE_D) : 32'h0);
always @(posedge clk) if (reset_n) begin
    if (walkq && (state == PG_MEM_TLB) &&
        (dcache_req_valid_r || walk_biu_pending || dcache_req_is_io_r || dcache_req_is_inta_r || dcache_req_is_x87_r ||
         dcache_io_wdata_valid_r))
        $fatal(1, "P2I WALKQ REG: a request register is in use in PG_MEM_TLB (valid %b walk %b io %b)",
               dcache_req_valid_r, walk_biu_pending, dcache_req_is_io_r);
    if (walker_chain && (dcache_req_valid_r || dcache_req_write_r || (dcache_req_be_r != 4'b1111) || !opr_is_walk_r ||
                         opr_is_write_r || dcache_req_is_io_r || dcache_req_is_inta_r || dcache_io_wdata_valid_r))
        $fatal(1, "P2I WALKQ REG: the table entry's read is not a walker's read, or meets another request");
    if (walk_request) begin
        p2i_wq_rn <= p2i_wq_acc ? 1 : 0;
        p2i_wq_wn <= 0;
        if (p2i_wq_acc) p2i_wq_r0 <= dcache_req_phys_addr_r;
    end else if (p2i_wq_acc) begin
        if (dcache_req_write_r) begin
            p2i_wq_wn <= p2i_wq_wn + 1;
            if (p2i_wq_wn == 0) begin p2i_wq_a0 <= dcache_req_phys_addr_r; p2i_wq_d0 <= dcache_req_wdata_r; end
            else begin p2i_wq_a1 <= dcache_req_phys_addr_r; p2i_wq_d1 <= dcache_req_wdata_r; end
        end else begin
            p2i_wq_rn <= p2i_wq_rn + 1;
            if (p2i_wq_rn == 0) p2i_wq_r0 <= dcache_req_phys_addr_r;
            else p2i_wq_r1 <= dcache_req_phys_addr_r;
        end
    end
    if (walk_done) begin
        p2i_wq_n <= p2i_wq_n + 1;
        if (state == PG_PF_WALKING) p2i_wq_np <= p2i_wq_np + 1;
        if (walk_fault) p2i_wq_nf <= p2i_wq_nf + 1;
        else if (p2i_wq_wn == 0) p2i_wq_n0 <= p2i_wq_n0 + 1;
        else if (p2i_wq_wn == 1) p2i_wq_n1 <= p2i_wq_n1 + 1;
        else p2i_wq_n2 <= p2i_wq_n2 + 1;
        if ((p2i_wq_rn != (walker_inst.pde[PTE_P] ? 2 : 1)) || (p2i_wq_r0 !== walker_inst.pde_addr) ||
            (walker_inst.pde[PTE_P] && (p2i_wq_r1 !== walker_inst.pte_addr)))
            $fatal(1, "P2I WALKQ MISMATCH: %0d entries read at %08x %08x, asked %08x %08x", p2i_wq_rn, p2i_wq_r0, p2i_wq_r1,
                   walker_inst.pde_addr, walker_inst.pte_addr);
        if (walk_fault ? (p2i_wq_wn != 0) :
            ((p2i_wq_wn != ((p2i_wq_s0 ? 1 : 0) + (p2i_wq_s1 ? 1 : 0))) ||
             (p2i_wq_s0 && ((p2i_wq_a0 !== walker_inst.pde_addr) || (p2i_wq_d0 !== p2i_wq_e0))) ||
             (p2i_wq_s1 && (((p2i_wq_s0 ? p2i_wq_a1 : p2i_wq_a0) !== walker_inst.pte_addr) ||
                            ((p2i_wq_s0 ? p2i_wq_d1 : p2i_wq_d0) !== p2i_wq_e1)))))
            $fatal(1, "P2I WALKQ MISMATCH: entries %08x %08x (write %0d fault %0d), written %0d: %08x = %08x, %08x = %08x",
                   walker_inst.pde, walker_inst.pte, walker_inst.saved_is_write, walk_fault, p2i_wq_wn,
                   p2i_wq_a0, p2i_wq_d0, p2i_wq_a1, p2i_wq_d1);
    end
end
final $display("[paging_unit] walkq coverage: walks %0d (for the fetch %0d), entries written: none %0d, one %0d, both %0d; faults %0d",
               p2i_wq_n, p2i_wq_np, p2i_wq_n0, p2i_wq_n1, p2i_wq_n2, p2i_wq_nf);
// synthesis translate_on

endmodule
