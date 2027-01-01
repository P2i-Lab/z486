//
// Bus Interface Unit
// External bus arbitration, cycle types and response tracking for the caches, I/O and x87
//
`include "z486_platform.svh"
module bus_unit
    import z486_pkg::*;
#(
    parameter ENABLE_X87 = 0
)
(
    // Clock and reset
    input  logic clk,
    input  logic reset_n,
    input  logic x87_off,               // Dev menu: no coprocessor

    // Paging unit: demand request, cycle type and completion
    input  logic dcache_req_valid,
    input  logic dcache_req_write,
    input  logic [3:0] dcache_req_be,
    input  logic [31:0] dcache_direct_wdata,
    input  logic [31:0] store_wdata_live,    // P2i Lab (stdat): the word's store data, not placed
    input  logic store_wd_own,               // P2i Lab (stnear, data_access.sv): the same by its parts
    input  logic [31:0] store_wd_dest,
    input  logic [31:0] store_wd_rest,
    input  logic dcache_wd_live,             // P2i Lab (stdat): the request's data are these: offset, size
    input  logic [1:0] dcache_wd_off,
    input  logic [1:0] dcache_wd_size,
    input  logic dcache_req_is_io,
    input  logic dcache_req_is_inta,
    input  logic dcache_req_is_vga_mem,
    input  logic dcache_req_c,              // P2i Lab (tlbway): the request's class (paging_unit.sv)
    input  logic dcache_req_v,
    input  logic dcache_rq_reg_c,
    input  logic dcache_rq_reg_v,
    input  logic dcache_rq_reg_wr,
    input  logic dcache_rq_io,
    input  logic dcache_rq_x87,
    output logic dcache_rdy_rd,             //   what can be accepted in this clock
    output logic dcache_rdy_wr,
    output logic dcache_rdy_x,
    output logic dcache_rdy_xwr,
    output logic dcache_rq_reg_acc,         //   the registered request is accepted
    output logic dcache_rq_done,            //   the request in service ends
    output logic dcache_rq_done_mem,        //   (walkend) the same for a request that is not for the x87's ports
    output logic dcache_rq_end_o,           //   (msend) dcache_rq_done but for a write that the data cache takes
    input  logic dcache_req_is_x87,
    output logic dcache_req_accepted,
    output logic dcache_req_complete,
    output logic dcache_read_complete,
    output logic [31:0] dcache_rdata,
    output logic dcache_rd_sink,             // P2i Lab: x87_sink (dcache_rdata = all ones)
    output logic [31:0] dcache_rdata_normal, // P2i Lab: normal_rdata (cache or external data)
    output logic dcache_rd_normal_done,      // P2i Lab (walkrd): its valid (no write, no x87 cycle)
    output logic dcache_rd_bus,              // P2i Lab (oprlate): those data are the bus's, not the data cache's

    // Execution core: WR_FAST store in flight
    input  logic fast_store_valid,
    // P2i Lab (fmvid, z486.sv): REP MOVSD's short loop writes a double word to the video memory
    input  logic fmv_vid_wr,                 // its write word stands in EX (registers)
    input  logic fmv_vid_push,               // and runs: the queue takes the double word
    input  logic [31:2] fmv_vid_addr,        // its physical address, A20 masked
    // P2i Lab (vst): an ordinary store of the direct store port to the video memory
    input  logic st_vid_push,                // the queue takes it
    input  logic st_vid_own,                 // the paging unit is idle: the port's address and bytes
    input  logic [31:2] st_vid_addr,         // its physical address, A20 masked
    input  logic [3:0]  st_vid_be,
    output logic vwq_full,                   // the queue has no room (a register)

    // FPU: coprocessor data-port cycles
    output logic x87_req_selected,
    input  logic x87_req_accepted,
    input  logic x87_req_complete,
    input  logic x87_read_complete,
    input  logic [31:0] x87_rdata,

    // Cache unit: request routing and D-cache CPU response
    input  logic normal_cache_req,
    input  logic dcache_req_is_device_mmio,
    input  logic [31:0] dcache_req_phys_addr,
    input  logic dcache_cpu_ready,
    input  logic dcache_cpu_wr_ready,
    input  logic dcache_cpu_resp_valid,
    input  logic [31:0] dcache_cpu_dout,
    input  logic dcache_stores_drained,

    // Cache unit: line fills and write-buffer drain
    input  logic dcache_mem_valid,
    input  logic [31:0] dcache_mem_addr,
    input  logic dcache_mem_write,
    input  logic [3:0] dcache_mem_be,
    input  logic [7:0] dcache_mem_burstcount,
    input  logic [31:0] dcache_mem_din,
    output logic dcache_mem_ready,
    output logic dcache_mem_resp_valid,
    output logic dcache_mem_line_resp_valid,
    input  logic icache_mem_valid,
    input  logic [31:0] icache_mem_addr,
    input  logic [3:0] icache_mem_be,
    input  logic [7:0] icache_mem_burstcount,
    output logic icache_mem_ready,
    output logic icache_mem_resp_valid,
    output logic icache_mem_line_resp_valid,
    output logic ext_valid_r,
    output logic direct_rd_pending,
    output logic dcache_read_pending,
    output logic icache_read_pending,

    // External bus (XA/XD)
    output logic valid,
    input  logic ready,
    output logic [31:2] addr,
    output logic [3:0] be,
    output logic [7:0] burstcount,
    output logic line_read,
    // P2i Lab (ramsel): the sources of addr and valid, before their select
    output logic [2:0] req_src_v,
    output logic [31:13] req_src_x,
    output logic [31:13] req_src_d,
    output logic [31:13] req_src_i,
    output logic [12:10] req_src_xl,        // P2i Lab (bisel): bits 12:10 of the same addresses
    output logic [12:10] req_src_dl,
    output logic [12:10] req_src_il,
    output logic write,
    output logic io,
    output logic inta,
    output logic [31:0] dout,
    input  logic [31:0] din,
    input  logic resp_valid,
    input  logic line_resp_valid,
    // P2i Lab (vpost): the request is a posted write to the video memory (a register); the system has taken it in this very clock
    output logic posted,
    input  logic post_ready,

    // P2i Lab: an access around the L1 taken by the bus (bus486), registered
    output logic bm_unc_v,
    output logic bm_unc_wr,
    output logic bm_unc_io
);


// P2i Lab (busct, space only, 2026-12-23): the double words still to come for each cache: a read asks for one or for four of them, so three bits
// count them; eight were compared with 0 in front of the requests. Check "P2I BUSCT" (simulation: the former counters).
// +p2i_busp_break=N (simulation only, broken versions for the checks of this file's space changes): 1, two bits; 2, a posted write's data are
// not kept (vwdreg, below); 3, the bus takes the other cache's address (busadr, below).
logic [2:0] dcache_rd_pending;
logic [2:0] icache_rd_pending;
logic [3:0] busp_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_busp_break=%d", busp_break_sim)) busp_break_sim = 4'd0;
// synthesis translate_on
// direct_rd_pending: port

// P2i Lab (tlbway): an x87 port's cycle is always a registered request: the TLB and the idle state's requests are not asked
assign x87_req_selected = ENABLE_X87 && !x87_off && dcache_rq_x87;
// With the x87 off a 486SX has no coprocessor and no coprocessor bus cycles:
// a port cycle that an ESC routine still issues completes here, writes
// dropped and reads all ones.
wire x87_sink = ENABLE_X87 && x87_off && dcache_rq_x87;

wire dcache_io_req = (dcache_rq_io && !x87_req_selected && !x87_sink) ||            // (tlbway) I/O, INTA, a device
                     (dcache_req_c && dcache_req_is_device_mmio);
assign dcache_read_pending = (dcache_rd_pending != 3'd0);
assign icache_read_pending = (icache_rd_pending != 3'd0);

// P2i Lab (vgapost, the Fast core only): posted video memory writes. A 486 keeps up to four
// writes in its write buffers and goes on while the bus takes them (Intel486 write buffers);
// here a write to the VGA aperture waited for the board's handshake (the request, then
// main_memory's ready a cycle later), 3 to 4 cycles a write, every pixel of a planar game
// (Doom's columns, Quake's mode X copy). With P2I_CORE_FAST a VGA memory write that finds room
// in a four-entry queue completes at once, and the queue goes to the bus in order, ahead of
// the line fills. Every other access around the L1 (I/O, INTA, a VGA or device read, a device
// write) waits until the queue is empty and its last write taken, so a sequencer map-mask or
// ET4000 bank write (OUT) still follows the pixels written before it and a VGA read sees
// them. The other cores keep the handshake (VGAPOST = 0: the logic folds away).
// +p2i_vgapost_off (simulation) keeps the handshake in the Fast core too.
`ifdef P2I_CORE_FAST
localparam bit VGAPOST = 1'b1;
`else
localparam bit VGAPOST = 1'b0;
`endif
logic vgapost_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_vgapost_off")) vgapost_off_sim = 1'b1;
// synthesis translate_on
logic [29:0] vwq_addr [0:3];
logic [3:0]  vwq_be   [0:3];
logic [31:0] vwq_data [0:3];
logic [1:0]  vwq_rd, vwq_wr;
logic [2:0]  vwq_cnt;
logic        ext_posted_r;          // the external request is a posted write (the queue's head)
// synthesis translate_off
logic [31:0] ext_posted_dout_r;                                  // (vwdreg: the former register, for the check)
// synthesis translate_on
wire vwq_any  = (vwq_cnt != 3'd0);
wire vwq_room = (vwq_cnt != 3'd4);
// the queue, or its last write still on the bus: an access ordered behind the posted writes waits
wire vwq_busy = vwq_any || (ext_valid_r && ext_posted_r);
// a VGA memory write of the paging unit goes to the queue (when full, it waits there)
wire vga_wr_post = VGAPOST && !vgapost_off_sim && dcache_req_v && dcache_req_write;       // (tlbway)
wire vwq_push = vga_wr_post && vwq_room;
wire vwq_put  = vwq_push || fmv_vid_push || (VGAPOST && st_vid_push);             // P2i Lab (fmvid, vst): or the short loop's double word, or a store beside an idle paging unit
assign vwq_full = VGAPOST && vwq_cnt[2];

// I/O and INTA transactions must not overtake older posted stores.  This is
// what makes a CPU-filled Sound Blaster buffer visible before the following
// DSP command lets DMA consume it.  VGA memory already bypasses the posted
// queue, so direct VGA accesses remain mutually ordered without draining
// unrelated normal-RAM stores first.
wire ext_direct_req = (dcache_req_v || (dcache_io_req && dcache_stores_drained)) &&      // (tlbway)
                      !vga_wr_post && !vwq_busy &&            // P2i Lab (vgapost)
                      !direct_rd_pending &&
                      !dcache_read_pending && !icache_read_pending;
// P2i Lab (vgapost): the queue's head goes to the bus first, under the same rule as a direct
// request (no read response outstanding)
// P2i Lab (vwpass, the Fast core only, 2026-12-24): a posted write asks for no answer, and a line that is being read is not in the video memory:
// the write may go to the bus while the line's double words come. It waited for the last of them: a copy from the memory to the video memory
// did one thing at a time. And a line that the data cache asks for, which the processor waits for, goes before the queue: up to
// four writes stood in front of it. Nothing else changes its order: I/O, a video memory read, a device's access wait for an
// empty queue (vwq_busy), the data cache's writes and the instruction cache's lines go behind it. A line read that waits and can go goes,
// else the queue's head: one of them always does. +p2i_vwpass_off (simulation only): as before.
logic vwpass_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_vwpass_off")) vwpass_off_sim = 1'b1;
// synthesis translate_on
wire vwq_yield = vwpass_off_sim ? (dcache_read_pending || icache_read_pending)
                                : (dcache_mem_valid && !dcache_mem_write && !icache_read_pending);
wire ext_posted_req = vwq_any && !direct_rd_pending && !vwq_yield;
// P2i Lab (vpost, the Fast core only, 2026-12-29): POSTED VIDEO WRITES GO TO THE CARD ONE A CLOCK. Each took three: these registers show it, the board takes it
// and says so a clock later (ready, a register), and the queue's next one stood here the clock after. The card's memory itself takes one a clock. Now the board
// learns that the request is a posted one (posted) and says in the same clock that it has it (post_ready), and the queue's next write takes the registers
// at the end of that clock. What the board cannot do at once (the second byte of a word, the frame buffer in the DDR3) it answers a clock later, with
// ready beside it: the next write follows then without an empty clock too. The order of everything else is as before (ext_posted_req: a line
// that the data cache asks for goes first). A system without that answer leaves post_ready at 0: as before.
// Checks: "P2I BUSBYP" (a request stays until it is taken), "P2I VPOST" (what entered the queue reaches the board, each once, in its order). +p2i_vpost_off (simulation only): as
// before. +p2i_vpost_break=N (simulation only, broken versions for them): 1, the next one comes before the board has the first; 2, the queue keeps the one that left; 3, the
// data stay those of the first.
logic       vpost_off_sim = 1'b0;
logic [1:0] vpost_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_vpost_off")) vpost_off_sim = 1'b1;
    if (!$value$plusargs("p2i_vpost_break=%d", vpost_break_sim)) vpost_break_sim = 2'd0;
end
// synthesis translate_on
assign posted = VGAPOST && ext_posted_r && !vpost_off_sim;                      // (ext_posted_r only with ext_valid_r)
wire ext_post_end  = posted && post_ready;
wire ext_post_next = posted && (post_ready || (vpost_break_sim == 2'd1)) && ext_posted_req;
// synthesis translate_off
longint p2i_vp_n = 0, p2i_vp_y = 0;
always @(posedge clk) if (reset_n && vwq_any && !ext_valid_r && !direct_rd_pending) begin
    if (!vwq_yield && (dcache_read_pending || icache_read_pending)) p2i_vp_n <= p2i_vp_n + 1;
    if (vwq_yield && !vwpass_off_sim) p2i_vp_y <= p2i_vp_y + 1;
end
final if (VGAPOST) $display("[bus_unit] vwpass coverage: posted video writes sent while a line is read %0d, clocks a line read went before them %0d", p2i_vp_n, p2i_vp_y);
// synthesis translate_on
// P2i Lab (busbyp, the Fast core only, 2026-12-15): a cache's memory request is on the bus in the
// cycle the cache shows it; it used to wait a cycle for the ext_* registers, after the cache's own
// request registers. The ext_* registers still take it on that edge and hold it, so that the
// request stays on the bus unchanged until it is accepted; a bus that accepts it in its first cycle
// ends it there. The paging unit's own request (ext_direct_req: its translation is late in the
// cycle) keeps its register and comes after both caches: the data cache leaves the bus free between
// two requests, and a direct request that waited goes before the next instruction line
// (direct_wait_r). +p2i_busbyp_off (simulation): the former path and order.
// +p2i_busbyp_break=N (simulation only, broken versions for the tests): 1, a request accepted in
// its first cycle is shown again; 2, the store's data comes from the register, a cycle late; 3, the
// instruction cache's address for a data line read.
`ifdef P2I_CORE_FAST
localparam bit BUSBYP = 1'b1;
`else
localparam bit BUSBYP = 1'b0;
`endif
logic       busbyp_off_sim = 1'b0;
logic       ovlap_sim = 1'b0;
logic [3:0] busbyp_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_busbyp_off")) busbyp_off_sim = 1'b1;
    if ($test$plusargs("p2i_ovlap_on")) ovlap_sim = 1'b1;
    if (!$value$plusargs("p2i_busbyp_break=%d", busbyp_break_sim)) busbyp_break_sim = 4'd0;
end
// synthesis translate_on
wire busbyp = BUSBYP && !busbyp_off_sim;
logic direct_wait_r;                 // (busbyp) a direct request that could go did not, last cycle
wire ext_dcache_req = dcache_mem_valid && (busbyp || !ext_direct_req) && !ext_posted_req &&
                      !direct_rd_pending && (!icache_read_pending || ovlap_sim);
wire ext_icache_req = icache_mem_valid && (busbyp ? !direct_wait_r : !ext_direct_req) &&
                      !ext_posted_req && !ext_dcache_req &&
                      !direct_rd_pending && (!dcache_read_pending || ovlap_sim);
wire ext_direct_go = ext_direct_req && !(busbyp && (ext_dcache_req || ext_icache_req));
// synthesis translate_off
// P2I VIDCODE (l1_icache.sv): an instruction's read of the video memory goes to the bus behind every write to it that was taken before
always @(posedge clk)
    if (reset_n && !ext_valid_r && ext_icache_req && (icache_mem_addr[31:17] == 15'h5) && (icache_mem_burstcount == 8'd1) && (vwq_any || direct_rd_pending))
        $fatal(1, "P2I VIDCODE MISMATCH: the instruction read at %08x goes before a write that waits, or beside a read", icache_mem_addr);
// synthesis translate_on

localparam [1:0] EXT_SRC_NONE   = 2'd0;
localparam [1:0] EXT_SRC_DIRECT = 2'd1;
localparam [1:0] EXT_SRC_DCACHE = 2'd2;
localparam [1:0] EXT_SRC_ICACHE = 2'd3;

// ext_valid_r: port
logic [1:0]  ext_src_r;
logic [31:2] ext_addr_r;
logic [3:0]  ext_be_r;
logic [7:0]  ext_burstcount_r;
// P2i Lab (stdat, timing only, 2026-12-17): the data as they came, their byte offset and size (a double word if they are placed
// already); ext_direct_dout_r, the same value as before in every bit, is made behind them. The posted writes' queue takes it
// one clock later, with a bypass for an entry that leaves in that clock.
// Check "P2I STDAT" (simulation). +p2i_stdat_break=N (simulation only, broken versions for it): 2, the queue's bypass is
// missing; 3, the size is lost.
logic [31:0] ext_raw_r;
logic [1:0]  ext_off_r;
logic [1:0]  ext_size_r;
wire  [31:0] ext_direct_dout_r = shift_write_data(ext_raw_r, ext_size_r, ext_off_r);
logic        vwq_dpush_r;                // the queue's entry vwq_dwr_r gets its data now
logic [1:0]  vwq_dwr_r;
logic [3:0]  stdat_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stdat_break=%d", stdat_break_sim)) stdat_break_sim = 4'd0;
// synthesis translate_on
// P2i Lab (stnear, data_access.sv): the bus's data, the word's own source (dest_value, late) in the register's own gate
logic [1:0]  stnear_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stnear_break=%d", stnear_break_sim)) stnear_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] stn_bus = dcache_wd_live ? (store_wd_rest | ({32{store_wd_own || (stnear_break_sim == 2'd2)}} & store_wd_dest))
                                                     : dcache_direct_wdata;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (stn_bus !== (dcache_wd_live ? store_wdata_live : dcache_direct_wdata)))
        $fatal(1, "P2I STNEAR MISMATCH: the bus takes %08x, before %08x (live %b, the word's own source %b)", stn_bus,
               dcache_wd_live ? store_wdata_live : dcache_direct_wdata, dcache_wd_live, store_wd_own);
// synthesis translate_on
// P2i Lab (vwdreg, space only, 2026-12-23): a posted video memory write's data share the register of the data cache's: only one of the two stands on
// the bus, and the data cache's are taken in every clock without a posted write there. Checks "P2I STDAT" and "P2I VWDREG" (simulation: the
// former register, and dout in every clock).
logic [31:0] ext_dcache_dout_r;
wire  [31:0] vwq_dhead = (vwq_dpush_r && (vwq_dwr_r == vwq_rd) && (stdat_break_sim != 4'd2)) ? ext_direct_dout_r : vwq_data[vwq_rd];
// P2i Lab (vwaddr, timing only, 2026-12-29): THE ADDRESS OF A POSTED VIDEO WRITE ENTERS THE QUEUE A CLOCK BEHIND IT, as its data do (stdat). An ordinary store's comes out of
// the pages' memory in its own clock (vst) and went through three selects into the queue's memory (-4.15 ns at 110 MHz). An entry that leaves in the next clock takes it
// from the register. Check "P2I VWADDR": the former queue, for every entry that leaves. +p2i_vwaddr_break (simulation only, a broken version for it): without that.
logic        vwaddr_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_vwaddr_break")) vwaddr_break_sim = 1'b1;
// synthesis translate_on
logic [29:0] vwq_ad_r;
wire  [29:0] vwq_ahead = (vwq_dpush_r && (vwq_dwr_r == vwq_rd) && !vwaddr_break_sim) ? vwq_ad_r : vwq_addr[vwq_rd];
logic        ext_write_r;
logic        ext_io_r;
logic        ext_inta_r;

// (busbyp) the request a cache shows goes straight to the bus, which the ext_* registers leave free
wire byp_open = busbyp && !ext_valid_r;
wire byp_d = byp_open && ext_dcache_req;
wire byp_i = byp_open && ext_icache_req;
wire ext_direct_accept = ext_valid_r && ready && (ext_src_r == EXT_SRC_DIRECT);
// P2i Lab (vgapost): the bus takes the paging unit's own direct request (not a posted write)
wire ext_cpu_direct_accept = ext_direct_accept && !ext_posted_r;

// P2i Lab: an access around the L1 (video memory, I/O) taken by the bus, for bus486
always_ff @(posedge clk) begin
    bm_unc_v  <= reset_n && ((ext_direct_accept && !ext_inta_r) || (ext_post_end && !ready) ||             // (vpost)
                             (!BUSBYP && ext_valid_r && ready && (ext_src_r == EXT_SRC_ICACHE) && ext_burstcount_r[0]));      // (vidcode): code read from the video memory waits like a data read
    bm_unc_wr <= ext_write_r;
    bm_unc_io <= ext_io_r;
end
wire ext_dcache_accept = ready && ((ext_valid_r && (ext_src_r == EXT_SRC_DCACHE)) || byp_d);
wire ext_icache_accept = ready && ((ext_valid_r && (ext_src_r == EXT_SRC_ICACHE)) || byp_i);
// P2i Lab (drsp, timing only, 2026-12-20): a direct read goes to the bus only when no other read is on its way, and nothing else is asked
// for while it stands there: an answer in that time is its own one, so the bus has taken it in this clock at the latest. The acceptance
// (the memory's decode of the address, the video memory's window last) stood in front of OPR_R. Check "P2I DRSP MISMATCH" (simulation).
// +p2i_drsp_break (simulation only, a broken version for it): an answer in the clock of the acceptance is missed.
logic drsp_break_sim = 1'b0;
wire direct_rd_stands = ext_valid_r && (ext_src_r == EXT_SRC_DIRECT) && !ext_posted_r && !ext_write_r;
wire direct_rd_resp_now = resp_valid && (direct_rd_pending || (direct_rd_stands && !drsp_break_sim));
// synthesis translate_off
initial if ($test$plusargs("p2i_drsp_break")) drsp_break_sim = 1'b1;
longint p2i_drsp_n = 0, p2i_drsp_now = 0;
always @(posedge clk) begin
    if (reset_n && (direct_rd_resp_now !== (resp_valid && (direct_rd_pending || (ext_cpu_direct_accept && !ext_write_r)))))
        $fatal(1, "P2I DRSP MISMATCH: a direct read's answer %b (answer %b, on its way %b, standing at the bus %b, accepted %b, cache reads on their way %0d %0d)",
               direct_rd_resp_now, resp_valid, direct_rd_pending, direct_rd_stands, ext_cpu_direct_accept, dcache_rd_pending, icache_rd_pending);
    if (reset_n && direct_rd_resp_now) p2i_drsp_n <= p2i_drsp_n + 1;
    if (reset_n && direct_rd_resp_now && !direct_rd_pending) p2i_drsp_now <= p2i_drsp_now + 1;
end
final $display("[bus_unit] drsp coverage: answers to direct reads %0d, of these in the clock of the acceptance %0d", p2i_drsp_n, p2i_drsp_now);
// synthesis translate_on

// The L1 takes a write in more cycles than a read (behind another store's
// lookup), so each request type sees its own registered ready.
wire dcache_req_ready = dcache_req_write ? dcache_cpu_wr_ready : dcache_cpu_ready;
// P2i Lab (vgapost): a posted VGA write is accepted and complete when it enters the queue
// P2i Lab (tlbway): a cache request never stands beside the end of a direct one (the paging unit shows one at a time), so the
// two are joined, not selected by the request's class.
wire normal_req_accepted = (normal_cache_req && dcache_req_ready && !fast_store_valid) || ext_cpu_direct_accept || vwq_push;
assign dcache_rdy_rd  = dcache_cpu_ready && !fast_store_valid;
assign dcache_rdy_wr  = dcache_cpu_wr_ready && !fast_store_valid;
assign dcache_rdy_x   = ext_cpu_direct_accept;
assign dcache_rdy_xwr = ext_cpu_direct_accept || (VGAPOST && !vgapost_off_sim && vwq_room);
wire   rq_reg_cc      = dcache_rq_reg_c && !dcache_req_is_device_mmio;
wire   rq_reg_vpush   = VGAPOST && !vgapost_off_sim && dcache_rq_reg_v && dcache_rq_reg_wr && vwq_room;
assign dcache_rq_reg_acc = x87_sink || (x87_req_selected && x87_req_accepted) || ext_cpu_direct_accept || rq_reg_vpush ||
                           (rq_reg_cc && (dcache_rq_reg_wr ? dcache_rdy_wr : dcache_rdy_rd));
// P2i Lab (walkend, timing only, 2026-12-17): a page walk's request and the halves of a crossing operand never go to the x87's
// ports: their end is looked at without the x87's answer, the latest one (it waits for the flush, which cancels a store's command
// of the x87's own queue). Check "P2I WALKEND MISMATCH" (paging_unit.sv). +p2i_walkend_break (simulation only, a broken version for
// it): the end of a write is missed.
logic walkend_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_walkend_break")) walkend_break_sim = 1'b1;
// synthesis translate_on
assign dcache_rq_done_mem = dcache_cpu_resp_valid || direct_rd_resp_now || (ext_cpu_direct_accept && ext_write_r) ||
                            rq_reg_vpush || (rq_reg_cc && dcache_rq_reg_wr && dcache_rdy_wr && !walkend_break_sim);
assign dcache_rq_done    = dcache_cpu_resp_valid || direct_rd_resp_now || (ext_cpu_direct_accept && ext_write_r) ||
                           rq_reg_vpush || (rq_reg_cc && dcache_rq_reg_wr && dcache_rdy_wr) || x87_req_complete || x87_sink;
assign dcache_rq_end_o   = dcache_cpu_resp_valid || direct_rd_resp_now || (ext_cpu_direct_accept && ext_write_r) ||
                           rq_reg_vpush || x87_req_complete || x87_sink;                                       // P2i Lab (msend)
wire normal_req_complete = dcache_cpu_resp_valid ||
                           (normal_cache_req && dcache_req_write &&
                            dcache_cpu_wr_ready && !fast_store_valid) ||
                           direct_rd_resp_now ||
                           (ext_cpu_direct_accept && ext_write_r) ||
                           vwq_push;
wire normal_read_complete = dcache_cpu_resp_valid || direct_rd_resp_now;
// P2i Lab (doutsel, timing only, 2026-12-17): the bus's data are selected by the direct read on its way (registers), no
// longer by the data cache's late answer: the paging unit waits for one read at a time. Check "P2I DOUTSEL" (simulation).
wire direct_rd_wait = direct_rd_pending || (ext_valid_r && (ext_src_r == EXT_SRC_DIRECT) && !ext_posted_r && !ext_write_r);
wire [31:0] normal_rdata = direct_rd_wait ? din : dcache_cpu_dout;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && normal_read_complete && (normal_rdata !== (dcache_cpu_resp_valid ? dcache_cpu_dout : din)))
        $fatal(1, "P2I DOUTSEL MISMATCH: bus_unit: %08x, by the cache's answer %b: %08x",
               normal_rdata, dcache_cpu_resp_valid, dcache_cpu_resp_valid ? dcache_cpu_dout : din);
// synthesis translate_on

assign dcache_req_accepted = x87_sink || (x87_req_selected && x87_req_accepted) || normal_req_accepted;       // (tlbway)
// synthesis translate_off
// P2I REQCLS: against the former selects by the request's class
wire p2i_rq_x87 = ENABLE_X87 && dcache_req_valid && dcache_req_is_x87;
wire p2i_rq_dir = dcache_req_valid && !p2i_rq_x87 &&
                  (dcache_req_is_io || dcache_req_is_inta || dcache_req_is_vga_mem || dcache_req_is_device_mmio);
wire p2i_rq_nrm = dcache_req_valid && !dcache_req_is_io && !dcache_req_is_inta && !dcache_req_is_vga_mem &&
                  !dcache_req_is_device_mmio && !(p2i_rq_x87 && !x87_off);
wire p2i_rq_acc = x87_sink || (x87_req_selected ? x87_req_accepted :
                               p2i_rq_nrm ? (dcache_req_ready && !fast_store_valid) : (ext_cpu_direct_accept || vwq_push));
always @(posedge clk)
    if (reset_n && ({x87_req_selected || x87_sink, dcache_req_v || dcache_io_req, normal_cache_req, dcache_req_accepted} !==
                    {p2i_rq_x87, p2i_rq_dir, p2i_rq_nrm, p2i_rq_acc}))
        $fatal(1, "P2I REQCLS MISMATCH: bus_unit: x87 %b direct %b %b cache %b accepted %b, before %b %b %b %b (%08x)",
               x87_req_selected || x87_sink, dcache_req_v, dcache_io_req, normal_cache_req, dcache_req_accepted,
               p2i_rq_x87, p2i_rq_dir, p2i_rq_nrm, p2i_rq_acc, dcache_req_phys_addr);
// synthesis translate_on
assign dcache_req_complete = normal_req_complete || x87_req_complete || x87_sink;
assign dcache_read_complete = normal_read_complete || x87_read_complete ||
                              (x87_sink && !dcache_req_write);
assign dcache_rdata = x87_sink ? 32'hFFFF_FFFF :
                      x87_read_complete ? x87_rdata : normal_rdata;
// P2i Lab: dcache_rdata's select and data, for the paging unit's OPR_R write-back, which places
// each source's bytes first and selects with the late x87_sink / x87_read_complete last.
assign dcache_rd_sink = x87_sink;
assign dcache_rdata_normal = normal_rdata;
assign dcache_rd_normal_done = normal_read_complete;
assign dcache_rd_bus = direct_rd_wait;

// (busbyp) with the registers free, the data cache's request if it has one, else the instruction
// cache's (selected by the request itself: an instruction line is never let through beside it)
wire byp_sel_d = dcache_mem_valid && !((busbyp_break_sim == 4'd3) && !dcache_mem_write);
// P2i Lab (busadr, space only, 2026-12-23): the address that a cache's request leaves in ext_addr_r is the one shown here when that register is free: one select of
// the two caches' for both. An instruction line is never taken beside a data cache's request: that cache asks for no line while one is on its
// way, and nothing else lets an instruction line go first. Check "P2I BUSADR" (simulation).
wire [31:2] mem_addr_sel = (byp_sel_d ^ (busp_break_sim == 4'd3)) ? dcache_mem_addr[31:2] : icache_mem_addr[31:2];
assign addr       = !byp_open ? ext_addr_r : mem_addr_sel;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && !ext_valid_r && !ext_posted_req && !ext_direct_go && (ext_dcache_req || ext_icache_req) && (busbyp_break_sim != 4'd3) &&
        (mem_addr_sel !== (ext_dcache_req ? dcache_mem_addr[31:2] : icache_mem_addr[31:2])))
        $fatal(1, "P2I BUSADR MISMATCH: the bus takes %08x, before %08x (data cache %b, instruction cache %b)", {mem_addr_sel, 2'b00},
               ext_dcache_req ? dcache_mem_addr : icache_mem_addr, ext_dcache_req, ext_icache_req);
// synthesis translate_on
assign be         = !byp_open ? ext_be_r :
                    dcache_mem_valid ? dcache_mem_be : icache_mem_be;
assign burstcount = !byp_open ? ext_burstcount_r :
                    dcache_mem_valid ? dcache_mem_burstcount : icache_mem_burstcount;
assign line_read  = (ext_valid_r && !ext_write_r &&
                     (ext_burstcount_r == 8'd4) &&
                     ((ext_src_r == EXT_SRC_DCACHE) ||
                      (ext_src_r == EXT_SRC_ICACHE))) ||
                    (byp_d && !dcache_mem_write && (dcache_mem_burstcount == 8'd4)) ||
                    (byp_i && (icache_mem_burstcount == 8'd4));
assign dout       = (byp_open && (busbyp_break_sim != 4'd2)) ? dcache_mem_din :
                    ((ext_src_r == EXT_SRC_DIRECT) && !ext_posted_r) ? ext_direct_dout_r :                          // (vwdreg)
                    ((ext_src_r == EXT_SRC_DCACHE) || (ext_src_r == EXT_SRC_DIRECT) || byp_open) ? ext_dcache_dout_r : 32'd0;
// synthesis translate_off
logic [31:0] p2i_vd_old;                                         // (vwdreg) the data cache's own register as it was
wire  [31:0] p2i_vd_dout = (byp_open && (busbyp_break_sim != 4'd2)) ? dcache_mem_din :
                    (ext_src_r == EXT_SRC_DIRECT) ? (ext_posted_r ? ext_posted_dout_r : ext_direct_dout_r) :
                    ((ext_src_r == EXT_SRC_DCACHE) || byp_open) ? p2i_vd_old : 32'd0;
always @(posedge clk)
    if (reset_n && (busbyp_break_sim != 4'd2) && (dout !== p2i_vd_dout))
        $fatal(1, "P2I VWDREG MISMATCH: the bus's data %08x, before %08x (source %0d, posted %b, valid %b)", dout, p2i_vd_dout, ext_src_r,
               ext_posted_r, ext_valid_r);
// synthesis translate_on
assign valid      = ext_valid_r || byp_d || byp_i;
assign write      = (ext_valid_r && ext_write_r) || (byp_d && dcache_mem_write);
assign io         = ext_valid_r && ext_io_r;
assign inta       = ext_valid_r && ext_inta_r;

// P2i Lab (ramsel, timing, 2026-12-16): the same request before the select of its source, for
// main_memory, which decodes the three addresses side by side and selects the result: the decode of
// the selected address stood between ext_valid_r and the SDRAM's first READ command.
assign req_src_v  = {byp_i, byp_d, ext_valid_r && !ext_io_r && !ext_inta_r};
assign req_src_x  = ext_addr_r[31:13];
assign req_src_d  = dcache_mem_addr[31:13];
assign req_src_i  = icache_mem_addr[31:13];
assign req_src_xl = ext_addr_r[12:10];              // (bisel)
assign req_src_dl = dcache_mem_addr[12:10];
assign req_src_il = icache_mem_addr[12:10];
// synthesis translate_off
always @(posedge clk)
    if (reset_n && ((req_src_v & (req_src_v - 3'd1)) != 3'd0 ||
                    ((|req_src_v) !== (valid && !io && !inta)) ||
                    ((|req_src_v) && (addr[31:13] !== (req_src_v[0] ? req_src_x :
                                                       req_src_v[1] ? req_src_d : req_src_i)))))
        $fatal(1, "P2I RAMSEL MISMATCH: sources %b (%05x %05x %05x), bus valid %b io %b inta %b address %08x",
               req_src_v, req_src_x, req_src_d, req_src_i, valid, io, inta, {addr, 2'b00});
// synthesis translate_on

assign dcache_mem_ready = ext_dcache_accept;
assign icache_mem_ready = ext_icache_accept;
assign dcache_mem_resp_valid = dcache_read_pending && resp_valid;
assign icache_mem_resp_valid = icache_read_pending && resp_valid;
assign dcache_mem_line_resp_valid = dcache_read_pending && line_resp_valid;
assign icache_mem_line_resp_valid = icache_read_pending && line_resp_valid;

always_ff @(posedge clk) begin
    if (!reset_n) begin
        ext_valid_r <= 1'b0;
        ext_src_r <= EXT_SRC_NONE;
        ext_addr_r <= 30'h0;
        ext_be_r <= 4'h0;
        ext_burstcount_r <= 8'h0;
        ext_raw_r <= 32'h0;                     // P2i Lab (stdat)
        ext_off_r <= 2'd0;
        ext_size_r <= 2'd2;
        ext_dcache_dout_r <= 32'h0;
        ext_write_r <= 1'b0;
        ext_io_r <= 1'b0;
        ext_inta_r <= 1'b0;
        ext_posted_r <= 1'b0;                   // P2i Lab (vgapost)
        // synthesis translate_off
        ext_posted_dout_r <= 32'h0;             // (vwdreg)
        p2i_vd_old <= 32'h0;
        // synthesis translate_on
        direct_wait_r <= 1'b0;                  // P2i Lab (busbyp)
        dcache_rd_pending <= 3'd0;
        icache_rd_pending <= 3'd0;
        direct_rd_pending <= 1'b0;
    end else begin
        // Data is speculative until ext_src_r selects its registered owner.
        // Capturing both sources unconditionally prevents request arbitration
        // and live translation from becoming clock-enable muxes on dout.
        ext_raw_r <= stn_bus;                                                       // P2i Lab (stdat, stnear)
        ext_off_r <= dcache_wd_off;
        ext_size_r <= (dcache_wd_live && (stdat_break_sim != 4'd3)) ? dcache_wd_size : 2'd2;
        if (!(ext_valid_r && ext_posted_r) || (busp_break_sim == 4'd2)) ext_dcache_dout_r <= dcache_mem_din;       // (vwdreg; vpost: the next posted write's below)
        // synthesis translate_off
        p2i_vd_old <= dcache_mem_din;
        // synthesis translate_on
        direct_wait_r <= ext_direct_req && (ext_valid_r || !ext_direct_go);   // P2i Lab (busbyp)

        if (ext_valid_r && !ext_post_next) begin                // (vpost)
            if (ready || ext_post_end) begin
                ext_valid_r <= 1'b0;
                ext_src_r <= EXT_SRC_NONE;
                ext_posted_r <= 1'b0;           // P2i Lab (vgapost)
            end
        end else if (ext_posted_req) begin
            // P2i Lab (vgapost): the queue's head, a VGA memory write
            ext_valid_r <= 1'b1;
            ext_src_r <= EXT_SRC_DIRECT;
            ext_posted_r <= 1'b1;
            ext_addr_r <= vwq_ahead;                                                          // (vwaddr)
            ext_be_r <= vwq_be[vwq_rd];
            if (!(ext_post_next && (vpost_break_sim == 2'd3))) ext_dcache_dout_r <= vwq_dhead;            // (stdat, vwdreg)
            // synthesis translate_off
            ext_posted_dout_r <= vwq_dhead;
            // synthesis translate_on
            ext_burstcount_r <= 8'd1;
            ext_write_r <= 1'b1;
            ext_io_r <= 1'b0;
            ext_inta_r <= 1'b0;
        end else if (ext_direct_go) begin
            ext_valid_r <= 1'b1;
            ext_src_r <= EXT_SRC_DIRECT;
            ext_addr_r <= dcache_req_phys_addr[31:2];
            ext_be_r <= dcache_req_be;
            ext_burstcount_r <= 8'd1;
            ext_write_r <= dcache_req_write;
            ext_io_r <= dcache_req_is_io;
            ext_inta_r <= dcache_req_is_inta;
        end else if (ext_dcache_req) begin
            // P2i Lab (busbyp): accepted in its first cycle, it ends there
            ext_valid_r <= !(busbyp && ready) || (busbyp_break_sim == 4'd1);
            ext_src_r <= EXT_SRC_DCACHE;
            ext_addr_r <= mem_addr_sel;                                                     // (busadr)
            ext_be_r <= dcache_mem_be;
            ext_burstcount_r <= dcache_mem_burstcount;
            ext_write_r <= dcache_mem_write;
            ext_io_r <= 1'b0;
            ext_inta_r <= 1'b0;
        end else if (ext_icache_req) begin
            ext_valid_r <= !(busbyp && ready) || (busbyp_break_sim == 4'd1);
            ext_src_r <= EXT_SRC_ICACHE;
            ext_addr_r <= mem_addr_sel;                                                     // (busadr)
            ext_be_r <= icache_mem_be;
            ext_burstcount_r <= icache_mem_burstcount;
            ext_write_r <= 1'b0;
            ext_io_r <= 1'b0;
            ext_inta_r <= 1'b0;
        end

        if (ext_dcache_accept && !dcache_mem_write)
            dcache_rd_pending <= {dcache_mem_burstcount[2] && (busp_break_sim != 4'd1), dcache_mem_burstcount[1:0]};       // (busct)
        else if (dcache_read_pending && line_resp_valid)
            dcache_rd_pending <= 3'd0;
        else if (dcache_read_pending && resp_valid)
            dcache_rd_pending <= dcache_rd_pending - 3'd1;

        if (ext_icache_accept)
            icache_rd_pending <= icache_mem_burstcount[2:0];                       // (busct)
        else if (icache_read_pending && line_resp_valid)
            icache_rd_pending <= 3'd0;
        else if (icache_read_pending && resp_valid)
            icache_rd_pending <= icache_rd_pending - 3'd1;

        if (ext_direct_accept && !ext_write_r && !resp_valid)
            direct_rd_pending <= 1'b1;
        else if (direct_rd_pending && resp_valid)
            direct_rd_pending <= 1'b0;
    end
end

// synthesis translate_off
logic [7:0] p2i_bc_d = 8'd0, p2i_bc_i = 8'd0;                    // (busct) the former counters
always @(posedge clk) begin
    if (!reset_n) begin p2i_bc_d <= 8'd0; p2i_bc_i <= 8'd0; end
    else begin
        if (ext_dcache_accept && !dcache_mem_write) p2i_bc_d <= dcache_mem_burstcount;
        else if ((p2i_bc_d != 8'd0) && line_resp_valid) p2i_bc_d <= 8'd0;
        else if ((p2i_bc_d != 8'd0) && resp_valid) p2i_bc_d <= p2i_bc_d - 8'd1;
        if (ext_icache_accept) p2i_bc_i <= icache_mem_burstcount;
        else if ((p2i_bc_i != 8'd0) && line_resp_valid) p2i_bc_i <= 8'd0;
        else if ((p2i_bc_i != 8'd0) && resp_valid) p2i_bc_i <= p2i_bc_i - 8'd1;
        if (({5'd0, dcache_rd_pending} !== p2i_bc_d) || ({5'd0, icache_rd_pending} !== p2i_bc_i))
            $fatal(1, "P2I BUSCT MISMATCH: double words to come for the data cache %0d, before %0d; for the instruction cache %0d, before %0d",
                   dcache_rd_pending, p2i_bc_d, icache_rd_pending, p2i_bc_i);
    end
end
// synthesis translate_on

// P2i Lab (vgapost): the queue of posted VGA memory writes (four entries, in order). An entry
// leaves when it goes to the bus (ext_posted_req taken above); vwq_busy covers it until the
// bus takes it.
wire vwq_pop = (!ext_valid_r && ext_posted_req) || (ext_post_next && (vpost_break_sim != 2'd2));               // (vpost)
always_ff @(posedge clk) vwq_ad_r <= fmv_vid_wr ? fmv_vid_addr : st_vid_own ? st_vid_addr : dcache_req_phys_addr[31:2];            // (fmvid, vst, vwaddr)
always_ff @(posedge clk) begin
    if (!reset_n) begin
        vwq_rd <= 2'd0;
        vwq_wr <= 2'd0;
        vwq_cnt <= 3'd0;
        vwq_dpush_r <= 1'b0;                    // P2i Lab (stdat)
        vwq_dwr_r <= 2'd0;
    end else begin
        vwq_dpush_r <= vwq_put;                 // P2i Lab (stdat): the data, a clock behind the entry
        vwq_dwr_r <= vwq_wr;
        if (vwq_dpush_r) begin
            vwq_data[vwq_dwr_r] <= ext_direct_dout_r;
            vwq_addr[vwq_dwr_r] <= vwq_ad_r;                                                                                      // (vwaddr)
        end
        if (vwq_put) begin
            vwq_be[vwq_wr] <= (st_vid_own ? st_vid_be : dcache_req_be) | {4{fmv_vid_wr}};
            vwq_wr <= vwq_wr + 2'd1;
        end
        if (vwq_pop)
            vwq_rd <= vwq_rd + 2'd1;
        vwq_cnt <= vwq_cnt + {2'd0, vwq_put} - {2'd0, vwq_pop};
    end
end
// synthesis translate_off
// P2I STDAT: the former register and the former queue beside the new ones.
wire  [31:0] p2i_sd_old = dcache_wd_live ? shift_write_data(store_wdata_live, dcache_wd_size, dcache_wd_off) : dcache_direct_wdata;
logic [31:0] p2i_sd_r = 32'd0, p2i_sd_post_r = 32'd0;
logic [31:0] p2i_sd_q [0:3];
longint      p2i_sd_byp_n = 0;
always @(posedge clk) begin
    if (reset_n && (p2i_sd_r !== ext_direct_dout_r))
        $fatal(1, "P2I STDAT MISMATCH: the bus's data register %08x, before %08x", ext_direct_dout_r, p2i_sd_r);
    if (reset_n && ext_valid_r && ext_posted_r && (p2i_sd_post_r !== ext_dcache_dout_r))
        $fatal(1, "P2I STDAT MISMATCH: a posted write's data %08x, before %08x (address %08x)", ext_dcache_dout_r, p2i_sd_post_r,
               {ext_addr_r, 2'b00});
    p2i_sd_r <= reset_n ? p2i_sd_old : 32'd0;
    if (reset_n && vwq_pop) p2i_sd_post_r <= p2i_sd_q[vwq_rd];
    if (reset_n && vwq_pop && vwq_dpush_r && (vwq_dwr_r == vwq_rd)) p2i_sd_byp_n <= p2i_sd_byp_n + 1;
    if (reset_n && vwq_put) p2i_sd_q[vwq_wr] <= p2i_sd_old;
    // "P2I VST MISMATCH": a store of the direct port finds room and enters alone; what the paging unit gives while it counts as idle (without paging, in the word's
    // own clock) has the port's address and bytes
    if (reset_n && ((st_vid_push && (!vwq_room || !st_vid_own || vwq_push || fmv_vid_push || fmv_vid_wr || !dcache_wd_live)) ||
                    (vwq_push && st_vid_own && ((st_vid_addr !== dcache_req_phys_addr[31:2]) || (st_vid_be !== dcache_req_be)))))
        $fatal(1, "P2I VST MISMATCH: the queue (%0d there) takes the port's store %b at %08x bytes %b (idle %b, live data %b), the paging unit's %b at %08x bytes %b, the short loop's %b%b",
               vwq_cnt, st_vid_push, {st_vid_addr, 2'b00}, st_vid_be, st_vid_own, dcache_wd_live, vwq_push, dcache_req_phys_addr, dcache_req_be, fmv_vid_push, fmv_vid_wr);
    // "P2I FMVID MISMATCH": the short loop's double word finds room, and nothing of the paging unit's enters while its write word stands in EX
    if (reset_n && ((fmv_vid_push && (!vwq_room || !fmv_vid_wr)) || (vwq_push && fmv_vid_wr)))
        $fatal(1, "P2I FMVID MISMATCH: a double word for %08x enters the queue (%0d there, push %b, write word %b) beside the paging unit's %b", {fmv_vid_addr, 2'b00}, vwq_cnt,
               fmv_vid_push, fmv_vid_wr, vwq_push);
end
final $display("[bus_unit] stdat coverage: posted writes that leave the queue as their data enter it %0d", p2i_sd_byp_n);
// P2I VWADDR
logic [29:0] p2i_va_q [0:3];
always @(posedge clk) if (reset_n) begin
    if (vwq_put) p2i_va_q[vwq_wr] <= fmv_vid_wr ? fmv_vid_addr : st_vid_own ? st_vid_addr : dcache_req_phys_addr[31:2];
    if (vwq_pop && (vwq_ahead !== p2i_va_q[vwq_rd]))
        $fatal(1, "P2I VWADDR MISMATCH: a posted write leaves for %08x, before %08x (entry %0d, its address enters now %b)", {vwq_ahead, 2'b00}, {p2i_va_q[vwq_rd], 2'b00},
               vwq_rd, vwq_dpush_r && (vwq_dwr_r == vwq_rd));
end
// P2i Lab (busbyp): "P2I BUSBYP MISMATCH". A request on the bus stays there unchanged until it is
// accepted; a bus acceptance reaches the cache that asked, and no cache without a request; an
// instruction line is never shown beside a data cache request.
logic        p2i_bb_hold = 1'b0;
logic [77:0] p2i_bb_req;
longint      p2i_bb_d = 0, p2i_bb_i = 0, p2i_bb_now = 0, p2i_bb_dwait = 0;
wire  [77:0] p2i_bb_cur = {addr, be, burstcount, line_read, write, io, inta, write ? dout : 32'd0};
always @(posedge clk) begin
    p2i_bb_hold <= reset_n && valid && !ready && !ext_post_end;                                   // (vpost)
    p2i_bb_req <= p2i_bb_cur;
    if (reset_n) begin
        if (p2i_bb_hold && (!valid || (p2i_bb_cur !== p2i_bb_req)))
            $fatal(1, "P2I BUSBYP MISMATCH: a request changed before it was accepted: valid %b %h, was %h",
                   valid, p2i_bb_cur, p2i_bb_req);
        if ((dcache_mem_ready && !dcache_mem_valid) || (icache_mem_ready && !icache_mem_valid))
            $fatal(1, "P2I BUSBYP MISMATCH: ready to a cache without a request (D %b/%b I %b/%b)",
                   dcache_mem_ready, dcache_mem_valid, icache_mem_ready, icache_mem_valid);
        if (byp_i && dcache_mem_valid)
            $fatal(1, "P2I BUSBYP MISMATCH: an instruction line shown beside a data cache request");
        if (byp_d) p2i_bb_d <= p2i_bb_d + 1;
        if (byp_i) p2i_bb_i <= p2i_bb_i + 1;
        if ((byp_d || byp_i) && ready) p2i_bb_now <= p2i_bb_now + 1;
        if (direct_wait_r) p2i_bb_dwait <= p2i_bb_dwait + 1;
    end
end
final $display("[bus_unit] busbyp coverage: data cache requests shown at once %0d, instruction lines %0d, accepted in that cycle %0d, clocks a direct request waited %0d",
               p2i_bb_d, p2i_bb_i, p2i_bb_now, p2i_bb_dwait);
// synthesis translate_on

// synthesis translate_off
// P2I VPOST: the board gets what entered the queue: each write once, in its order, with its address, its bytes and its data
logic [65:0] p2i_vq [0:7];                    // (a ring: a simulator's saved state cannot hold a queue)
logic [2:0]  p2i_vq_h = 3'd0;
logic [3:0]  p2i_vq_c = 4'd0;
longint      p2i_vq_n = 0, p2i_vq_now = 0, p2i_vq_next = 0;
always @(posedge clk) begin
    if (!reset_n) p2i_vq_c = 4'd0;
    else begin
        if (ext_valid_r && ext_posted_r && (ready || ext_post_end)) begin
            if ((p2i_vq_c == 4'd0) || (p2i_vq[p2i_vq_h] !== {ext_addr_r, ext_be_r, ext_dcache_dout_r}))
                $fatal(1, "P2I VPOST MISMATCH: the board takes %08x at %08x (bytes %b), the queue had %08x at %08x (bytes %b), %0d waiting", ext_dcache_dout_r,
                       {ext_addr_r, 2'b00}, ext_be_r, p2i_vq[p2i_vq_h][31:0], {p2i_vq[p2i_vq_h][65:36], 2'b00}, p2i_vq[p2i_vq_h][35:32], p2i_vq_c);
            p2i_vq_h = p2i_vq_h + 3'd1; p2i_vq_c = p2i_vq_c - 4'd1;
            p2i_vq_n <= p2i_vq_n + 1;
            if (ext_post_end) p2i_vq_now <= p2i_vq_now + 1;
            if (ext_post_next) p2i_vq_next <= p2i_vq_next + 1;
        end
        if (vwq_dpush_r) begin p2i_vq[p2i_vq_h + p2i_vq_c[2:0]] = {vwq_ad_r, vwq_be[vwq_dwr_r], ext_direct_dout_r}; p2i_vq_c = p2i_vq_c + 4'd1; end
        if (ext_posted_r && !ext_valid_r) $fatal(1, "P2I VPOST MISMATCH: a posted write without a request");
        if (p2i_vq_c > 4'd6) $fatal(1, "P2I VPOST MISMATCH: %0d writes wait, the queue has four places", p2i_vq_c);
    end
end
final if (VGAPOST) $display("[bus_unit] vpost coverage: posted video writes %0d, taken with post_ready %0d, the next one directly behind them %0d", p2i_vq_n, p2i_vq_now, p2i_vq_next);

// The paging unit's own direct request is on the bus only behind an empty queue, and it keeps
// the paging unit from presenting another request (no entry can join the queue meanwhile).
always @(posedge clk)
    if (reset_n && ext_valid_r && (ext_src_r == EXT_SRC_DIRECT) && !ext_posted_r && vwq_any)
        $fatal(1, "P2I VGAPOST MISMATCH: a direct %s (addr %08x io %b) on the bus with %0d posted VGA writes queued",
               ext_write_r ? "write" : "read", {ext_addr_r, 2'b00}, ext_io_r, vwq_cnt);
// synthesis translate_on



endmodule
