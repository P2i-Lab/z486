//
// Memory Unit
// Connects the bus interface unit and the cache unit
//
module memory #(
    parameter PROTECT_UMA_ROM = 0,
    parameter ENABLE_SHARED_MAILBOX = 0,
    parameter DCACHE_SET_BITS = 7,
    parameter DCACHE_LINE_WRAP = 0,
    parameter ICACHE_SET_BITS = 7,
    parameter ENABLE_X87 = 0,
    parameter ENABLE_DEVICE_MMIO = 0,
    parameter [31:0] DEVICE_MMIO_MASK = 32'hff00_0000
) (
    input              clk,
    input              reset_n,
    input              a20_enable,
    input              cache_enable,  // Dev menu: L1 caches on
    input       [2:0]  ramin,         // P2i Lab (ramin): the installed RAM (z486_pkg.sv)
    input              x87_off,       // Dev menu: no coprocessor
    input              device_mmio_enable,
    input      [31:0]  device_mmio_base,

    // Paging-unit demand request
    input              dcache_req_valid,
    input      [31:0]  dcache_req_phys_addr_raw,
    input      [11:0]  dcache_req_preread_offset,
    input              dcache_req_preread_priority,
    input              dcache_req_write,
    input       [3:0]  dcache_req_be,
    input      [31:0]  dcache_req_wdata,
    input      [31:0]  dcache_direct_wdata,
    input      [31:0]  store_wdata_live,     // P2i Lab (stdat): the word's store data, not placed (z486.sv mem_wdata)
    input              store_wd_own,         // P2i Lab (stnear, data_access.sv): the same by its parts
    input      [31:0]  store_wd_dest,
    input      [31:0]  store_wd_rest,
    input              dcache_wd_live,       // P2i Lab (stdat): the demand request's data are these (paging_unit.sv)
    input       [1:0]  dcache_wd_off,
    input       [1:0]  dcache_wd_size,
    input              fast_store_other,     // P2i Lab (stdat): the direct store's data are fast_store_wdata (data_access.sv)
    input       [1:0]  fast_store_off,
    input              fast_store_own,       // P2i Lab (stown): the cache request's address is the direct store port's, taken or not
    input              dcache_req_is_io,
    input              dcache_req_is_inta,
    input              dcache_req_is_x87,
    input              dcache_req_is_vga_mem,
    // P2i Lab (tlbway): the request's class, and what can be accepted (paging_unit.sv)
    input              dcache_req_c,
    input              dcache_req_v,
    input              dcache_rq_reg_c,
    input              dcache_rq_reg_v,
    input              dcache_rq_reg_wr,
    input              dcache_rq_io,
    input              dcache_rq_x87,
    input              dcache_rq_tlb,
    input      [31:12] dcache_rq_tlb_frame,
    input      [31:12] dcache_rq_oth_frame,
    output             dcache_rdy_rd,
    output             dcache_rdy_wr,
    output             dcache_rdy_x,
    output             dcache_rdy_xwr,
    output             dcache_req_mmio,
    output             dcache_rq_reg_acc,
    output             dcache_rq_done,
    output             dcache_rq_done_mem,  // P2i Lab (walkend)
    output             dcache_rq_end_o,     // P2i Lab (msend)
    output             dcache_req_accepted, // Request ownership transferred
    output             dcache_req_complete, // Read or write operation completed
    output             dcache_read_complete, // Read data is valid this cycle
    output     [31:0]  dcache_rdata,
    output             dcache_rd_sink,       // P2i Lab: bus_unit's x87_sink (dcache_rdata = all ones)
    output     [31:0]  dcache_rdata_normal,  // P2i Lab: bus_unit's normal_rdata
    output             dcache_rd_normal_done, // P2i Lab (walkrd): its valid
    output             dcache_rd_bus,         // P2i Lab (oprlate): the bus's data (dcache_rd_din), not the cache's (dcache_rd_cache)
    output     [31:0]  dcache_rd_din,
    output     [31:0]  dcache_rd_cache,

    // Retained, already-qualified physical store from a microcode fast path.
    // Acceptance transfers irrevocable ownership to the ordinary cache/store
    // queue; the cache may perform its internal enqueue on the following edge.
    input              fast_store_valid,
    input              fast_store_yield,     // P2i Lab (spre): the next load's D2 probe is beside it
    input              fast_store_vnf,       // P2i Lab (fsnf): fast_store_valid before its own segment check
    input      [31:0]  fast_store_phys_addr_raw,
    input       [3:0]  fast_store_be,
    input      [31:0]  fast_store_wdata,
    output             fast_store_accepted,
    input              fmv_vid_wr,           // P2i Lab (fmvid, bus_unit.sv): REP MOVSD's short loop writes to the video memory
    input              fmv_vid_push,
    input      [31:2]  fmv_vid_addr,
    input              st_vid_push,          // P2i Lab (vst): the direct port's store goes to the video memory's queue
    input              st_vid_own,           //   the paging unit is idle
    output             vwq_full,
    output             dcache_wr_ready,      // the L1 takes a direct store this cycle (registered)

    // Non-owning hardwired-load preread. A miss is retried through the demand
    // request interface above; this port never starts a fill by itself.
    input              dcache_vipt_probe_valid,
    input              dcache_vipt_probe_d2,      // P2i Lab (probesel): it is a direct load's at its issue
    input      [11:0]  dcache_vipt_pra_sum,       // P2i Lab (prad, l1_cache.sv)
    input      [11:0]  dcache_vipt_pra_oth,
    input              dcache_vipt_pra_ea,
    input              dcache_vipt_pra_iss,
    input      [1:0]   dcache_vipt_pra_ld,
    input      [11:0]  dcache_vipt_probe_offset,
    output             dcache_vipt_probe_ready,
    output             dcache_vipt_probe_accepted,
    output             dcache_vipt_probe_direct_accepted,
    output             dcache_vipt_probe_share_cand,   // P2i Lab (pshare)
    output             dcache_vipt_share_eq_q,
    input              dcache_vipt_resolve_valid,
    input      [31:0]  dcache_vipt_resolve_phys_addr_raw,
    input      [31:0]  dcache_vipt_resolve_phys_a_raw,   // P2i Lab (tlbsel): the resolve address's sources
    input      [31:0]  dcache_vipt_resolve_phys_b_raw,
    input              dcache_vipt_resolve_sel_a,
    output             dcache_vipt_resolve_hit,
    output             dcache_vipt_hit_core,  // P2i Lab: the same hit without resolve_valid
    output     [31:0]  dcache_vipt_resolve_data,
    input      [1:0]   dcache_vipt_res_lane,       // P2i Lab (hvfold, l1_cache.sv)
    input      [1:0]   dcache_vipt_res_tb,
    output     [16:0]  dcache_vipt_res_ba,
    output     [16:0]  dcache_vipt_res_bb,
    input              dcache_vipt_resolve_fill,
    input              dcache_nl_on,               // P2i Lab (nlm): a copy to the video memory: the source's next line is asked for ahead
    output             dcache_vipt_fill_start,
    output             dcache_vipt_miss_retry,     // P2i Lab (fillrp): the miss may be tried again
    output             dcache_fill_wr_open,        // P2i Lab (sthold): a store that comes now is held behind a fill
    output             dcache_vipt_fill_resp_valid,
    output     [31:0]  dcache_vipt_fill_resp_data,
    output             dcache_fill_now,            // P2i Lab (dinmem): see l1_cache.sv
    output      [3:0]  dcache_fill_sq_be,
    output     [31:0]  dcache_fill_sq_data,
    output     [31:0]  dcache_fill_dout_r,

    // x87 data-port response
    output             x87_req_selected,    // Route demand request to x87 port space
    input              x87_req_accepted,
    input              x87_req_complete,
    input              x87_read_complete,
    input      [31:0]  x87_rdata,

    // Paging-unit instruction request
    input              icache_req_valid,
    input      [31:0]  icache_req_phys_addr_raw,
    output             icache_req_accepted, // Prefetch request ownership transferred
    output             icache_req_complete, // Full instruction line is valid
    output     [127:0] icache_rdata,
    input              icache_vid_go,       // P2i Lab (vidcode, l1_icache.sv): the program needs the line: read the video memory too
    output             icache_vid_ref,      //   with icache_req_complete: a line of the video memory, not read

    // External memory writers invalidate both caches.
    input      [31:0]  snoop_addr,
    input              snoop_valid,          // External writer invalidates this line

    // External memory bus
    output     [31:2]  addr,
    output      [3:0]  be,
    output      [7:0]  burstcount,
    output             line_read,             // Request is one complete cache line
    output      [2:0]  req_src_v,             // P2i Lab (ramsel): the request's sources (bus_unit.sv)
    output     [31:13] req_src_x,
    output     [31:13] req_src_d,
    output     [31:13] req_src_i,
    output     [12:10] req_src_xl,            // P2i Lab (bisel)
    output     [12:10] req_src_dl,
    output     [12:10] req_src_il,
    input      [31:0]  din,
    input      [127:0] line_din,
    output     [31:0]  dout,
    output             valid,                // External request is present
    input              ready,                // External request was accepted
    output             write,
    output             io,
    input              resp_valid,           // External read beat returned
    input              line_resp_valid,      // Complete aligned line returned
    output             posted,               // P2i Lab (vpost): the request is a posted write to the video memory
    input              post_ready,           //   the system has taken it in this clock
    output             inta,

    // P2i Lab: the accesses, for the 486 board model (bus486), registered
    output             bm_rd_v,              // a cacheable data read accepted
    output     [27:0]  bm_rd_line,
    output             bm_rd2_v,             // a direct load resolving
    output     [27:0]  bm_rd2_line,
    output             bm_wr_v,              // a cacheable write accepted
    output             bm_code_v,            // a code line accepted
    output     [27:0]  bm_code_line,
    output             bm_unc_v,             // an access around the L1 (video memory, I/O)
    output             bm_unc_wr,
    output             bm_unc_io
);

wire [31:0] dcache_cpu_dout;
assign dcache_rd_din = din;                  // P2i Lab (oprlate)
assign dcache_rd_cache = dcache_cpu_dout;
wire dcache_cpu_ready;
wire dcache_cpu_wr_ready;
assign dcache_wr_ready = dcache_cpu_wr_ready;
wire dcache_cpu_resp_valid;
wire [31:0] dcache_mem_addr;
wire [3:0] dcache_mem_be;
wire [7:0] dcache_mem_burstcount;
wire [31:0] dcache_mem_din;
wire dcache_mem_line_resp_valid;
wire dcache_mem_ready;
wire dcache_mem_resp_valid;
wire dcache_mem_valid;
wire dcache_mem_write;
wire dcache_req_is_device_mmio;
wire [31:0] dcache_req_phys_addr;
wire dcache_stores_drained;
wire [31:0] icache_mem_addr;
wire [3:0] icache_mem_be;
wire [7:0] icache_mem_burstcount;
wire icache_mem_line_resp_valid;
wire icache_mem_ready;
wire icache_mem_resp_valid;
wire icache_mem_valid;
wire normal_cache_req;
wire dcache_read_pending;
wire direct_rd_pending;
wire ext_valid_r;
wire icache_read_pending;
cache_unit #(.PROTECT_UMA_ROM(PROTECT_UMA_ROM), .ENABLE_SHARED_MAILBOX(ENABLE_SHARED_MAILBOX), .DCACHE_SET_BITS(DCACHE_SET_BITS), .DCACHE_LINE_WRAP(DCACHE_LINE_WRAP), .ICACHE_SET_BITS(ICACHE_SET_BITS), .ENABLE_DEVICE_MMIO(ENABLE_DEVICE_MMIO), .DEVICE_MMIO_MASK(DEVICE_MMIO_MASK)) cache_unit_inst (
    // Clock, reset and board configuration
    .clk(clk),
    .reset_n(reset_n),
    .a20_enable(a20_enable),
    .cache_enable(cache_enable),
    .ramin(ramin),                               // P2i Lab (ramin)
    .device_mmio_enable(device_mmio_enable),
    .device_mmio_base(device_mmio_base),
    // Paging unit: demand data request (physical address, before A20 masking)
    .dcache_req_valid(dcache_req_valid),
    .dcache_req_phys_addr_raw(dcache_req_phys_addr_raw),
    .dcache_req_preread_offset(dcache_req_preread_offset),
    .dcache_req_preread_priority(dcache_req_preread_priority),
    .dcache_req_write(dcache_req_write),
    .dcache_req_be(dcache_req_be),
    .dcache_req_wdata(dcache_req_wdata),
    .store_wdata_live(store_wdata_live),     // P2i Lab (stdat)
    .store_wd_own(store_wd_own), .store_wd_dest(store_wd_dest), .store_wd_rest(store_wd_rest),   // P2i Lab (stnear)
    .dcache_wd_live(dcache_wd_live),
    .dcache_wd_off(dcache_wd_off),
    .fast_store_other(fast_store_other),
    .fast_store_off(fast_store_off),
    .fast_store_own(fast_store_own),             // P2i Lab (stown)
    .dcache_req_is_io(dcache_req_is_io),
    .dcache_req_is_inta(dcache_req_is_inta),
    .dcache_req_is_vga_mem(dcache_req_is_vga_mem),
    .dcache_req_c(dcache_req_c),                 // P2i Lab (tlbway)
    .dcache_rq_tlb(dcache_rq_tlb),
    .dcache_rq_tlb_frame(dcache_rq_tlb_frame),
    .dcache_rq_oth_frame(dcache_rq_oth_frame),
    // Execution core: WR_FAST store and VIPT load/RMW preread
    .fast_store_valid(fast_store_valid),
    .fast_store_yield(fast_store_yield),
    .fast_store_vnf(fast_store_vnf),
    .fast_store_phys_addr_raw(fast_store_phys_addr_raw),
    .fast_store_be(fast_store_be),
    .fast_store_wdata(fast_store_wdata),
    .fast_store_accepted(fast_store_accepted),
    .dcache_vipt_probe_valid(dcache_vipt_probe_valid),
    .dcache_vipt_probe_d2(dcache_vipt_probe_d2),
    .dcache_vipt_pra_sum(dcache_vipt_pra_sum), .dcache_vipt_pra_oth(dcache_vipt_pra_oth), .dcache_vipt_pra_ea(dcache_vipt_pra_ea),   // P2i Lab (prad)
    .dcache_vipt_pra_iss(dcache_vipt_pra_iss), .dcache_vipt_pra_ld(dcache_vipt_pra_ld),
    .dcache_vipt_probe_offset(dcache_vipt_probe_offset),
    .dcache_vipt_probe_ready(dcache_vipt_probe_ready),
    .dcache_vipt_probe_accepted(dcache_vipt_probe_accepted),
    .dcache_vipt_probe_direct_accepted(dcache_vipt_probe_direct_accepted),
    .dcache_vipt_probe_share_cand(dcache_vipt_probe_share_cand),   // P2i Lab (pshare)
    .dcache_vipt_share_eq_q(dcache_vipt_share_eq_q),
    .dcache_vipt_resolve_valid(dcache_vipt_resolve_valid),
    .dcache_vipt_resolve_phys_addr_raw(dcache_vipt_resolve_phys_addr_raw),
    .dcache_vipt_resolve_phys_a_raw(dcache_vipt_resolve_phys_a_raw),   // P2i Lab (tlbsel)
    .dcache_vipt_resolve_phys_b_raw(dcache_vipt_resolve_phys_b_raw),
    .dcache_vipt_resolve_sel_a(dcache_vipt_resolve_sel_a),
    .dcache_vipt_resolve_hit(dcache_vipt_resolve_hit),
    .dcache_vipt_hit_core(dcache_vipt_hit_core),
    .dcache_vipt_resolve_data(dcache_vipt_resolve_data),
    .dcache_vipt_res_lane(dcache_vipt_res_lane),       // P2i Lab (hvfold)
    .dcache_vipt_res_tb(dcache_vipt_res_tb),
    .dcache_vipt_res_ba(dcache_vipt_res_ba),
    .dcache_vipt_res_bb(dcache_vipt_res_bb),
    .dcache_vipt_resolve_fill(dcache_vipt_resolve_fill),
    .dcache_nl_on(dcache_nl_on),
    .dcache_vipt_fill_start(dcache_vipt_fill_start),
    .dcache_vipt_miss_retry(dcache_vipt_miss_retry),
    .dcache_fill_wr_open(dcache_fill_wr_open),
    .dcache_vipt_fill_resp_valid(dcache_vipt_fill_resp_valid),
    .dcache_vipt_fill_resp_data(dcache_vipt_fill_resp_data),
    .dcache_fill_now(dcache_fill_now), .dcache_fill_sq_be(dcache_fill_sq_be),                    // P2i Lab (dinmem)
    .dcache_fill_sq_data(dcache_fill_sq_data), .dcache_fill_dout_r(dcache_fill_dout_r),
    // Paging unit: instruction line request (prefetch)
    .icache_req_valid(icache_req_valid),
    .icache_req_phys_addr_raw(icache_req_phys_addr_raw),
    .icache_req_accepted(icache_req_accepted),
    .icache_req_complete(icache_req_complete),
    .icache_rdata(icache_rdata),
    .icache_vid_go(icache_vid_go),               // P2i Lab (vidcode)
    .icache_vid_ref(icache_vid_ref),
    // Bus interface unit: request routing and D-cache CPU response
    .x87_req_selected(x87_req_selected),
    .normal_cache_req(normal_cache_req),
    .dcache_req_is_device_mmio(dcache_req_is_device_mmio),
    .dcache_req_phys_addr(dcache_req_phys_addr),
    .dcache_cpu_ready(dcache_cpu_ready),
    .dcache_cpu_wr_ready(dcache_cpu_wr_ready),
    .dcache_cpu_resp_valid(dcache_cpu_resp_valid),
    .dcache_cpu_dout(dcache_cpu_dout),
    .dcache_stores_drained(dcache_stores_drained),
    // Bus interface unit: line fills and write-buffer drain (KBA/KBWR/KBRD)
    .dcache_mem_valid(dcache_mem_valid),
    .dcache_mem_addr(dcache_mem_addr),
    .dcache_mem_write(dcache_mem_write),
    .dcache_mem_be(dcache_mem_be),
    .dcache_mem_burstcount(dcache_mem_burstcount),
    .dcache_mem_din(dcache_mem_din),
    .dcache_mem_ready(dcache_mem_ready),
    .dcache_mem_resp_valid(dcache_mem_resp_valid),
    .dcache_mem_line_resp_valid(dcache_mem_line_resp_valid),
    .icache_mem_valid(icache_mem_valid),
    .icache_mem_addr(icache_mem_addr),
    .icache_mem_be(icache_mem_be),
    .icache_mem_burstcount(icache_mem_burstcount),
    .icache_mem_ready(icache_mem_ready),
    .icache_mem_resp_valid(icache_mem_resp_valid),
    .icache_mem_line_resp_valid(icache_mem_line_resp_valid),
    .ext_valid_r(ext_valid_r),
    .direct_rd_pending(direct_rd_pending),
    .dcache_read_pending(dcache_read_pending),
    .icache_read_pending(icache_read_pending),
    .din(din),
    .line_din(line_din),
    // External coherence (snoop invalidation)
    .snoop_addr(snoop_addr),
    .snoop_valid(snoop_valid),
    // P2i Lab: the accesses for bus486
    .bm_rd_v(bm_rd_v),
    .bm_rd_line(bm_rd_line),
    .bm_rd2_v(bm_rd2_v),
    .bm_rd2_line(bm_rd2_line),
    .bm_wr_v(bm_wr_v),
    .bm_code_v(bm_code_v),
    .bm_code_line(bm_code_line)
);

assign dcache_req_mmio = dcache_req_is_device_mmio;      // P2i Lab (tlbway)
bus_unit #(.ENABLE_X87(ENABLE_X87)) bus_unit_inst (
    // Clock and reset
    .clk(clk),
    .reset_n(reset_n),
    .x87_off(x87_off),
    // Paging unit: demand request, cycle type and completion
    .dcache_req_valid(dcache_req_valid),
    .dcache_req_write(dcache_req_write),
    .dcache_req_be(dcache_req_be),
    .dcache_direct_wdata(dcache_direct_wdata),
    .store_wdata_live(store_wdata_live),     // P2i Lab (stdat)
    .store_wd_own(store_wd_own), .store_wd_dest(store_wd_dest), .store_wd_rest(store_wd_rest),   // P2i Lab (stnear)
    .dcache_wd_live(dcache_wd_live),
    .dcache_wd_off(dcache_wd_off),
    .dcache_wd_size(dcache_wd_size),
    .dcache_req_is_io(dcache_req_is_io),
    .dcache_req_is_inta(dcache_req_is_inta),
    .dcache_req_is_vga_mem(dcache_req_is_vga_mem),
    .dcache_req_c(dcache_req_c),                 // P2i Lab (tlbway)
    .dcache_req_v(dcache_req_v),
    .dcache_rq_reg_c(dcache_rq_reg_c),
    .dcache_rq_reg_v(dcache_rq_reg_v),
    .dcache_rq_reg_wr(dcache_rq_reg_wr),
    .dcache_rq_io(dcache_rq_io),
    .dcache_rq_x87(dcache_rq_x87),
    .dcache_rdy_rd(dcache_rdy_rd),
    .dcache_rdy_wr(dcache_rdy_wr),
    .dcache_rdy_x(dcache_rdy_x),
    .dcache_rdy_xwr(dcache_rdy_xwr),
    .dcache_rq_reg_acc(dcache_rq_reg_acc),
    .dcache_rq_done(dcache_rq_done),
    .dcache_rq_done_mem(dcache_rq_done_mem),
    .dcache_rq_end_o(dcache_rq_end_o),
    .dcache_req_is_x87(dcache_req_is_x87),
    .dcache_req_accepted(dcache_req_accepted),
    .dcache_req_complete(dcache_req_complete),
    .dcache_read_complete(dcache_read_complete),
    .dcache_rdata(dcache_rdata),
    .dcache_rd_sink(dcache_rd_sink),
    .dcache_rdata_normal(dcache_rdata_normal),
    .dcache_rd_normal_done(dcache_rd_normal_done),
    .dcache_rd_bus(dcache_rd_bus),             // P2i Lab (oprlate)
    // Execution core: WR_FAST store in flight
    .fast_store_valid(fast_store_valid),
    .fmv_vid_wr(fmv_vid_wr), .fmv_vid_push(fmv_vid_push), .fmv_vid_addr(fmv_vid_addr), .vwq_full(vwq_full),       // P2i Lab (fmvid)
    .st_vid_push(st_vid_push), .st_vid_own(st_vid_own), .st_vid_be(fast_store_be),                                     // P2i Lab (vst)
    .st_vid_addr({fast_store_phys_addr_raw[31:21], fast_store_phys_addr_raw[20] && a20_enable, fast_store_phys_addr_raw[19:2]}),
    // FPU: coprocessor data-port cycles
    .x87_req_selected(x87_req_selected),
    .x87_req_accepted(x87_req_accepted),
    .x87_req_complete(x87_req_complete),
    .x87_read_complete(x87_read_complete),
    .x87_rdata(x87_rdata),
    // Cache unit: request routing and D-cache CPU response
    .normal_cache_req(normal_cache_req),
    .dcache_req_is_device_mmio(dcache_req_is_device_mmio),
    .dcache_req_phys_addr(dcache_req_phys_addr),
    .dcache_cpu_ready(dcache_cpu_ready),
    .dcache_cpu_wr_ready(dcache_cpu_wr_ready),
    .dcache_cpu_resp_valid(dcache_cpu_resp_valid),
    .dcache_cpu_dout(dcache_cpu_dout),
    .dcache_stores_drained(dcache_stores_drained),
    // Cache unit: line fills and write-buffer drain
    .dcache_mem_valid(dcache_mem_valid),
    .dcache_mem_addr(dcache_mem_addr),
    .dcache_mem_write(dcache_mem_write),
    .dcache_mem_be(dcache_mem_be),
    .dcache_mem_burstcount(dcache_mem_burstcount),
    .dcache_mem_din(dcache_mem_din),
    .dcache_mem_ready(dcache_mem_ready),
    .dcache_mem_resp_valid(dcache_mem_resp_valid),
    .dcache_mem_line_resp_valid(dcache_mem_line_resp_valid),
    .icache_mem_valid(icache_mem_valid),
    .icache_mem_addr(icache_mem_addr),
    .icache_mem_be(icache_mem_be),
    .icache_mem_burstcount(icache_mem_burstcount),
    .icache_mem_ready(icache_mem_ready),
    .icache_mem_resp_valid(icache_mem_resp_valid),
    .icache_mem_line_resp_valid(icache_mem_line_resp_valid),
    .ext_valid_r(ext_valid_r),
    .direct_rd_pending(direct_rd_pending),
    .dcache_read_pending(dcache_read_pending),
    .icache_read_pending(icache_read_pending),
    // External bus (XA/XD)
    .valid(valid),
    .ready(ready),
    .addr(addr),
    .be(be),
    .burstcount(burstcount),
    .line_read(line_read),
    .req_src_v(req_src_v),                     // P2i Lab (ramsel)
    .req_src_x(req_src_x),
    .req_src_d(req_src_d),
    .req_src_i(req_src_i),
    .req_src_xl(req_src_xl),                   // P2i Lab (bisel)
    .req_src_dl(req_src_dl),
    .req_src_il(req_src_il),
    .write(write),
    .io(io),
    .inta(inta),
    .dout(dout),
    .din(din),
    .resp_valid(resp_valid),
    .line_resp_valid(line_resp_valid),
    .posted(posted),                           // P2i Lab (vpost)
    .post_ready(post_ready),
    // P2i Lab: an access around the L1 taken by the bus, for bus486
    .bm_unc_v(bm_unc_v),
    .bm_unc_wr(bm_unc_wr),
    .bm_unc_io(bm_unc_io)
);
endmodule
