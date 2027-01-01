//
// Prefetcher
// 32-byte prefetch queue feeding the K1Q decode window and the K2Q literal window
//
`include "z486_platform.svh"
module prefetch
    import z486_pkg::*;
#(
    parameter [31:0] RESET_CS_BASE = 32'hFFFF_0000                   // P2i Lab (romlow, z486.sv)
)
(
    input             clk,
    input             reset_n,

    // Queue read interface to the decoder (two cursors, one pop point)
    output     [63:0] k1q,        // registered raw window at the D1 cursor
    output     [63:0] k1q_early,  // speculative window for synchronous entry ROM
    output     [15:0] k1q_early_fl,  // P2i Lab: its flush view (group ROM port B)
    // P2i Lab (timing study 8, grpsrc): the no-flush view's opcode byte by source, for the
    // decoder's group ROM ports A / A2 (see k1q_preread_nf below)
    output     [7:0]  k1q_pre_b0_q,   // from the registered queue
    output     [7:0]  k1q_pre_b0_r,   // from this cycle's fill line
    output     [7:0]  k1q_rom_q,      // P2i Lab (rombyt): the same two, and k1q_early_fl's byte 0, for the first-level ROMs alone
    output     [7:0]  k1q_rom_r,
    output     [7:0]  k1q_rom_fl,
    output            k1q_pre_b0_f,   // the fill writes its slot, if it comes (k1na)
    output     [3:0]  k1q_pre_lo_n,   // P2i Lab (romln): the ModR/M address bits {byte1[5:3], byte1[7:6] != 3} behind the queue's byte 0
    output     [3:0]  k1q_pre_lo_r,   //   and behind the line's;
    output            k1q_pre_tgt,    //   the line on its way is a branch target's: b0_r and lo_r stand at that target,
    output            k1q_pre_fl,     //   and a flush in this clock takes them, not k1q_early_fl
    output     [5:0]  k1q_avail,      // bytes fetched beyond the D1 cursor
    input      [3:0]  k1p_adv,        // D1 cursor advance this cycle (0-11: a
                                     //   prefix, or the instruction rest at handoff)
    input      [3:0]  k1p_preread_adv,// structural advance independent of D2 availability
    input             k1p_hold_req,   // P2i Lab: D1 hands off structurally into an occupied D2
                                     //   (decoder, no i_issue in it)
    // P2i Lab (timing study 8, presel): k1p_preread_adv's three cases (decoder): 1 if
    // k1p_pre_one, else k1p_pre_hadv if k1p_pre_hand, else 0
    input             k1p_pre_one,
    input             k1p_pre_hand,
    input             k1p_one_raw,    // P2i Lab (d1stay): D1's byte is a prefix or 0F, should it be in view
    output            k1q_none,       //   k1q_avail is 0,
    output            k1q_few,        //   0 or 1: from the pointers alone
    output     [18:0] k1q_len,        // P2i Lab (len2g): k1q's bits 18:0, from registers of their own, for the instruction's length
    input      [12:0] k1p_lp,         //   and that length in the parts that its tables give (decoder.sv): k1p_pre_ha, k1p_pre_hb
    // P2i Lab (pfxh, the Fast core): D1's step takes the next instruction's first byte too
    output            k1q_pfh,        // the hint holds in this clock: one byte more, 0F,
    output            k1q_pfh66,      //   or 66;
    output            k1q_blk,        // D1 stands still in this clock (k1q_avail is 0): its window is read again,
    output            k1q_pfu,        //   because that byte was another one: it is given back
    input             k1p_pfc8,       // eight prefix bytes or more: no 0F is taken behind the next one
    input      [3:0]  k1p_pre_hadv,
    input      [2:0]  k1p_pre_ha,     // P2i Lab (advsum): k1p_pre_hadv's two terms (k1p_pre_ha + k1p_pre_hb)
    input      [2:0]  k1p_pre_hb,
    input             i_issue,        // P2i Lab: D2 issues: the last select of the D1 window
    input             i_stop,         // P2i Lab (gostop): i_issue in two parts, i_iss_x && !i_stop
    input             i_iss_x,
    output     [31:0] k2q,       // 4 bytes at pop_cursor + k2p_off
    output     [5:0]  k2q_avail,     // bytes fetched beyond that point
    input      [4:0]  k2p_off,       // literal offset from the pop cursor
    input      [4:0]  k2p_lit,       // P2i Lab (k2sel): k2p_off in its parts, registers and one late bit: the first literal's offset,
    input      [2:0]  k2p_sz,        //   its size,
    input             k2p_two,       //   and whether the second one is read, behind it
    output            q_full,
    input             pop_now,       // one instruction completed D2
    input      [4:0]  pop_len,       // its full byte length (registered source)

    // Flush from microcode
    input             q_flush,
    input      [31:0] pf_flush_addr, // LINEAR address
    input      [31:4] pf_flush_next_line, // P2i Lab (fl16): pf_flush_addr[31:4] + 1, from its own adders
    // P2i Lab (flown): q_flush's terms: fl_st || (!fl_stall && (fl_wd || (fl_br && !fl_brd)))
    input             fl_st,         // a flush that waits for nothing
    input             fl_stall,      // the stall
    input             fl_wd,         // the word in EX flushes, if nothing stalls,
    input             fl_br,         //   or its branch jumps,
    input             fl_brd,        //   and has flushed before

    // Toggle interface to paging unit
    output reg        pf_req_toggle,
    output reg [31:0] pf_linear_addr,
    output reg        pf_redirect_queued,
    input             pf_ack_toggle,
    input      [127:0] pf_rdata,
    input             pf_fault,      // page fault response for this fetch
    input      [2:0]  pf_fault_code,
    input      [31:0] pf_fault_addr,
    input             pf_vid,        // P2i Lab (vidcode, l1_icache.sv): with the answer: a line of the video memory, not read
    output            pf_vid_go,     //   the fetch on its way is for bytes that the program needs: read it from there too
    input             fetch_blocked, // decoder needs bytes beyond buffered data
    output reg        ifetch_fault,  // registered one-shot architectural fault
    output     [2:0]  ifetch_fault_code,
    output     [31:0] ifetch_fault_addr,

    // Control
    input             pf_suspend,    // external suspend (e.g. page fault handler active)
    input             halt_speculative, // decode queue holds a taken JMP/CALL: stop fetching past it
    // P2i Lab: a CALL / JMP r/m (FF /2-/5) has issued and not yet flushed: its fall-through is
    // never executed, so no sequential fetch past it either (a register, z486.sv ind_xfer_r)
    input             halt_ind_xfer,
    input             pf_ask_again,  // P2i Lab (pfagain): CR3 or CR0 is loaded, or an INVLPG runs, in this clock or the one before: the tables may say something else

    input             spec_req,
    input      [31:0] spec_linear,
    // P2i Lab (study 7, fe7-spec3): spec_linear == spec_cmp_cs + (spec_cmp_ret ? spec_cmp_rsb :
    // spec_cmp_d32 ? spec_cmp_el + spec_cmp_disp : {16'h0, (spec_cmp_el + spec_cmp_disp)[15:0]});
    // all registers except spec_cmp_disp, the late displacement
    input      [31:0] spec_cmp_cs,
    input      [31:0] spec_cmp_el,
    input      [31:0] spec_cmp_disp,
    input      [31:0] spec_cmp_rsb,
    input             spec_cmp_d32,
    input             spec_cmp_ret,
    input             spec_owner,    // the currently-executing instruction is the
                                     // one that requested the buffered/in-flight
                                     // spec fetch: its taken-flush address equals
                                     // the spec target BY CONSTRUCTION (same
                                     // adder inputs), so no address compare
    input             spec_store_valid,
    input      [31:0] spec_store_linear,
`ifdef P2I_CORE_FAST
    // P2i Lab (tline): see "TARGET LINES" below
    input             tl_rd,         // a branch in D2 may ask: spec_req without its late terms
    output     [7:0]  tl_tgt,        // P2i Lab (rmw2): bits 11:4 of the target of the relative branch in D2
    input             spec_nofetch,  // with spec_req: only look in the target lines (bjh: a Jcc
    input             bt_v,                // P2i Lab (brt1; z486.sv): D2 holds a branch guessed taken: the queue turns to tl_t_r
    input             bt_h,                //   D2 holds no branch: its adders look for the target of D1's
    input      [13:0] bt_d,                //   by D1's displacement
    input      [2:0]  bt_l,                //   and length
    output            bt_page,             //   it lies in the page of the branch
    output            bt_near,             //   a store of this clock is near the target
    output     [31:0] bt_t,
                                     //   predicted not taken)
    input             spec_drop,     // the branch that owns the request is not taken
    input             tl_user,       // the privilege level is 3 (P2i Lab, tluser: a clock late)
    input             tl_user_now,   //   now (simulation only: the check)
    input             tl_puser,      //   the level that the paging unit checks fetches with, now
    input             tl_kill_all,   // INVLPG, A20M#, the caches off, a page table entry written
    output     [7:0]  bjh_ridx,      // P2i Lab (bjh): linear bits 9:2 of the D1 cursor's dword (bjh2)
    // P2i Lab (dtc): the instructions kept decoded at branch targets (decoder.sv, DECODED TARGETS)
    output     [8:0]  dtc_ra,        // the read's address: linear bits 11:3 of the target (with tl_rd; dtc2: bit 3 too)
    output            dtc_rel,       //   for a relative branch
    output     [11:0] dtc_t,         // the last read's target
    output            dtc_hit,       // its line is kept, and the branch that executes owns the answer
    output            dtc_clr,       // another line is kept from now on
    output     [7:0]  dtc_clr_i,     //   at this index
    input             dtc_sel,       // the answer is the decoded instruction at the target
    input      [2:0]  dtc_sel_p,     //   P2i Lab (dtpar): the same in three parts, for the window's place
    input      [4:0]  dtc_end,       //   bits 3:0 of the target + its length
    input             dtx_x,         // P2i Lab (dtx): the entry read is of an instruction that goes on in the next line
    input             dtx_kw,        //   an entry ended in the clock of the read, or this one since
    output            dtx_two,       //   this flush seeds both lines
`endif
    input             spec_global_kill
);

// 32-byte prefetch queue (8 x 32-bit words).  Cache fills write up to four
// queue words at once.  After a branch into the middle of a cache line, the
// first fill drops words before the target address and starts decoding at the
// requested byte offset.
reg [31:0] prefetch_queue [7:0];
reg [3:0]  pf_rptr;                  // Pop cursor word (0-7) with wraparound bit
reg [3:0]  pf_wptr;                  // Write pointer (0-7) with wraparound bit
reg [1:0]  pf_byte_offset;           // Pop cursor byte offset within dword (0-3)
reg [3:0]  k1p_word;                  // D1 cursor word, >= pop cursor
reg [1:0]  k1p_boff;                  // D1 cursor byte offset
reg [1:0]  pf_fetch_word_start;      // First word to keep from next fetched line
reg        pf_suspended;             // Prefetch suspended (page fault until flush)
reg        pf_fault_reported;        // retained fault has been sent to the core
reg [2:0]  pf_fault_code_r;
reg        pf_drop_inflight;         // Drop next prefetch result (flush during in-flight)
reg [31:0] pf_fetch_addr;            // Next LINEAR cache-line address to prefetch

// P2i Lab (flown, timing only, both cores, 2026-12-23): THE FLUSH'S LAST GATE ONCE FOR EACH GROUP OF ITS READERS HERE. q_flush is known late (a branch on flags that
// are being written, the stall) and has about 650 readers, more than half of them here: the fitter puts it in the middle of them all, and two gates with
// 50 to 256 readers followed. Now its terms come in, and one gate makes it for the window's bytes 0 and 1 (fl_w0), one for the others (fl_w1), for the
// pointers and D1's cursor (fl_p), the queue's enables (fl_q), the addresses and the state (fl_a); the queue's data selects take the terms themselves
// (pq_tl, pq_ln, below). Check "P2I FLOWN" (simulation): each of them is q_flush, in every clock. +p2i_flown_break=N (simulation only, broken versions
// for it): 1, the queue's data selects do not ask for the stall; 2, the window does not see a RET's flush; 3, the pointers do not see a microcode word's flush.
logic [1:0] flown_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_flown_break=%d", flown_break_sim)) flown_break_sim = 2'd0;
// synthesis translate_on
function automatic logic fl_gate(input logic st, input logic stall, input logic wd, input logic br, input logic brd);
    fl_gate = st || (!stall && (wd || (br && !brd)));
endfunction
`Z486_KEEP_NODE wire fl_w0 = fl_gate(fl_st && (flown_break_sim != 2'd2), fl_stall, fl_wd, fl_br, fl_brd);
`Z486_KEEP_NODE wire fl_w1 = fl_gate(fl_st && (flown_break_sim != 2'd2), fl_stall, fl_wd, fl_br, fl_brd);
`Z486_KEEP_NODE wire fl_p  = fl_gate(fl_st, fl_stall, fl_wd && (flown_break_sim != 2'd3), fl_br, fl_brd);
`Z486_KEEP_NODE wire fl_q  = fl_gate(fl_st, fl_stall, fl_wd, fl_br, fl_brd);
`Z486_KEEP_NODE wire fl_a  = fl_gate(fl_st, fl_stall, fl_wd, fl_br, fl_brd);
// synthesis translate_off
longint p2i_flo_n [0:4] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ({fl_w0, fl_w1, fl_p, fl_q, fl_a} !== {5{q_flush}})
        $fatal(1, "P2I FLOWN MISMATCH: the flush for the window %b %b, the pointers %b, the queue %b, the addresses %b, the flush %b (terms %b %b %b %b %b)", fl_w0, fl_w1,
               fl_p, fl_q, fl_a, q_flush, fl_st, fl_stall, fl_wd, fl_br, fl_brd);
    if (q_flush && fl_st)                               p2i_flo_n[0] <= p2i_flo_n[0] + 1;
    if (q_flush && !fl_st && fl_wd)                     p2i_flo_n[1] <= p2i_flo_n[1] + 1;
    if (q_flush && !fl_st && !fl_wd)                    p2i_flo_n[2] <= p2i_flo_n[2] + 1;
    if (!fl_st && fl_stall && (fl_wd || (fl_br && !fl_brd))) p2i_flo_n[3] <= p2i_flo_n[3] + 1;
    if (!q_flush && !fl_stall && fl_br && fl_brd)       p2i_flo_n[4] <= p2i_flo_n[4] + 1;
end
final $display("[prefetch] flown coverage: flushes that wait for nothing %0d, by a word %0d, by a branch %0d; clocks in which one waits for the stall %0d, branches that flushed before %0d",
               p2i_flo_n[0], p2i_flo_n[1], p2i_flo_n[2], p2i_flo_n[3], p2i_flo_n[4]);
// synthesis translate_on

wire [7:0] st_pl = spec_store_linear[11:4];
wire       st_px = (spec_store_linear[3:0] >= 4'd13);
// a store (valid v, in-page line l, may cross x) that may have written the line with bits 'line'
function automatic logic st_hits(input logic v, input logic [7:0] l, input logic x,
                                 input logic [7:0] line);
    st_hits = v && ((l == line) || (x && (l == line - 8'd1)));
endfunction

`ifdef P2I_CORE_FAST
//=============================================================================
// P2i Lab (tline), the Fast core only, 2026-12-16: TARGET LINES
//
// The lines that the instruction cache gives to the prefetch are kept in two block RAMs: 256 lines,
// one RAM for the lines whose address bit 4 is 0, one for the others. A branch in D2 whose target T
// is known (a relative Jcc, JMP or CALL, a RET predicted by the return-address stack) reads T's line
// and the line after it together, in the clock of its request, at the address its own adder makes.
// The answer is there in the next clock, when the branch executes and flushes: the queue takes both
// lines. A taken branch then costs the 3 clocks of the 486 manual wherever it goes and wherever its
// target instruction lies in its line. Before, the prefetch kept one target line, the one that it had
// replaced, and the lines of its queue (qcap): a target in none of them cost 1 to 3 clocks more, and
// a first instruction across two lines about 3 more (its second line was asked for at the flush).
//
// - An entry: valid, user (fetched at privilege level 3), linear bits 31:12, the line. Its index is
//   the linear bits 11:4, which are physical bits too: every linear address of a line gives the same
//   index, so a store finds the entry of its line whatever its linear address, without a compare.
// - Stores: each one ends the entry of its line, and of the line after it when it may cross into it
//   (first byte at offset 13-15), in the clock behind the one that took it (tl_st1). A read in that
//   clock or the one before still sees the entry: the registered stores are compared with the
//   request (tl_k_now).
// - A line that comes in is kept unless a store may have changed it since the instruction cache read
//   it (tl_fp_r): a store to the line from two clocks before the request on. An older store has left
//   the paging unit before that read (while it holds one, it takes no fetch: idle_pf_req), but it may still wait in the data cache (spopen, sthold):
//   the instruction cache's store_waits and the data cache's ifill_store_hit keep the line's read back until it stands in memory.
// - A DMA write, a CR3 or CR0 write, INVLPG, a change of A20M#, the caches switched off, a page
//   table entry written by the page walker: every entry ends (tl_sw clears them in 128 clocks; no
//   hit and no fill meanwhile, and none in the clock before).
// - The branch that asked owns the answer (spec_owner), as it owned a fetched line: its flush goes
//   to T by construction; no address is compared at the flush (check "P2I TLINE (a)").
// - A target that is not there is fetched as before, in the clock of the request: adopted by the
//   flush while it is on its way, or seeded from spec_line if it landed before.
// - The queue slots follow the address: after a flush a line goes to the half its address bit 4
//   names, so that each RAM feeds its own half of the queue.
// Checked in simulation, "P2I TLINE": (a) the owner's flush address; (b) the read addresses; (c) the
// seeded words against what memory holds (z486.sv). Switches (simulation): +p2i_tline_off (never a
// hit), +p2i_tline_late (a target is fetched only once the lines have missed), +p2i_tline_break=N
// (broken versions for the tests): 1, the stores of the last clocks are not compared with the request;
// 2, the second line of a crossing store is not ended; 3, a line is kept although a store touched it on
// its way; 4, the user bit is not compared; 5, the events that end everything do not; 6, the line
// after a page's last one is looked for in the same page.
logic       tl_off_sim = 1'b0;
logic       tl_late_sim = 1'b0;
logic [3:0] tl_break_sim = 4'd0;
logic       tl_seen_sim = 1'b1;      // a request was made (simulation: false in a state just restored)
// synthesis translate_off
initial tl_seen_sim = 1'b0;
always @(posedge clk) if (reset_n && spec_req && !q_flush) tl_seen_sim <= 1'b1;
initial begin
    if ($test$plusargs("p2i_tline_off")) tl_off_sim = 1'b1;
    if ($test$plusargs("p2i_tline_late")) tl_late_sim = 1'b1;
    if (!$value$plusargs("p2i_tline_break=%d", tl_break_sim)) tl_break_sim = 4'd0;
end
// synthesis translate_on
reg         spec_pend;               // the target's fetch waits for the port
reg         spec_inflight;           // the outstanding paging request is a target's fetch
reg         spec_mine;               //   the one of the request in tl_t_r
reg         spec_valid;              // spec_line holds the line of tl_t_r
reg [127:0] spec_line;
reg  [31:0] tl_t_r;                  // the last request's target T
reg         tl_first_r;              // the clock behind its read
reg         tl_k_r;                  // its answer is dead
reg         tl_st1_v, tl_st2_v;      // the stores of the last two clocks: valid,
reg  [7:0]  tl_st1_l, tl_st2_l;      //   linear bits 11:4,
reg         tl_st1_x, tl_st2_x;      //   first byte at offset 13-15 (may cross into the next line)
reg         tl_fp_r;                 // the line requested or on its way may be stale
reg         tl_fq1_r;                // the clock behind its request
reg         tl_puser_r;
reg         tl_kall_r = 1'b0;        // every entry ends
reg  [7:0]  tl_sw = 8'd0;            // the clearing: the next index; bit 7: done
reg  [6:0]  pfh_hq0, pfh_hq1;        // P2i Lab (pfxh): linear bits 16:10 of the same lines
reg  [5:0]  tl_hq0, tl_hq1;          // linear bits 9:4 of the line in each queue half (bjh, bjh2)
localparam integer TL_W = 150;       // valid, user, linear bits 31:12, the line
`Z486_BLOCK_RAM reg [TL_W-1:0] tl_ram0 [0:127];   // lines with address bit 4 clear
`Z486_BLOCK_RAM reg [TL_W-1:0] tl_ram1 [0:127];   // and set
reg  [TL_W-1:0] tl_q0, tl_q1;
`else
reg         spec_pend;               // latched request waiting for the port
reg  [31:0] spec_pend_addr;          // requested target (full: line + in-line offset)
reg  [31:4] spec_addr;               // line address of the in-flight/buffered fetch
reg  [3:0]  spec_off;                // target's in-line offset, latched at launch:
                                     //   drives the flush-hit seed placement from
                                     //   REGISTERS (pf_flush_addr arrives too late)
reg         spec_inflight;           // the outstanding paging request is the spec fetch
reg         spec_valid;              // spec_line holds the line at spec_addr
reg         spec_adopted_r;          // post-flush fill is an adopted spec line: buffer it too
reg         spec_poison;             // a store/snoop occurred since the fetch started
reg [127:0] spec_line;
// Victim entry: the previously buffered target line, kept when a new spec
// request replaces it, so two branches in one loop (a not-taken exit test and
// the back edge) do not evict each other's target every iteration.
reg         spec_b_valid;
reg  [31:4] spec_b_addr;
reg [127:0] spec_b_line;

// Normal 386 self-modifying code performs a frontend-flushing branch after
// the store. Keep the buffered target coherent for that branch without
// discarding it for unrelated data stores. Global events remain conservative.
// P2i Lab (speckill), 2026-12-05: a store is compared with a buffered line on the in-page bits
// 11:4 only, and with the line after its own too when its first byte is at offset 13-15 (it may
// cross into it). The whole linear compare missed a store that straddles two lines (XOR [ebx],dx
// at offset 15 writes the first byte of the next line) and a store through another linear address
// of the same page (a linear alias): the jump that followed ran the old bytes, where a 486 fetches
// them again (tests/p2i/p2i_qcap, run 636). A store to the same in-page line of another page now
// ends the entry too: the line is fetched again (a few clocks, rare). +p2i_speckill_old: the old
// compare (broken on purpose).
logic speckill_old_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_speckill_old")) speckill_old_sim = 1'b1;
// synthesis translate_on
wire spec_store_hit = speckill_old_sim
    ? (spec_store_valid && (spec_addr == spec_store_linear[31:4]))
    : st_hits(spec_store_valid, st_pl, st_px, spec_addr[11:4]);
wire spec_kill = spec_global_kill || spec_store_hit;
wire spec_b_store_hit = speckill_old_sim
    ? (spec_store_valid && (spec_b_addr == spec_store_linear[31:4]))
    : st_hits(spec_store_valid, st_pl, st_px, spec_b_addr[11:4]);
`endif

// synthesis translate_off
bit TRACE_FLUSH_EN;
initial TRACE_FLUSH_EN = $test$plusargs("trace_flush");
// Sim-only: the queue powers up X.  k1q is reset to 0, but k2q
// (combinational over the queue) would be X until the first fill.  Hardware
// defines the queue via reset+fill before any decode; zero it here so sim
// matches.
initial for (int k = 0; k < 8; k++) prefetch_queue[k] = 32'h0;
// synthesis translate_on

function automatic [2:0] ptr_idx(input [3:0] ptr);
    begin
        ptr_idx = ptr[2:0];
    end
endfunction

wire [3:0] pf_word_count = pf_wptr - pf_rptr; // 0..8 valid queue words
wire       q_empty = (pf_word_count == 4'd0);
wire [5:0] pf_byte_count = q_empty ? 6'd0 :
                           ({2'b00, pf_word_count} << 2) - {4'b0000, pf_byte_offset};
assign q_full = (pf_word_count == 4'd8);

// D1 cursor byte availability.  The cursor may legitimately sit BEYOND the
// write pointer (a skeleton handoff advances it past literal bytes that are
// still being fetched), so derive it as pop-relative lead vs the buffered
// byte count and clamp at zero.
// P2i Lab: the same value from the three pointers directly, without the three serial carry
// chains (k1p_word - pf_rptr, the lead in bytes, the buffered count minus the lead). With
// r = pf_rptr, w = pf_wptr, ob = pf_byte_offset, k = k1p_word, kb = k1p_boff (words mod 16),
// the old value is 0 when (w - r) mod 16 <= (k - r) mod 16 (D1 at or beyond the write
// pointer, an empty queue included) or when D1 sits behind the pop cursor in its word
// (k == r, kb < ob); otherwise it is 4 * ((w - k) mod 16) - kb = {(w - k - [kb != 0]) mod 16,
// (-kb) mod 4}. (w - r) mod 16 < (k - r) mod 16 is the cyclic order of w and k seen from r, a
// 3-input function of the plain compares w < r, k < r and w < k; equality is w == k. Exact
// for every value of the five fields (no invariant): the AVAIL check below tests all 2^16 of
// them at time 0 through this same function, and k1q_avail against the old lines every cycle.
function automatic [5:0] d1_avail(input logic [3:0] pop_w,  // r: pop cursor word
                                  input logic [3:0] wr_w,   // w: write pointer
                                  input logic [1:0] pop_b,  // ob: pop cursor byte offset
                                  input logic [3:0] d1_w,   // k: D1 cursor word
                                  input logic [1:0] d1_b);  // kb: D1 cursor byte offset
    logic       b, wltr, kltr, wltk, lt, zero;
    logic [3:0] magp;
    begin
        b    = (d1_b != 2'd0);
        magp = wr_w - d1_w - {3'b000, b};
        wltr = (wr_w < pop_w);
        kltr = (d1_w < pop_w);
        wltk = (wr_w < d1_w);
        lt   = wltr ? (kltr && wltk) : (kltr || wltk);  // (w - r) mod 16 < (k - r) mod 16
        zero = lt || (wr_w == d1_w) || ((d1_w == pop_w) && (d1_b < pop_b));
        d1_avail = zero ? 6'd0 : {magp, 2'd0 - d1_b};
    end
endfunction
`ifdef P2I_CORE_FAST
reg        pfh_r, pfh66_r;            // P2i Lab (pfxh, below): the hint for D1's present step, and its kind
reg        pfh_blk_r, pfh_bad_r;      //   D1 stands still; the byte taken too was another one
`else
wire       pfh_r = 1'b0, pfh66_r = 1'b0, pfh_blk_r = 1'b0, pfh_bad_r = 1'b0;
`endif
wire [5:0] k1q_av = d1_avail(pf_rptr, pf_wptr, pf_byte_offset, k1p_word, k1p_boff);
assign k1q_avail = pfh_blk_r ? 6'd0 : k1q_av;
// synthesis translate_off
// P2i Lab: AVAIL check. The old lines, kept here only (renamed), and the same old formula as a
// function of the five fields (pf_byte_count written out) for the exhaustive self-test.
wire [3:0] p2i_avail_lead_words = k1p_word - pf_rptr;
wire [6:0] p2i_avail_lead = {1'b0, p2i_avail_lead_words, 2'b00} + {5'b00000, k1p_boff} -
                            {5'b00000, pf_byte_offset};
wire [7:0] p2i_avail_s = {2'b00, pf_byte_count} - {1'b0, p2i_avail_lead};
wire [5:0] p2i_avail_old_live = p2i_avail_s[7] ? 6'd0 : p2i_avail_s[5:0];
function automatic [5:0] p2i_avail_old(input logic [3:0] o_r, input logic [3:0] o_w,
                                       input logic [1:0] o_ob, input logic [3:0] o_k,
                                       input logic [1:0] o_kb);
    logic [3:0] wc, lw;
    logic [5:0] pbc;
    logic [6:0] ld;
    logic [7:0] sd;
    begin
        wc  = o_w - o_r;
        pbc = (wc == 4'd0) ? 6'd0 : ({2'b00, wc} << 2) - {4'b0000, o_ob};
        lw  = o_k - o_r;
        ld  = {1'b0, lw, 2'b00} + {5'b00000, o_kb} - {5'b00000, o_ob};
        sd  = {2'b00, pbc} - {1'b0, ld};
        p2i_avail_old = sd[7] ? 6'd0 : sd[5:0];
    end
endfunction
// (a) Time 0: d1_avail, the function the RTL calls, against the old formula over every
//     (r, w, ob, k, kb), reachable or not. No state: it needs no reset and no testbench.
initial begin : p2i_avail_selftest
    for (int ir = 0; ir < 16; ir++)
        for (int iw = 0; iw < 16; iw++)
            for (int ik = 0; ik < 16; ik++)
                for (int iob = 0; iob < 4; iob++)
                    for (int ikb = 0; ikb < 4; ikb++)
                        if (d1_avail(4'(ir), 4'(iw), 2'(iob), 4'(ik), 2'(ikb)) !==
                            p2i_avail_old(4'(ir), 4'(iw), 2'(iob), 4'(ik), 2'(ikb)))
                            $fatal(1, "P2I AVAIL MISMATCH: self-test r %0d w %0d ob %0d k %0d kb %0d new %0d old %0d",
                                   ir, iw, iob, ik, ikb,
                                   d1_avail(4'(ir), 4'(iw), 2'(iob), 4'(ik), 2'(ikb)),
                                   p2i_avail_old(4'(ir), 4'(iw), 2'(iob), 4'(ik), 2'(ikb)));
end
// (b) every clock edge out of reset: the RTL output (the call and its arguments included)
//     against the old lines on the live registers; (c) the self-test's reference function
//     against the same old lines. Combinational identities on the current registers: no
//     start-up delay, testbench writes cannot upset them. The X guard only matters to a
//     4-state simulator.
always @(posedge clk)
    if (reset_n && (^{pf_rptr, pf_wptr, pf_byte_offset, k1p_word, k1p_boff} !== 1'bx)) begin
        if (k1q_av !== p2i_avail_old_live)
            $fatal(1, "P2I AVAIL MISMATCH: avail %0d old %0d (rptr %0d.%0d wptr %0d d1 %0d.%0d)",
                   k1q_av, p2i_avail_old_live, pf_rptr, pf_byte_offset, pf_wptr,
                   k1p_word, k1p_boff);
        if (p2i_avail_old(pf_rptr, pf_wptr, pf_byte_offset, k1p_word, k1p_boff) !==
            p2i_avail_old_live)
            $fatal(1, "P2I AVAIL MISMATCH: self-test reference %0d, old lines %0d (rptr %0d.%0d wptr %0d d1 %0d.%0d)",
                   p2i_avail_old(pf_rptr, pf_wptr, pf_byte_offset, k1p_word, k1p_boff),
                   p2i_avail_old_live, pf_rptr, pf_byte_offset, pf_wptr, k1p_word, k1p_boff);
    end
// synthesis translate_on

// D2 literal window: pop_cursor + k2p_off, over REGISTERED queue words.
// P2i Lab (k2rc, space only, both cores, 2026-12-23): the four bytes by rows and columns, as D1's window (winsh, below): their place in the queue in
// one sum of five bits, a row of eleven bytes at its upper two bits, five of them at the next two, four at the last one. It was two sums, two
// words out of eight, and both moved by the byte. Check "P2I K2RC" (simulation): the former bytes, in every clock. +p2i_k2rc_break=1 (simulation
// only, a broken version for it): the last row does not go round to the queue's first bytes.
logic k2rc_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_k2rc_break")) k2rc_break_sim = 1'b1;
// synthesis translate_on
logic [255:0] pq_flat;                 // the queue, word k at [32k +: 32]
always_comb for (int k = 0; k < 8; k++) pq_flat[32*k +: 32] = prefetch_queue[k];
// P2i Lab (k2sel, timing only, both cores, 2026-12-24): both places, the first literal's and the second's, are added from registers; which one is read comes
// last (it asks whether D2's window is complete). That stood in front of two additions, the bytes' choice and the displacement's register. Check "P2I K2RC",
// in every clock. +p2i_k2sel_break=1 (simulation only, a broken version for it): the second literal is read at the first one's place.
logic k2sel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_k2sel_break=1")) k2sel_break_sim = 1'b1;
longint p2i_k2s_n = 0;
always @(posedge clk) if (reset_n && k2p_two && (k2p_sz != 3'd0)) p2i_k2s_n <= p2i_k2s_n + 1;
final $display("[prefetch] k2sel coverage: clocks at a second literal %0d", p2i_k2s_n);
// synthesis translate_on
wire [4:0]  k2_p0 = {pf_rptr[2:0], pf_byte_offset} + k2p_lit;
wire [4:0]  k2_p1 = {pf_rptr[2:0], pf_byte_offset} + k2p_lit + {2'b00, k2p_sz};
`Z486_KEEP_NODE wire [4:0] k2_p;
assign      k2_p = (k2p_two && !k2sel_break_sim) ? k2_p1 : k2_p0;
wire [87:0] k2_r = k2_p[4] ? (k2_p[3] ? {k2rc_break_sim ? 24'd0 : pq_flat[23:0], pq_flat[255:192]} : pq_flat[215:128])
                           : (k2_p[3] ? pq_flat[151:64] : pq_flat[87:0]);
wire [39:0] k2_c = k2_p[2] ? (k2_p[1] ? k2_r[87:48] : k2_r[71:32]) : (k2_p[1] ? k2_r[55:16] : k2_r[39:0]);
assign k2q = k2_p[0] ? k2_c[39:8] : k2_c[31:0];
// synthesis translate_off
wire [5:0]  p2i_k2_sum = {4'b0000, pf_byte_offset} + {1'b0, k2p_off};
wire [3:0]  p2i_k2_word = pf_rptr + {1'b0, p2i_k2_sum[4:2]};
wire [63:0] p2i_k2_two = {prefetch_queue[ptr_idx(p2i_k2_word + 4'd1)], prefetch_queue[ptr_idx(p2i_k2_word)]};
wire [31:0] p2i_k2q_old = p2i_k2_two[{p2i_k2_sum[1:0], 3'b000} +: 32];
always @(posedge clk)
    if (reset_n && (k2q !== p2i_k2q_old))
        $fatal(1, "P2I K2RC MISMATCH: the literal's bytes %08x, before %08x (pop cursor %0d.%0d, %0d bytes behind it)", k2q, p2i_k2q_old,
               pf_rptr, pf_byte_offset, k2p_off);
// synthesis translate_on
wire [6:0] k2q_avail_s = {1'b0, pf_byte_count} - {2'b00, k2p_off};
assign k2q_avail = k2q_avail_s[6] ? 6'd0 : k2q_avail_s[5:0];

wire pf_inflight = (pf_req_toggle != pf_ack_toggle);

reg pf_ack_prev;
wire pf_ack_edge = (pf_ack_toggle != pf_ack_prev);

// P2i Lab (vidcode, a correction, both cores, 2026-12-24; l1_icache.sv): CODE IN THE VIDEO MEMORY. The instruction cache answers pf_vid for a line of
// A0000h-BFFFFh and has not read it. To the fetch this is a refused one: a target's line is dropped, any other one suspends the prefetch (pf_suspended).
// When the decoder has nothing left (fetch_blocked, the moment in which the fault of a refused fetch is raised) the program needs the line: it is asked for
// again, with pf_vid_go, and the instruction cache reads it. pf_vid_r: the refusal that suspends is this one, no fault. All from registers. (A refused fetch
// is asked for once more in the clock of its answer, as before with a fault: pf_vid_out waits for the end of that one.)
wire pf_refused = pf_fault || pf_vid;
wire pf_vid_out = (pf_req_toggle != pf_ack_prev);                 // a request was on its way when this clock began
reg  pf_vid_r, pf_vid_go_r;
assign pf_vid_go = pf_vid_go_r && !spec_inflight;                 // (not a target's fetch that is still on its way)
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        pf_vid_r    <= 1'b0;
        pf_vid_go_r <= 1'b0;
    end else begin
        if (pf_refused && !spec_inflight && !pf_drop_inflight)
            pf_vid_r <= pf_vid;
        if (fl_a || (pf_ack_edge && !spec_inflight))
            pf_vid_go_r <= 1'b0;
        else if (pf_suspended && pf_vid_r && fetch_blocked && !pf_vid_out)
            pf_vid_go_r <= 1'b1;
    end
end
// synthesis translate_off
longint p2i_vcp_n = 0, p2i_vcp_t = 0, p2i_vcp_s = 0;
always @(posedge clk) if (reset_n) begin
    if (pf_ack_edge && pf_vid && spec_inflight) p2i_vcp_t <= p2i_vcp_t + 1;
    if (pf_ack_edge && pf_vid && !spec_inflight && !pf_drop_inflight && !fl_a) p2i_vcp_s <= p2i_vcp_s + 1;
    if (good_ack && pf_vid_go) p2i_vcp_n <= p2i_vcp_n + 1;
    if (pf_vid && !pf_ack_edge) $fatal(1, "P2I VIDCODE MISMATCH: a line of the video memory refused without an answer");
    if (pf_ack_edge && pf_vid && pf_vid_go && !pf_drop_inflight) $fatal(1, "P2I VIDCODE MISMATCH: the line %08x that the program needs is refused", pf_fetch_addr);
    if (pf_ack_edge && pf_vid_go && !pf_drop_inflight && !pf_refused && !good_ack) $fatal(1, "P2I VIDCODE MISMATCH: no room for the line %08x that the program needs", pf_fetch_addr);
end
final if ((p2i_vcp_n + p2i_vcp_t + p2i_vcp_s) != 0)
    $display("[prefetch] vidcode coverage: lines of the video memory: targets' dropped %0d, sequential ones that wait for the program %0d, taken when it needs them %0d",
             p2i_vcp_t, p2i_vcp_s, p2i_vcp_n);
// synthesis translate_on
wire [2:0] fetch_write_words = 3'd4 - {1'b0, pf_fetch_word_start};
// A spec-fetch response goes to the spec buffer, never the queue.
`ifdef P2I_CORE_FAST
// P2i Lab (nline, the Fast core, 2026-12-16): THE NEXT LINE IS ASKED FOR EARLY. A sequential line was
// asked for when the queue had room for it, 16 bytes or fewer left behind the pop cursor, and its bytes
// reached the decoder three clocks later (the request, the look-up, the write into the queue): long
// instructions, 6 bytes each in Quake's loops, emptied the queue first and waited 1 to 3 clocks a line.
// Now the line is asked for while 6 words or fewer are left. The queue still takes a line only when it
// has room for it (nl_room, 4 words or fewer left): a line that comes too early is dropped and asked for
// again at once, every second clock, so nothing is kept outside the queue: it holds what it held, 32 bytes
// at most, and a store before them is seen as before. A fault of an early line waits in pf_suspended until
// the decoder needs the line. +p2i_nline=4 (simulation): the old rule. +p2i_nline_break=1 (simulation, a
// broken version for the checks): a line that finds no room is taken for granted, so its bytes are lost.
integer     nl_thr = 6;
logic       nl_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if (!$value$plusargs("p2i_nline=%d", nl_thr)) nl_thr = 6;
    if ($test$plusargs("p2i_nline_break=1")) nl_break_sim = 1'b1;
end
// synthesis translate_on
wire nl_room  = (pf_word_count <= 4'd4);
wire good_ack = pf_ack_edge && !pf_drop_inflight && !pf_refused && !spec_inflight && nl_room;                // (vidcode)
`else
wire good_ack = pf_ack_edge && !pf_drop_inflight && !pf_refused && !spec_inflight;                            // (vidcode)
`endif
// P2i Lab (pfroom, timing only, 2026-12-17): the room behind a line that comes in this clock and the room without it, both from
// registers; its arrival (good_ack: the instruction cache's hit) chooses. It went through the addition and the compare.
// Check "P2I PFROOM". +p2i_pfroom_break=1 (simulation only, a broken version for it): the line that comes is not counted.
logic pfroom_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_pfroom_break=1")) pfroom_break_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire pf_room_n = ({1'b0, pf_word_count} <= 5'(nl_thr));           // P2i Lab (nline)
wire pf_room_a = (({1'b0, pf_word_count} + {2'b00, fetch_write_words}) <= 5'(nl_thr)) || (pfroom_break_sim && pf_room_n);
`else
wire pf_room_n = ({1'b0, pf_word_count} <= 5'd4);
wire pf_room_a = (({1'b0, pf_word_count} + {2'b00, fetch_write_words}) <= 5'd4) || (pfroom_break_sim && pf_room_n);
`endif
wire pf_has_line_space = good_ack ? pf_room_a : pf_room_n;
// synthesis translate_off
wire [4:0] p2i_pfr_words = {1'b0, pf_word_count} + (good_ack ? {2'b00, fetch_write_words} : 5'd0);
`ifdef P2I_CORE_FAST
wire       p2i_pfr_room  = (p2i_pfr_words <= 5'(nl_thr));
`else
wire       p2i_pfr_room  = (p2i_pfr_words <= 5'd4);
`endif
always @(posedge clk)
    if (reset_n && (pf_has_line_space !== p2i_pfr_room))
        $fatal(1, "P2I PFROOM MISMATCH: room %b, with %0d words %b", pf_has_line_space, p2i_pfr_words, p2i_pfr_room);
// synthesis translate_on

// P2i Lab: halt_ind_xfer holds the sequential fetch as halt_speculative does (seed_now with it).
// The fetch at the flush (pf_can_fetch_after_flush) and the queued redirect are not held: the
// target of the CALL / JMP r/m is fetched as before.
wire pf_can_fetch = pf_has_line_space && !pf_suspended && !pf_suspend &&
                    !fl_a && !pf_inflight && !halt_speculative && !halt_ind_xfer;     // (flown)
`ifdef P2I_CORE_FAST
wire fl_two;                         // P2i Lab (tline): this flush seeds two lines: no room for another
wire pf_can_fetch_after_flush = fl_a && !pf_suspend && !pf_inflight && !fl_two;
`else
wire pf_can_fetch_after_flush = fl_a && !pf_suspend && !pf_inflight;
`endif
// synthesis translate_off
// P2i Lab: +p2i_nopf_stats prints at the end the cycles in which halt_ind_xfer alone held a
// sequential fetch, the flushes, and the queued redirects (a non-target fetch in flight at the
// flush: the target request waits for it) among all flushes and among those of an instruction
// with halt_ind_xfer set. base7 has no such counters: count its queued redirects with +pf_evt
// ("PF flush" lines with specinfl=0 pfinfl=1 ack=0).
bit     P2I_NOPF_STATS;
initial P2I_NOPF_STATS = $test$plusargs("p2i_nopf_stats");
longint p2i_nopf_held = 0, p2i_nopf_flushes = 0, p2i_nopf_queued = 0;
longint p2i_nopf_ff_flushes = 0, p2i_nopf_ff_queued = 0;
always @(posedge clk)
    if (reset_n) begin
        if (pf_has_line_space && !pf_suspended && !pf_suspend && !q_flush && !pf_inflight &&
            !halt_speculative && halt_ind_xfer)
            p2i_nopf_held <= p2i_nopf_held + 1;
        if (q_flush) begin
            p2i_nopf_flushes <= p2i_nopf_flushes + 1;
            if (pf_inflight && !pf_ack_edge && !spec_inflight)
                p2i_nopf_queued <= p2i_nopf_queued + 1;
            if (halt_ind_xfer) begin
                p2i_nopf_ff_flushes <= p2i_nopf_ff_flushes + 1;
                if (pf_inflight && !pf_ack_edge && !spec_inflight)
                    p2i_nopf_ff_queued <= p2i_nopf_ff_queued + 1;
            end
        end
    end
final
    if (P2I_NOPF_STATS)
        $display("[P2I NOPF] sequential fetches held %0d cycles; flushes %0d, queued redirects %0d; flushes of FF /2-/5 %0d, queued %0d",
                 p2i_nopf_held, p2i_nopf_flushes, p2i_nopf_queued, p2i_nopf_ff_flushes,
                 p2i_nopf_ff_queued);
// synthesis translate_on

// Fetches may run ahead of execution, so a sequential prefetch fault is not an
// exception until decode actually needs bytes from the faulted line.
// P2i Lab (pfagain, a correction, both cores, 2026-12-24): A REFUSAL DOES NOT OUTLIVE THE TABLES THAT GAVE IT. The line behind a MOV CR3, a MOV CR0 or an INVLPG
// had been refused before them; the code ran into that line, and the page fault came though the new tables have the page. It was so in z486 before our
// changes. Now these events take the refusal back (pf_ask_again), and the line is asked for again. Besides, a second request for the refused line leaves in
// the clock in which the refusal comes (not when a branch's target line goes first, nor while a backward Jcc halts the fetch); its answer counts now: a line that has come takes the refusal back, and no fault is raised while it is on its way
// or in the clock in which it comes (before, the line went into the queue, and the fault was raised with the address behind it).
// Found by random programs of level 0 code; tests/p2i/p2i_pfagain. Check "P2I PFAGAIN". +p2i_pfagain_off (simulation): as before (the check is silent).
// +p2i_pfagain_break=N (simulation only, broken versions for the tests): 1, the events do not take the refusal back; 2, the second answer does not;
// 3, the fault is raised without waiting for it.
logic       pfagain_off_sim = 1'b0;
logic [1:0] pfagain_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_pfagain_off")) pfagain_off_sim = 1'b1;
    if (!$value$plusargs("p2i_pfagain_break=%d", pfagain_break_sim)) pfagain_break_sim = 2'd0;
end
// synthesis translate_on
wire pf_line_came  = pf_ack_edge && !spec_inflight && !pf_drop_inflight && !pf_refused;                      // (vidcode)
wire pf_refuse_end = !pfagain_off_sim && ((pf_ask_again && !pf_fault_reported && (pfagain_break_sim != 2'd1)) || (pf_line_came && (pfagain_break_sim != 2'd2)));
// (registers: pf_ack_prev is the answer's toggle of the clock before)
wire pf_refuse_now = pfagain_off_sim || !((pf_ask_again && (pfagain_break_sim != 2'd1)) || ((pf_req_toggle != pf_ack_prev) && (pfagain_break_sim != 2'd3)));
// synthesis translate_off
logic   p2i_pa_new = 1'b0;                  // the refusal is younger than the last such event
longint p2i_pa_n = 0, p2i_pa_a = 0, p2i_pa_2 = 0;
always @(posedge clk) begin
    if (!reset_n) p2i_pa_new <= 1'b0;
    else begin
        if (pf_ack_edge && !spec_inflight && !pf_drop_inflight) p2i_pa_new <= pf_fault;
        if (pf_ask_again) p2i_pa_new <= 1'b0;
        if (pf_suspended && !pf_vid_r && !pf_fault_reported && fetch_blocked && pf_refuse_now && !q_flush) begin                // (vidcode)
            p2i_pa_n <= p2i_pa_n + 1;
            if (!pfagain_off_sim && (!p2i_pa_new || pf_ask_again || (pf_ack_edge && !spec_inflight && !pf_drop_inflight && !pf_fault) || (pf_req_toggle != pf_ack_toggle)))
                $fatal(1, "P2I PFAGAIN MISMATCH: the line at %08x: a refusal is raised that is no longer true (new %b, event %b, a request on its way %b)",
                       ifetch_fault_addr, p2i_pa_new, pf_ask_again, pf_req_toggle != pf_ack_toggle);
        end
        if (pf_suspended && pf_ask_again && !pf_fault_reported) p2i_pa_a <= p2i_pa_a + 1;
        if (pf_suspended && pf_line_came) p2i_pa_2 <= p2i_pa_2 + 1;
    end
end
final if (p2i_pa_n + p2i_pa_a + p2i_pa_2 > 0)
    $display("[prefetch] pfagain coverage: refusals raised %0d, clocks with one taken back by new tables %0d, by the line itself %0d", p2i_pa_n, p2i_pa_a, p2i_pa_2);
// synthesis translate_on
assign ifetch_fault_code = pf_fault_code_r;
// P2i Lab (pffa, space only, both cores, 2026-12-23): the address of the fault is the line that the prefetch still wants: a refused fetch does not
// move pf_fetch_addr, no other one leaves while pf_suspended is set, and the flush that moves it clears pf_suspended. It was kept in 32
// registers of its own here, behind the paging unit's (which nobody else reads). z486.sv reads it in the clock of ifetch_fault. Check "P2I
// PFFA" (simulation): the former address, in every clock with pf_suspended. +p2i_pffa_break=1 (simulation only, a broken version for it): the
// line beside it.
logic pffa_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_pffa_break")) pffa_break_sim = 1'b1;
// synthesis translate_on
assign ifetch_fault_addr = {pf_fetch_addr[31:5], pf_fetch_addr[4] ^ pffa_break_sim, 4'b0000};

`ifdef P2I_CORE_FAST
// P2i Lab (tline): the read addresses, each from its own adder: T's index for the RAM of the lines with
// address bit 4 set (T's line, or the next one when T's bit is 0), T + 16's for the other.
wire [11:0] tl_a   = spec_cmp_cs[11:0] + (spec_cmp_ret ? spec_cmp_rsb[11:0] : spec_cmp_el[11:0]);
wire [13:0] tl_d   = ({14{!spec_cmp_ret && !bt_v && !bt_h}} & {2'b00, spec_cmp_disp[11:0]}) | ({14{bt_h}} & bt_d);      // (brt1)
wire [2:0]  tl_bl  = {3{bt_h}} & bt_l;
wire [13:0] tl_s14 = {2'b00, tl_a} + tl_d + {11'd0, tl_bl};
wire [11:0] tl_s   = tl_s14[11:0];
assign      tl_tgt = tl_s[11:4];                 // (rmw2)
assign      bt_page = (tl_s14[13:12] == 2'b00);
assign      bt_t    = tl_t_r;
wire [11:0] tl_sn  = tl_a + {7'd0, 1'b1, 1'b0, tl_bl} + tl_d[11:0];
wire [6:0]  tl_ra0 = tl_sn[11:5];
wire [6:0]  tl_ra1 = tl_s[11:5];
// a store (registered: valid v, in-page line l, may cross x) to line t, or to the line after it
function automatic logic tl_near(input logic v, input logic [7:0] l, input logic x,
                                 input logic [7:0] t);
    logic [7:0] df;
    begin
        df = l - t;
        tl_near = v && ((df == 8'd0) || (df == 8'd1) || (x && (df == 8'hFF)));
    end
endfunction
wire tl_k_st1  = tl_near(tl_st1_v, tl_st1_l, tl_st1_x, tl_t_r[11:4]);
wire tl_k_st2  = tl_first_r && tl_near(tl_st2_v, tl_st2_l, tl_st2_x, tl_t_r[11:4]);
wire tl_k_now  = tl_k_r || tl_kall_r || ((tl_k_st1 || tl_k_st2) && (tl_break_sim != 4'd1));
// the answer: T's line, and the one after it (in the same page)
assign bt_near = tl_near(spec_store_valid, st_pl, st_px, tl_t_r[11:4]);
wire tl_h0     = tl_q0[TL_W-1] && (tl_q0[147:128] == tl_t_r[31:12]) &&
                 ((tl_q0[TL_W-2] == tl_user) || (tl_break_sim == 4'd4));
wire tl_h1     = tl_q1[TL_W-1] && (tl_q1[147:128] == tl_t_r[31:12]) &&
                 ((tl_q1[TL_W-2] == tl_user) || (tl_break_sim == 4'd4));
// P2i Lab (dtx, the Fast core, 2026-12-20): the decoded instruction of a target may lie across two lines (decoder.sv, DECODED TARGETS):
// with such an entry (dtx_x) the target counts as kept only with both lines, and not when an entry ended in the clock of the read
// (dtx_kw): the line behind comes in a clock before the entry ends, below. +p2i_dtx_break=2 (simulation, a broken version for the
// checks): the second line is not looked at; 3: the clock of the end neither.
logic       dtx_off_sim = 1'b0;
logic [2:0] dtx_break_sim = 3'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dtx_off")) dtx_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_dtx_break=%d", dtx_break_sim)) dtx_break_sim = 3'd0;
// synthesis translate_on
wire tl_hit_t  = !tl_k_now && !tl_off_sim &&
                 ((dtx_x && (dtx_break_sim != 3'd2)) ? (tl_h0 && tl_h1 && (!dtx_kw || (dtx_break_sim == 3'd3))) : (tl_t_r[4] ? tl_h1 : tl_h0));
wire tl_hit_n  = tl_hit_t && (tl_t_r[4] ? tl_h0 : tl_h1) &&
                 ((tl_t_r[11:4] != 8'hFF) || (tl_break_sim == 4'd6));
wire tl_land   = spec_valid && !bt_v && !tl_kall_r && !tl_k_st1;
// the line requested or on its way (pf_linear_addr): a store that its read may have missed
wire tl_fp_hit = tl_kall_r || (tl_puser != tl_puser_r) ||
                 st_hits(tl_st1_v, tl_st1_l, tl_st1_x, pf_linear_addr[11:4]) ||
                 st_hits(tl_st2_v && tl_fq1_r, tl_st2_l, tl_st2_x, pf_linear_addr[11:4]);
wire tl_fp_now = (tl_fp_r || tl_fp_hit) && (tl_break_sim != 4'd3);
// The flush of the branch that owns the request: from the target lines, from its line landed
// before (spec_line) or arriving now; or its fetch, still on its way, is the fill after the flush.
wire tl_own          = (spec_owner && tl_seen_sim) || bt_v;
wire spec_line_match = tl_own && (tl_hit_t || tl_land);
wire spec_data_now   = tl_own && !bt_v && !tl_hit_t && !tl_land && spec_inflight && spec_mine &&
                       pf_ack_edge && !pf_refused && !tl_fp_now;                                       // (vidcode)
wire spec_adopt      = tl_own && !bt_v && !tl_hit_t && !tl_land && spec_inflight && spec_mine &&
                       !pf_ack_edge && !tl_fp_now;
wire fl_hit          = spec_line_match || spec_data_now;       // P2i Lab (flend): of a flush: the target's line is here
wire spec_flush_hit  = q_flush && fl_hit;
assign fl_two        = tl_own && tl_hit_n;
assign dtx_two       = fl_two;                  // P2i Lab (dtx)
// synthesis translate_off
// P2i Lab (tluser, timing only, 2026-12-17): the level comes from a register, a clock late (z486.sv: it came from CR0, EFLAGS and
// CS, in front of the kept lines' hit). It changes in a far transfer's microcode, and no branch that owns a request is there.
longint p2i_tlu_n = 0;
always @(posedge clk) if (reset_n && (tl_user !== tl_user_now)) begin
    p2i_tlu_n <= p2i_tlu_n + 1;
    if (q_flush && tl_own)
        $fatal(1, "P2I TLUSER MISMATCH: a branch's flush in the clock in which the level changes (%b, now %b)", tl_user, tl_user_now);
end
final $display("[prefetch] tluser coverage: changes of the level %0d", p2i_tlu_n);
// synthesis translate_on
// a target's fetch: in the clock of its request, else as soon as the port is free
// P2i Lab (flend): the request (known behind the stall and a taken branch) and the flush in one gate, behind what the rest makes of a new one and an old one
wire pf_sp_ok        = !pf_suspend && !pf_redirect_queued && !pf_drop_inflight;
`Z486_KEEP_NODE wire pf_sp_new = pf_sp_ok && !spec_nofetch && !tl_late_sim;
`Z486_KEEP_NODE wire pf_sp_old = pf_sp_ok && spec_pend && !tl_hit_t;
wire spec_launch     = !pf_inflight && !fl_a && (spec_req ? pf_sp_new : pf_sp_old);
// synthesis translate_off
wire tl_st_now = tl_near(spec_store_valid, st_pl, st_px, tl_t_r[11:4]);     // for z486.sv's check (d)
always @(posedge clk) if (reset_n) begin
    if (q_flush && tl_own && !bt_v && (tl_t_r !== pf_flush_addr))        // (brt1: a turn's target: z486.sv)
        $fatal(1, "P2I TLINE (a): the request's target %08x, the flush goes to %08x", tl_t_r, pf_flush_addr);
    if (tl_rd && ({tl_ra1, tl_ra0} !== {bt_h ? tl_s[11:5] : spec_linear[11:5], 7'(((bt_h ? tl_s : spec_linear[11:0]) + 12'd16) >> 5)}))
        $fatal(1, "P2I TLINE (b): read addresses %02x %02x for target %08x", tl_ra0, tl_ra1, spec_linear);
end
// synthesis translate_on
// The position that a flush puts every cursor on: the slot that bits 4:2 of the address name.
wire [2:0] flush_slot = tl_own ? tl_t_r[4:2] : pf_flush_addr[4:2];
wire [1:0] k1pj_boff  = tl_own ? tl_t_r[1:0] : pf_flush_addr[1:0];
wire [3:0] fl_pos     = {1'b0, flush_slot};
// P2i Lab (dtc): D2 takes the target's instruction decoded (a flush that seeds the queue from the target lines, dtc_sel):
// D1 goes on behind it, at T + its length, in T's line or on the first byte of the next one. The pop cursor stays at T.
// +p2i_dtc_break=4 (simulation, a broken version for the checks): D1 at T too.
logic [3:0] dtc_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dtc_break=%d", dtc_break_sim)) dtc_break_sim = 4'd0;
// synthesis translate_on
wire       fl_dtc     = tl_hit_t && dtc_sel && (dtc_break_sim != 4'd4);
wire [3:0] fl_hpos    = fl_dtc ? {tl_t_r[4] && dtc_end[4], tl_t_r[4] ^ dtc_end[4], dtc_end[3:2]}
                               : {1'b0, tl_t_r[4:2]};      // D1's place on a flush that seeds the queue
wire [1:0] fl_hboff   = fl_dtc ? dtc_end[1:0] : tl_t_r[1:0];
`Z486_KEEP_NODE wire [3:0] fl_dpos  = tl_own ? fl_hpos : {1'b0, pf_flush_addr[4:2]};      // D1's place on any flush (flend: kept)
`Z486_KEEP_NODE wire [1:0] fl_dboff = tl_own ? fl_hboff : pf_flush_addr[1:0];
assign     dtc_ra     = tl_s[11:3];
assign     dtc_rel    = !spec_cmp_ret;
assign     dtc_t      = tl_t_r[11:0];
assign     dtc_hit    = tl_own && tl_hit_t;
wire [3:0] fl_wptr    = fl_two ? {1'b1, tl_t_r[4], 2'b00} : {tl_t_r[4], !tl_t_r[4], 2'b00};
wire [27:0] tl_next_line = tl_t_r[31:4] + 28'd1 + {27'd0, fl_two};   // the first line not seeded
`else
// P2i Lab (study 7, fe7-spec3): spec_linear[31:4] == a without a carry chain after the late
// displacement d. With n = cs + el - 16a (registers only): T[31:4] == a <=> (T - 16a) mod 2^32 < 16,
// and (n + d)[31:4] == 0 <=> the carry out of n[3:0] + d[3:0] is n4 ^ d4 and, for j = 5..31,
// (n[j-1] | d[j-1]) == (n[j] ^ d[j]). 16-bit form: the same low test (j <= 15); then the carry
// out of bit 15 is cl = n15 | d15, and the high half is zero iff n0[31:16] == c - cl with
// n0 = cs + el[15:0] - 16a and c = the carry of el[15:0] + d[15:0]. RET: (cs + rsb)[31:4] == a.
function automatic logic spec_line_eq(input logic [27:0] a, input logic [31:0] cs,
                                      input logic [31:0] el, input logic [31:0] d,
                                      input logic c16, input logic [27:0] rlin,
                                      input logic d32, input logic ret);
    logic [31:0] n, n0;
    logic [4:0]  lo;
    logic        low, hi32, cl, hi16;
    begin
        n    = cs + el - {a, 4'b0000};
        n0   = cs + {16'h0000, el[15:0]} - {a, 4'b0000};
        lo   = {1'b0, n[3:0]} + {1'b0, d[3:0]};
        low  = (lo[4] == (n[4] ^ d[4]));
        for (int j = 5; j < 16; j++) low = low && ((n[j-1] | d[j-1]) == (n[j] ^ d[j]));
        hi32 = 1'b1;
        for (int j = 16; j < 32; j++) hi32 = hi32 && ((n[j-1] | d[j-1]) == (n[j] ^ d[j]));
        cl   = n[15] | d[15];
        hi16 = (cl == c16) ? (n0[31:16] == 16'h0000)
             : cl          ? (n0[31:16] == 16'hFFFF) : (n0[31:16] == 16'h0001);
        spec_line_eq = ret ? (rlin == a) : (low && (d32 ? hi32 : hi16));
    end
endfunction
wire [16:0] spec_cmp_zc   = {1'b0, spec_cmp_el[15:0]} + {1'b0, spec_cmp_disp[15:0]};
wire [31:0] spec_cmp_rlin = spec_cmp_cs + spec_cmp_rsb;   // registers only
`Z486_KEEP_NODE wire spec_addr_eq   = spec_line_eq(spec_addr, spec_cmp_cs, spec_cmp_el,
                                                   spec_cmp_disp, spec_cmp_zc[16],
                                                   spec_cmp_rlin[31:4], spec_cmp_d32, spec_cmp_ret);
`Z486_KEEP_NODE wire spec_b_addr_eq = spec_line_eq(spec_b_addr, spec_cmp_cs, spec_cmp_el,
                                                   spec_cmp_disp, spec_cmp_zc[16],
                                                   spec_cmp_rlin[31:4], spec_cmp_d32, spec_cmp_ret);

wire spec_match_now = spec_req && spec_valid && !spec_poison && !spec_inflight &&
                      spec_addr_eq;
// A request that hits the victim entry swaps it into the active buffer
// instead of fetching. Skip the swap in a cycle with any store or global
// kill, so a stale victim line can never become active.
wire spec_b_match = spec_req && !spec_match_now && spec_b_valid &&
                    !spec_inflight && !spec_pend &&
                    !spec_store_valid && !spec_global_kill &&
                    spec_b_addr_eq;
// A request for the line already in flight (an older branch's target in the
// same line) re-owns that fetch, as spec_match_now re-owns a buffered line.
wire spec_inflight_match = spec_req && spec_inflight && !spec_poison && !spec_pend &&
                           spec_addr_eq;
// P2i Lab: the active line moves to the victim this cycle (the miss branch of the request
// block below, with the same terms as its enables).
// synthesis translate_off
// P2i Lab: check of edit_b7_spec3 (study 7, fe7-spec3), "P2I SPECCMP MISMATCH": (a) at time 0,
// random and directed vectors against the plain compare; (b) every edge: the operand contract and
// the two nodes against the old compares on spec_linear. The vectors come from a private
// xorshift generator: $urandom here would move the simulator's random state, from which the
// bench draws its fuzzed interrupts (+fuzz_irq_period), and change their cycles.
function automatic logic [31:0] p2i_xs32(input logic [31:0] x);
    logic [31:0] y;
    begin
        y = x ^ (x << 13);
        y = y ^ (y >> 17);
        p2i_xs32 = y ^ (y << 5);
    end
endfunction
initial begin : p2i_speccmp_selftest
    logic [31:0] cs, el, d, rsb, s, t, rs;
    logic [27:0] a;
    logic [16:0] zc;
    logic [31:0] rl;
    logic        d32, ret;
    int          mode, k;
    rs = 32'h2486_D466;
    for (k = 0; k < 400000; k++) begin
        rs = p2i_xs32(rs); cs = rs;
        rs = p2i_xs32(rs); el = rs;
        rs = p2i_xs32(rs); d = rs;
        rs = p2i_xs32(rs); rsb = rs;
        rs = p2i_xs32(rs); d32 = rs[0]; ret = (rs[3:1] == 3'd0); mode = int'(rs[6:4]);
        rs = p2i_xs32(rs);
        if (mode == 1) el[31:16] = 16'h0000;
        if (mode == 2) el[15:0] = 16'hFFFF - {11'd0, rs[4:0]};
        if (mode == 3) d = {{24{d[7]}}, d[7:0]};
        if (mode == 4) begin el[15:0] = {11'd0, rs[4:0]}; d = -{26'd0, rs[10:5]}; end
        if (mode == 5) cs = 32'hFFFF_FFFF - {26'd0, rs[10:5]};
        if (mode == 6) cs[3:0] = 4'h0;
        s = el + d;
        t = cs + (ret ? rsb : (d32 ? s : {16'h0, s[15:0]}));
        rs = p2i_xs32(rs);
        case (rs[1:0])
            2'd0: a = rs[31:4];
            2'd1: a = t[31:4];
            2'd2: a = t[31:4] + 28'd1;
            default: a = t[31:4] ^ (28'd1 << (rs[31:27] % 28));
        endcase
        zc = {1'b0, el[15:0]} + {1'b0, d[15:0]};
        rl = cs + rsb;
        if (spec_line_eq(a, cs, el, d, zc[16], rl[31:4], d32, ret) !== (t[31:4] == a))
            $fatal(1, "P2I SPECCMP MISMATCH: self-test a %07h cs %08h el %08h d %08h rsb %08h d32 %b ret %b",
                   a, cs, el, d, rsb, d32, ret);
    end
end
always @(posedge clk) begin
    if (reset_n && !$isunknown({spec_cmp_cs, spec_cmp_el, spec_cmp_disp, spec_cmp_d32,
                                 spec_cmp_ret, spec_addr, spec_b_addr}) &&
        (!spec_cmp_ret || !$isunknown(spec_cmp_rsb))) begin
        if (spec_linear !== spec_cmp_cs + (spec_cmp_ret ? spec_cmp_rsb : spec_cmp_d32
                                           ? spec_cmp_el + spec_cmp_disp
                                           : {16'h0, 16'(spec_cmp_el + spec_cmp_disp)}))
            $fatal(1, "P2I SPECCMP MISMATCH: operands lin %08h cs %08h el %08h d %08h ret %b d32 %b",
                   spec_linear, spec_cmp_cs, spec_cmp_el, spec_cmp_disp, spec_cmp_ret, spec_cmp_d32);
        if ((spec_addr_eq !== (spec_addr == spec_linear[31:4])) ||
            (spec_b_addr_eq !== (spec_b_addr == spec_linear[31:4])))
            $fatal(1, "P2I SPECCMP MISMATCH: compare a %07h b %07h lin %08h eq %b %b",
                   spec_addr, spec_b_addr, spec_linear, spec_addr_eq, spec_b_addr_eq);
    end
end
// synthesis translate_on
wire spec_b_move = spec_req && !q_flush && !spec_match_now && !spec_inflight_match &&
                   !spec_b_match && spec_valid && !spec_poison && !spec_inflight;
wire spec_want   = (spec_req && !spec_match_now && !spec_b_match && !spec_inflight_match) ||
                   spec_pend;
wire spec_launch = spec_want && !pf_inflight && !q_flush && !pf_suspend &&
                   !pf_redirect_queued && !pf_drop_inflight;
wire spec_line_match   = spec_valid && !spec_poison && spec_owner;
wire spec_adopt        = spec_inflight && !spec_poison && !pf_ack_edge && spec_owner;
wire spec_data_now     = spec_inflight && !spec_poison && pf_ack_edge && !pf_refused &&                        // (vidcode)
                         spec_owner;
wire fl_hit            = spec_line_match || spec_data_now;     // P2i Lab (flend): of a flush: the target's line is here
wire spec_flush_hit    = q_flush && fl_hit;
// P2i Lab (fe8, pend-adopt): the flushing branch's own target request (spec_owner) is still
// waiting for the port (spec_pend: a sequential fetch held the port in the branch's issue cycle),
// so the fetch launched at this flush (pf_can_fetch_after_flush) reads that very line. Its fill
// also loads the buffer, as the fill of an adopted spec fetch does, and the branch's next pass (a
// loop) hits it: the taken back edge then costs the 486's 3 clocks instead of 5. Not with a store
// or a snoop in the flush cycle (the read could race it); a later one kills the adoption
// (spec_kill compares the new spec_addr).
wire spec_pend_adopt   = spec_pend && spec_owner && !spec_inflight && !spec_flush_hit &&
                         pf_can_fetch_after_flush && !spec_store_valid && !spec_global_kill;
// synthesis translate_off
// Ownership stands in for an address compare: prove it on every adopted flush.
always @(posedge clk)
    if (reset_n && q_flush && (spec_flush_hit || spec_adopt) &&
        ((spec_addr != pf_flush_addr[31:4]) || (spec_off != pf_flush_addr[3:0])))
        $fatal(1, "SPEC OWNER MISMATCH: line %07x off %x flush %08x",
               spec_addr, spec_off, pf_flush_addr);
always @(posedge clk)
    if (reset_n && spec_pend_adopt && (spec_pend_addr != pf_flush_addr))
        $fatal(1, "SPEC PEND MISMATCH: pending %08x flush %08x", spec_pend_addr, pf_flush_addr);
// synthesis translate_on
// K1PJ (US5293592): the byte where code begins after a jump, returned with
// the refilled line. The buffered target line supplies its latched offset.
wire [1:0] k1pj_boff = spec_flush_hit ? spec_off[1:0] : pf_flush_addr[1:0];
wire [1:0] flush_word = spec_flush_hit ? spec_off[3:2] : pf_flush_addr[3:2];
wire [3:0] fl_pos   = {2'b00, flush_word};
wire [3:0] fl_hpos  = {2'b00, spec_off[3:2]};
wire [1:0] fl_hboff = spec_off[1:0];
wire [3:0] fl_dpos  = fl_pos;            // P2i Lab (dtc): D1's place (the Fast core: not always the pop cursor's)
wire [1:0] fl_dboff = k1pj_boff;
wire [3:0] fl_wptr  = 4'd4;
`endif
// An unaligned seed starts from an empty queue; this delta moves every cursor
// onto the seed word's slot.
wire [3:0] seed_delta = {pf_wptr[3:2], pf_fetch_addr[3:2]} - pf_wptr;
`ifdef P2I_CORE_FAST
// P2i Lab (hitline, timing only, 2026-12-17): the line is read only by a flush that hits it without a kept one (spec_flush_hit,
// !tl_hit_t): it has landed before (tl_land: spec_valid set) or comes in now (spec_data_now: its request is still out, when
// spec_valid is 0: the landing sets the one as it clears the other, and a new request clears both). spec_data_now also holds
// what decides that the line may be taken (its fault, a store to it, the cache's hit): none of it has to stand in front of
// the queue, the window and the decode ROMs' addresses. Check "P2I HITLINE" (simulation). +p2i_winsh_break=3 (simulation
// only, a broken version for it): always the landed line.
logic [3:0] winsh_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_winsh_break=%d", winsh_break_sim)) winsh_break_sim = 4'd0;
// synthesis translate_on
wire [127:0] spec_hit_line = (spec_valid || (winsh_break_sim == 4'd3)) ? spec_line : pf_rdata;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && spec_flush_hit && !tl_hit_t && (spec_hit_line !== (spec_data_now ? pf_rdata : spec_line)))
        $fatal(1, "P2I HITLINE MISMATCH: line %h, before %h (valid %b land %b now %b)", spec_hit_line,
               spec_data_now ? pf_rdata : spec_line, spec_valid, tl_land, spec_data_now);
// synthesis translate_on
`else
logic [3:0] winsh_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_winsh_break=%d", winsh_break_sim)) winsh_break_sim = 4'd0;
// synthesis translate_on
wire [127:0] spec_hit_line = spec_data_now ? pf_rdata : spec_line;
`endif

function automatic [31:0] line_word(input [127:0] line, input [1:0] word);
    begin
        line_word = line[{word, 5'b0} +: 32];
    end
endfunction

// Next-state of the queue head, mirroring the update priority of the
// registered always_ff below: pop, then fill, then flush, then the
// unaligned-seed case at fetch launch.
wire fill_commit = good_ack && !q_flush;
wire seed_now = pf_can_fetch && !good_ack && q_empty &&
                (pf_fetch_addr[3:0] != 4'h0);
wire seed_nf  = pf_has_line_space && !pf_suspended && !pf_suspend && !pf_inflight && !halt_speculative && !halt_ind_xfer &&
                !good_ack && q_empty && (pf_fetch_addr[3:0] != 4'h0);         // P2i Lab (flend): seed_now, if no flush comes
// One pop per instruction: the advance amount is a REGISTERED value
// (skel.length from the decoder), up to 15 bytes + offset 3 -> 5 bits.
wire [5:0] byte_advance = {4'b0000, pf_byte_offset} + {1'b0, pop_len};
// D1 cursor advance: a prefix byte or the instruction rest at handoff.
wire [3:0] k1p_sum = {2'b00, k1p_boff} + k1p_adv;
wire [3:0] k1p_preread_sum = {2'b00, k1p_boff} + k1p_preread_adv;

logic [255:0] queue_nf;         // next queue without a flush: the fill only
logic [255:0] queue_fl;         // next queue on a flush that hits the buffered line
always_comb begin
    for (int k = 0; k < 8; k++) begin
        queue_nf[32*k +: 32] = prefetch_queue[k];
`ifdef P2I_CORE_FAST
        // P2i Lab (tline): each RAM feeds its half; a fetched line is put in both (T's one counts)
        queue_fl[32*k +: 32] = !tl_hit_t ? line_word(spec_hit_line, 2'(k))
                             : (k < 4)   ? line_word(tl_q0[127:0], 2'(k))
                                         : line_word(tl_q1[127:0], 2'(k));
`else
        queue_fl[32*k +: 32] = prefetch_queue[k];
`endif
    end
    if (good_ack)
        for (int j = 0; j < 4; j++)
            if (2'(j) >= pf_fetch_word_start)
                queue_nf[{pf_wptr[2], 2'(j), 5'b0} +: 32] = line_word(pf_rdata, 2'(j));
`ifndef P2I_CORE_FAST
    for (int j = 0; j < 4; j++)
        if (2'(j) >= spec_off[3:2])
            queue_fl[32*j +: 32] = line_word(spec_hit_line, 2'(j));
`endif
end

logic [3:0]  k1p_word_next;             // (k1cur: below the presel nodes)
logic [1:0]  k1p_boff_next;
logic [31:0] queue_next [7:0];

always_comb
    // The queue words come from the two next-queue views above: the fill
    // without a flush, the seeded target line on a flush that hits it.
    for (int k = 0; k < 8; k++)
        queue_next[k] = q_flush ? (spec_flush_hit ? queue_fl[32*k +: 32] : prefetch_queue[k])
                                : queue_nf[32*k +: 32];

// Queue slots are aligned to line words: line word j always lands in slot
// {half, j}. After a flush the pointers start at the target's word within the
// line, so a fill needs no per-slot word mux; a hit seeds the queue from the
// buffered target line (queue_fl), its placement selects from latched values.
// A seed finds an empty queue: both pointers go to the seed word's slot.
// P2i Lab (flend, timing only, both cores, 2026-12-23): THE FLUSH IN THE LAST GATE of the pointers, of D1's cursor (k1cur, below), of the addresses of the next line.
// It stood in front of the target's line hit (spec_flush_hit, 50 readers) and of the choice between a pop, a fill and a seed. What each of them takes with a
// flush and without one is made beside it (kept nodes), by terms that leave the flush out, and it chooses last. The code of a refused fetch is kept without
// asking for it: a flush clears pf_suspended, without which nobody reads the code. (A seed cannot happen any more, a fetch always starts at a line's first
// byte: checked; its terms stay as they were.) Checks "P2I FLEND", P2I K1CUR, P2I PFNEXT: the former expressions. +p2i_flend_break=N (simulation only, broken
// versions for it): 1, a flush whose line is here leaves the queue empty; 2, a line that comes does not move the write pointer; 3, the next line is the
// target's although that one is here; 4, a refused fetch's code is not kept; 5, a new target is not asked for.
logic [2:0] flend_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_flend_break=%d", flend_break_sim)) flend_break_sim = 3'd0;
// synthesis translate_on
wire [3:0] seed_ptr = {pf_wptr[3:2], pf_fetch_addr[3:2]};
`Z486_KEEP_NODE wire [3:0] rptr_nf = seed_nf ? seed_ptr : pop_now ? pf_rptr + byte_advance[5:2] : pf_rptr;
`Z486_KEEP_NODE wire [3:0] wptr_nf = seed_nf ? seed_ptr : (good_ack && (flend_break_sim != 3'd2)) ? pf_wptr + {1'b0, fetch_write_words} : pf_wptr;
`Z486_KEEP_NODE wire [1:0] boff_nf = seed_nf ? pf_fetch_addr[1:0] : pop_now ? byte_advance[1:0] : pf_byte_offset;
`Z486_KEEP_NODE wire [3:0] wptr_fl = (fl_hit && (flend_break_sim != 3'd1)) ? fl_wptr : fl_pos;
wire [3:0] rptr_next        = fl_p ? fl_pos    : rptr_nf;
wire [3:0] wptr_next        = fl_p ? wptr_fl   : wptr_nf;
wire [1:0] byte_offset_next = fl_p ? k1pj_boff : boff_nf;
`ifdef P2I_CORE_FAST
`Z486_KEEP_NODE wire [27:0] fl_line = (fl_hit && (flend_break_sim != 3'd3)) ? tl_next_line : bt_v ? tl_t_r[31:4] : pf_flush_addr[31:4];     // the line asked for next, at a flush
`endif
// synthesis translate_off
logic [3:0] p2i_fe_rptr, p2i_fe_wptr;
logic [1:0] p2i_fe_boff;
longint     p2i_fe_n [0:3] = '{default: 0};
logic       p2i_fe_al = 1'b0;        // the fetches have reached the start of a line: a bench may start the processor inside one (a reset starts it at FFFFFFF0h)
always @(posedge clk) p2i_fe_al <= reset_n && (p2i_fe_al || (pf_fetch_addr[3:0] === 4'd0));
always_comb begin
    p2i_fe_rptr = pf_rptr;
    p2i_fe_wptr = pf_wptr;
    p2i_fe_boff = pf_byte_offset;
    if (pop_now) begin
        p2i_fe_boff = byte_advance[1:0];
        p2i_fe_rptr = pf_rptr + byte_advance[5:2];
    end
    if (fill_commit)
        p2i_fe_wptr = pf_wptr + {1'b0, fetch_write_words};
    if (q_flush) begin
        p2i_fe_rptr = fl_pos;
        p2i_fe_wptr = spec_flush_hit ? fl_wptr : fl_pos;
        p2i_fe_boff = k1pj_boff;
    end
    if (seed_now) begin
        p2i_fe_rptr = pf_rptr + seed_delta;
        p2i_fe_wptr = pf_wptr + seed_delta;
        p2i_fe_boff = pf_fetch_addr[1:0];
    end
end
always @(posedge clk) if (reset_n) begin
    if ({rptr_next, wptr_next, byte_offset_next} !== {p2i_fe_rptr, p2i_fe_wptr, p2i_fe_boff})
        $fatal(1, "P2I FLEND MISMATCH: pointers next %0d.%0d %0d, before %0d.%0d %0d (flush %b line here %b, seed %b, line %b, pop %b)", rptr_next, byte_offset_next, wptr_next,
               p2i_fe_rptr, p2i_fe_boff, p2i_fe_wptr, q_flush, fl_hit, seed_now, good_ack, pop_now);
`ifdef P2I_CORE_FAST
    if (q_flush && (fl_line !== (spec_flush_hit ? tl_next_line : bt_v ? tl_t_r[31:4] : pf_flush_addr[31:4])))
        $fatal(1, "P2I FLEND MISMATCH: the line asked for next %07x0, the flush goes to %08x (line here %b, the one behind it %07x0)", fl_line, pf_flush_addr, fl_hit, tl_next_line);
`endif
    if (p2i_fe_al && (pf_fetch_addr[3:0] !== 4'd0))
        $fatal(1, "P2I FLEND MISMATCH: the next fetch starts inside a line: %08x", pf_fetch_addr);
    if (q_flush)                p2i_fe_n[0] <= p2i_fe_n[0] + 1;
    if (good_ack && pop_now)    p2i_fe_n[1] <= p2i_fe_n[1] + 1;
    if (q_flush && good_ack)    p2i_fe_n[2] <= p2i_fe_n[2] + 1;
    if (q_flush && pop_now)     p2i_fe_n[3] <= p2i_fe_n[3] + 1;
end
final $display("[prefetch] flend coverage: a line that comes beside a pop %0d; flushes %0d, beside a line that comes %0d, a pop %0d", p2i_fe_n[1], p2i_fe_n[0], p2i_fe_n[2], p2i_fe_n[3]);
// synthesis translate_on
// P2i Lab (pqen, space only, 2026-12-23): the queue's registers. Every bit chose among the word itself, the fetched line, the target line and
// (Fast core) the kept lines: two gates a bit. A word is written only when it takes a line, by an enable of its own, and then a bit chooses
// among the lines alone, in one gate, two bits in one ALM. What stands at a word that is not written does not matter. Check "P2I PQEN"
// (simulation): in every clock the word that the queue holds next is queue_next's, the former one. +p2i_pqen_break=N (simulation only,
// broken versions for it): 1, a fill writes the words in front of its first one too; 2, a flush that misses writes the queue;
// 3, a flush takes the line from the cache though the target line has landed.
logic [1:0] pqen_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pqen_break=%d", pqen_break_sim)) pqen_break_sim = 2'd0;
// synthesis translate_on
wire         pq_hit = spec_line_match || spec_data_now || (pqen_break_sim == 2'd2);     // of a flush: the target's line is here
`ifdef P2I_CORE_FAST
// ...it is a kept one; or has landed before (hitline). P2i Lab (flown): with the flush in the same gate, one for each half of the queue
wire         pq_lnd = (spec_valid || (winsh_break_sim == 4'd3)) && (pqen_break_sim != 2'd3);
// P2i Lab (pqown, timing only, 2026-12-24): the synthesis took fl_a for these four, a gate and 1.6 ns in front of 128 readers each, and the branch's
// decision came by way of the issue's gates. The decision has a gate of its own for this unit (branch_redirect_pf, hardwired_control.sv), and here the
// line's own "hit" goes into the flush's terms first (kept, so that this is no fl_a any more): the decision and the stall are in the last gate. Check
// "P2I FLOWN", as before: each is the flush and its hit, in every clock; "P2I PQOWN": the decision is branch_redirect_ns. +p2i_pqown_break=N (simulation
// only, broken versions for them): 1, a branch that flushed before does it again, for the kept lines; 2, the same for a landed one; 3, the decision's copy
// does not ask whether the word runs (hardwired_control.sv).
logic [1:0] pqown_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pqown_break=%d", pqown_break_sim)) pqown_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire pqh_st = tl_hit_t && fl_st;
`Z486_KEEP_NODE wire pqh_wd = tl_hit_t && fl_wd;
`Z486_KEEP_NODE wire pqh_br = tl_hit_t && (!fl_brd || (pqown_break_sim == 2'd1));
`Z486_KEEP_NODE wire pqd_st = pq_lnd && fl_st;
`Z486_KEEP_NODE wire pqd_wd = pq_lnd && fl_wd;
`Z486_KEEP_NODE wire pqd_br = pq_lnd && (!fl_brd || (pqown_break_sim == 2'd2));
wire pq_stall = fl_stall && (flown_break_sim != 2'd1);
`Z486_KEEP_NODE wire pq_tl0 = pqh_st || (!pq_stall && (pqh_wd || (pqh_br && fl_br)));
`Z486_KEEP_NODE wire pq_tl1 = pqh_st || (!pq_stall && (pqh_wd || (pqh_br && fl_br)));
`Z486_KEEP_NODE wire pq_ln0 = pqd_st || (!pq_stall && (pqd_wd || (pqd_br && fl_br)));
`Z486_KEEP_NODE wire pq_ln1 = pqd_st || (!pq_stall && (pqd_wd || (pqd_br && fl_br)));
// synthesis translate_off
always @(posedge clk)
    if (reset_n && ({pq_tl0, pq_tl1, pq_ln0, pq_ln1} !== {{2{q_flush && tl_hit_t}}, {2{q_flush && pq_lnd}}}))
        $fatal(1, "P2I FLOWN MISMATCH: the queue takes a kept line %b %b, a landed one %b %b, flush %b hit %b landed %b", pq_tl0, pq_tl1, pq_ln0, pq_ln1, q_flush,
               tl_hit_t, pq_lnd);
longint p2i_pqo_n [0:4] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (pqh_st)                                                    p2i_pqo_n[0] <= p2i_pqo_n[0] + 1;
    if (!pqh_st && !pq_stall && pqh_wd)                            p2i_pqo_n[1] <= p2i_pqo_n[1] + 1;
    if (!pqh_st && !pq_stall && !pqh_wd && pqh_br && fl_br)        p2i_pqo_n[2] <= p2i_pqo_n[2] + 1;
    if (!pqd_st && !pq_stall && !pqd_wd && pqd_br && fl_br)        p2i_pqo_n[3] <= p2i_pqo_n[3] + 1;
    if ((tl_hit_t || pq_lnd) && !fl_stall && fl_br && fl_brd)      p2i_pqo_n[4] <= p2i_pqo_n[4] + 1;
end
final $display("[prefetch] pqown coverage: flushes into a kept line that wait for nothing %0d, by a word %0d, by a branch %0d; into a landed one by a branch %0d; branches that flushed before %0d",
               p2i_pqo_n[0], p2i_pqo_n[1], p2i_pqo_n[2], p2i_pqo_n[3], p2i_pqo_n[4]);
// synthesis translate_on
`else
wire         pq_ln0 = fl_q && !spec_data_now && (pqen_break_sim != 2'd3);
wire         pq_ln1 = pq_ln0;
`endif
logic [7:0]  pq_en;
logic [31:0] pq_d [7:0];
always_comb
    for (int k = 0; k < 8; k++) begin
`ifdef P2I_CORE_FAST
        pq_en[k] = fl_q ? pq_hit
`else
        pq_en[k] = fl_q ? (pq_hit && (k < 4) && (2'(k) >= spec_off[3:2]))
`endif
                           : (good_ack && (pf_wptr[2] == (k >= 4)) && ((2'(k) >= pf_fetch_word_start) || (pqen_break_sim == 2'd1)));
        pq_d[k]  =
`ifdef P2I_CORE_FAST
                   ((k < 4) ? pq_tl0 : pq_tl1) ? ((k < 4) ? line_word(tl_q0[127:0], 2'(k)) : line_word(tl_q1[127:0], 2'(k))) :
`endif
                   ((k < 4) ? pq_ln0 : pq_ln1) ? line_word(spec_line, 2'(k)) : line_word(pf_rdata, 2'(k));
    end
always_ff @(posedge clk)
    for (int k = 0; k < 8; k++)
        if (pq_en[k]) prefetch_queue[k] <= pq_d[k];
// synthesis translate_off
longint p2i_pqen_n[3];
initial for (int k = 0; k < 3; k++) p2i_pqen_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    for (int k = 0; k < 8; k++)
        if ((pq_en[k] ? pq_d[k] : prefetch_queue[k]) !== queue_next[k])
            $fatal(1, "P2I PQEN MISMATCH: word %0d of the queue next %08x, before %08x (enable %b, flush %b hit %b, ack %b)", k,
                   pq_en[k] ? pq_d[k] : prefetch_queue[k], queue_next[k], pq_en[k], q_flush, pq_hit, good_ack);
    if (fill_commit) p2i_pqen_n[0] <= p2i_pqen_n[0] + 1;
    if (spec_flush_hit) p2i_pqen_n[1] <= p2i_pqen_n[1] + 1;
    if (spec_flush_hit && !spec_data_now) p2i_pqen_n[2] <= p2i_pqen_n[2] + 1;
end
final $display("[z486] pqen coverage: fills %0d, flushes whose line was here %0d, of them kept or landed before %0d", p2i_pqen_n[0], p2i_pqen_n[1],
               p2i_pqen_n[2]);
// synthesis translate_on

// synthesis translate_off
reg PF_CUR = 1'b0;
initial if ($test$plusargs("pf_cur")) PF_CUR = 1'b1;
always @(posedge clk) begin
    if (PF_CUR && (pop_now || (k1p_adv != 4'd0) || q_flush || fill_commit))
        $display("%0t PFCUR pop=%b len=%0d adv=%0d flush=%b fill=%b | rptr=%0d.%0d wptr=%0d d1=%0d.%0d cnt=%0d d1av=%0d litoff=%0d litav=%0d",
                 $time, pop_now, pop_len, k1p_adv, q_flush, fill_commit,
                 pf_rptr, pf_byte_offset, pf_wptr, k1p_word, k1p_boff,
                 pf_byte_count, k1q_avail, k2p_off, k2q_avail);
    if (reset_n && pop_now && ({1'b0, pf_byte_count} < {2'b00, pop_len}))
        $fatal(1, "PF: pop_now for %0d bytes with only %0d buffered (rptr=%0d.%0d wptr=%0d d1=%0d.%0d flush=%b)",
               pop_len, pf_byte_count, pf_rptr, pf_byte_offset, pf_wptr,
               k1p_word, k1p_boff, q_flush);
end
// synthesis translate_on

// synthesis translate_off
reg PF_EVT = 1'b0;
initial if ($test$plusargs("pf_evt")) PF_EVT = 1'b1;
always @(posedge clk) if (PF_EVT) begin
`ifdef P2I_CORE_FAST
    if (q_flush)
        $display("%0t PF flush addr=%08x own=%b tl=%b two=%b land=%b now=%b adopt=%b specinfl=%b pfinfl=%b ack=%b",
                 $time, pf_flush_addr, spec_owner, tl_hit_t, fl_two, tl_land, spec_data_now, spec_adopt,
                 spec_inflight, pf_inflight, pf_ack_edge);
`else
    if (q_flush)
        $display("%0t PF flush addr=%08x hit=%b adopt=%b padopt=%b datanow=%b specv=%b specinfl=%b pfinfl=%b ack=%b off=%h",
                 $time, pf_flush_addr, spec_flush_hit, spec_adopt, spec_pend_adopt, spec_data_now,
                 spec_valid, spec_inflight, pf_inflight, pf_ack_edge, spec_off);
`endif
    if (fill_commit)
        $display("%0t PF fill wptr=%h ws=%h data0=%08x (fetch=%08x)",
                 $time, pf_wptr, pf_fetch_word_start, pf_rdata[31:0], pf_fetch_addr);
`ifdef P2I_CORE_FAST
    if (spec_req || tl_rd)
        $display("%0t PF specreq lin=%08x req=%b nofetch=%b", $time, spec_linear, spec_req, spec_nofetch);
    if (spec_launch)
        $display("%0t PF speclaunch tgt=%08x", $time, spec_req ? spec_linear : tl_t_r);
    if (pf_ack_edge)
        $display("%0t PF ack drop=%b fault=%b specinfl=%b mine=%b poison=%b data0=%08x",
                 $time, pf_drop_inflight, pf_fault, spec_inflight, spec_mine, tl_fp_now, pf_rdata[31:0]);
`else
    if (spec_req)
        $display("%0t PF specreq lin=%08x match=%b (specaddr=%07x0 v=%b)",
                 $time, spec_linear, spec_match_now, spec_addr, spec_valid);
    if (spec_launch)
        $display("%0t PF speclaunch tgt=%08x", $time,
                 (spec_req && !q_flush) ? spec_linear : spec_pend_addr);
    if (pf_ack_edge)
        $display("%0t PF ack drop=%b fault=%b specinfl=%b adopted=%b data0=%08x",
                 $time, pf_drop_inflight, pf_fault, spec_inflight, spec_adopted_r, pf_rdata[31:0]);
`endif
end
// synthesis translate_on

// If D2 backpressure blocks a structural handoff, the D1 cursor holds. Build
// that hold window without the late k1p_adv/i_issue cursor adder; the already
// required preread window below supplies the advancing case. The late control
// path therefore ends at one 64-bit select instead of traversing an add and
// byte aligner.
//
// q_flush is decided late (a taken Jcc's forwarded flags), so the D1 windows
// are formed for both outcomes and q_flush picks one last. Without a flush the
// queue takes only the fill; with one it is the buffered target line seeded
// at the latched spec_off. A flush that misses the buffered line empties the
// queue, so its window is unused until the refill rewrites it, and the flush
// view need not follow pf_flush_addr there.
function automatic [63:0] d1_window(input logic [255:0] q,   // queue, slot k at [32k +: 32]
                                    input logic [3:0] word,
                                    input logic [1:0] boff);
    logic [31:0] cur, nxt, nd2;
    begin
        cur = q[{ptr_idx(word), 5'b0} +: 32];
        nxt = q[{ptr_idx(word + 4'd1), 5'b0} +: 32];
        nd2 = q[{ptr_idx(word + 4'd2), 5'b0} +: 32];
        d1_window = boff == 2'd0 ? {nxt, cur} :
                    boff == 2'd1 ? {nd2[7:0], nxt, cur[31:8]} :
                    boff == 2'd2 ? {nd2[15:0], nxt, cur[31:16]} :
                                   {nd2[23:0], nxt, cur[31:24]};
    end
endfunction


wire [63:0] k1q_hold_next  = d1_window(queue_nf, k1p_word, k1p_boff);
`ifdef P2I_CORE_FAST
// P2i Lab (flkeep, timing only, 2026-12-20): kept. The flush is known late (a taken branch on forwarded flags, the stall); the fitter
// put it into the choice between the kept lines' window and the fetched line's, four gates in front of the window's register.
`Z486_KEEP_NODE wire [63:0] k1q_flush_next;     // P2i Lab (flwin): below
`else
// P2i Lab (flw4, space only, the 486 core, 2026-12-23): the window starts at the target's word, the first one that the line writes: none of the words
// in front of it, which stay the queue's (queue_fl), is ever in it. So its first four words are the line's, without a choice a word.
// Check "P2I FLW4" (simulation): the former window, in every clock. +p2i_flw4_break=1 (simulation only, a broken version for it): the words
// behind the line are the queue's first ones.
logic flw4_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_flw4_break")) flw4_break_sim = 1'b1;
// synthesis translate_on
wire [63:0] k1q_flush_next = d1_window({flw4_break_sim ? pq_flat[127:0] : pq_flat[255:128], spec_hit_line}, fl_hpos, fl_hboff);
// synthesis translate_off
wire [63:0] p2i_flw4_old = d1_window(queue_fl, fl_hpos, fl_hboff);
always @(posedge clk)
    if (reset_n && (k1q_flush_next !== p2i_flw4_old))
        $fatal(1, "P2I FLW4 MISMATCH: window %h, before %h (at %0d.%0d)", k1q_flush_next, p2i_flw4_old, fl_hpos, fl_hboff);
// synthesis translate_on
`endif

// Run the entry-table cursor from structural decode alone. If the real D1
// cursor is held by D2, the decoder keeps the prior table output; therefore
// this address never needs issue, VIPT, paging, or execution readiness.
// P2i Lab (timing study 8, presel): the position for each case of the advance, the decoder's
// decisions selecting last. k1p_preread_adv = one ? 1 : hand ? hadv : 0, so with sum =
// {2'b00, k1p_boff} + adv the old position is one ? sum1 : hand ? sumh : (k1p_word, k1p_boff),
// since a zero advance gives sum = k1p_boff <= 3. A seed (seed_now) needs an empty queue
// (pf_wptr == pf_rptr), where d1_avail is 0 for every cursor: no prefix or 0F byte is consumed
// (k1q_avail >= 1) and no structure is ready (k1q_avail >= struct_len, 1 or 2), so the advance
// is 0 and the seed position is k1p_word + seed_delta. Check PRESEL below (the old adder form).
// P2i Lab (pfxh, the Fast core, 2026-12-31): A PREFIX BYTE THAT COSTS NO CLOCK. A 66h byte or the 0Fh in front of an opcode took D1 a clock of its own: 4 to 5 % of
// Windows 95's clocks, up to 3 % of DOOM's. A small table remembers behind which steps such a byte came. The step then takes that byte too: the cursor goes
// one byte further, and D1's prefix state is what the byte would have made of it. The table's word is a register (pfh_r) at the clock's beginning, so nothing new
// stands in the loop from D1's length to its next window: the queue is turned by one byte IN FRONT of the window's selects (pq_sh), the cursor gets its
// increment behind them (win_cur). The table may say anything: the byte is compared in the same clock (pfh_hit), into a register. Was it another one, D1
// stands still for one clock, the byte is given back, and the window is read again. The line that comes in this very clock is not turned: if the window needs it, D1
// stands still for a clock too. Only with nine bytes in view (pfh_go), so that the byte is one of them for every instruction of up to seven bytes.
// The table is read with the place of D1's step TWO steps earlier (or with the target, in the clock of a taken branch), and written when such a byte took its own
// clock. D2, EIP and the instruction's length know nothing of it. Switches (simulation only): +p2i_pfxh_off; +p2i_pfxh_rnd, hints by chance (no program may
// see it); broken versions +p2i_pfxh_break=N: 1, the byte is not compared; 2, the line that comes is taken for turned; 3, a wrong byte's prefix state stays;
// 4, a 66h byte taken so does not count in the instruction's length; 5, the cursor is not set back.
wire [1:0] pfh_dh = pf_wptr[3:2] - k1p_word[3:2];                                          // the halves that end behind D1's
`Z486_KEEP_NODE wire pfh_go = pfh_r && !pfh_blk_r && ((pfh_dh == 2'd2) || ((pfh_dh == 2'd1) && !k1p_word[1]));
assign k1q_pfh   = pfh_go;
assign k1q_pfh66 = pfh66_r;
assign k1q_blk   = pfh_blk_r;
assign k1q_pfu   = pfh_bad_r;
logic [2:0] pfxh_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pfxh_break=%d", pfxh_break_sim)) pfxh_break_sim = 3'd0;
// D1's next place by the decoder's advance (for the checks): a byte more with a hint, one back behind a wrong one
wire [5:0] p2i_pfh_sum  = {k1p_word, k1p_boff} + {2'b00, k1p_adv} + {5'd0, pfh_go && (k1p_adv != 4'd0)} - {5'd0, pfh_bad_r};
wire [5:0] p2i_pfh_psum = {k1p_word, k1p_boff} + {2'b00, k1p_preread_adv} + {5'd0, pfh_go && (k1p_preread_adv != 4'd0)} - {5'd0, pfh_bad_r};
// synthesis translate_on
wire       pfh_back = pfh_bad_r && (pfxh_break_sim != 3'd5);
wire [5:0] pre_e    = {k1p_word, k1p_boff} + {{5{pfh_back}}, !pfh_blk_r || pfh_back};     // the next place; while D1 stands still its own one, or the one before
wire [3:0] pre_sum1  = {2'b00, pre_e[1:0]};
// P2i Lab (advsum, timing only, 2026-12-17): the handoff's position as one sum of three terms: the cursor (word and byte) and
// the two lengths that k1p_pre_hadv adds. +p2i_advsum_break (simulation only, a broken version for the check PRESEL): the
// ModR/M side's length without its upper bit.
logic advsum_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_advsum_break")) advsum_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (possum, timing only, 2026-12-17): the three terms are added by gates: both lengths come late (two tables behind the D1
// window) and are three bits wide, so one gate leaves a sum and a carry per place (ps_s, ps_t), a second one what each bit of the
// position becomes; the cursor's upper bits only wait for one carry, next to the select of the three cases. Two carry chains stood
// there, one behind the other. Check: PRESEL. +p2i_possum_break=N (simulation only, broken versions for it): 1, no carry into the
// position's word; 2, the two lengths' carry out of their third bit is lost.
logic [1:0] possum_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_possum_break=%d", possum_break_sim)) possum_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (len2g, decoder.sv): the two lengths in the parts that the tables give; they come together in the gates that add them
wire [2:0] ps_ha = {|k1p_lp[8:6], k1p_lp[0] ? !k1p_lp[3] : (|k1p_lp[5:3]), !(|k1p_lp[2:1])};
wire [2:0] ps_hb = {k1p_lp[11] && !advsum_break_sim, k1p_lp[10:9]} & {3{k1p_lp[0] || k1p_lp[12]}};
wire [2:0] ps_pc = {k1p_word[0], k1p_boff};
`Z486_KEEP_NODE wire [2:0] ps_s  = ps_pc ^ ps_ha ^ ps_hb;
`Z486_KEEP_NODE wire [2:0] ps_t  = (ps_pc & ps_ha) | (ps_pc & ps_hb) | (ps_ha & ps_hb);
wire       ps_t2 = ps_t[2] && (possum_break_sim != 2'd2);
wire       ps_k2 = ps_s[1] && ps_t[0];                                                    // into the third bit
wire       ps_k3 = ((ps_s[2] && ps_t[1]) || ((ps_s[2] || ps_t[1]) && ps_k2)) && (possum_break_sim != 2'd1);
`Z486_KEEP_NODE wire ps_p2 = ps_s[2] ^ ps_t[1] ^ ps_k2;
`Z486_KEEP_NODE wire ps_x3 = ps_t2 ^ ps_k3;                                                // the fourth bit changes
`Z486_KEEP_NODE wire ps_x4 = (ps_t2 && ps_k3) || (k1p_word[1] && (ps_t2 || ps_k3));        // the fifth
wire [5:0] pre_ph    = {k1p_word[3] ^ (k1p_word[2] && ps_x4), k1p_word[2] ^ ps_x4, k1p_word[1] ^ ps_x3, ps_p2, ps_s[1] ^ ps_t[0], ps_s[0]};
wire [3:0] pre_word1 = pre_e[5:2];
wire [3:0] pre_wordh = pre_ph[5:2];
wire [3:0] pre_words = k1p_word + seed_delta;
// P2i Lab (timing study 8, posdup): two kept copies of the position's final select: the main
// one for the 64-bit windows, a private one (rom_pre_*) for the ROM-byte selects of grpsrc (q0,
// q1, r0, r1 and the fill tests), so that the main copy's large net is not on their path. Both
// kept, so that Quartus does not fold one into the other. Check POSDUP below.
// P2i Lab (acklast, timing only, 2026-12-17): a line's arrival (good_ack: the instruction cache's hit) chooses last in D1's
// window. It stood in front of the window's position (seed_now), of each byte's source and of the two selects behind it.
//  - The position that a seed gives is the cursor's only: the queue is empty then, and stays so until the line comes, so that
//    nothing reads the window (d1_avail is 0): the windows and the ROMs' addresses take the position without it (win_pre_*,
//    rom_pre_*).
//  - The window is made with the line (k1q_iss_a, k1q_hld_a) and without it (k1q_iss_n, k1q_hld_n); the arrival and the issue
//    choose among the four in one LUT a bit.
// Checks "P2I ACKLAST" (a seed finds an empty queue and nothing handed over), GRPSRC, M8 and K1QEQ as before.
// +p2i_acklast_break=N (simulation only, broken versions for them): 1, a line that comes with an issue is not seen;
// 2, a held window takes the line's bytes only.
// P2i Lab (d1stay, timing only, both cores, 2026-12-24): THE PLACES DO NOT ASK WHETHER D1 GOES ON. "Its instruction is complete" (the count of the bytes in view
// against the two tables' answer) chose between D1's place and the next one for the window, for the line's bytes and for the decode ROMs' addresses.
//  - The window at the next place (win_pre) is taken only when D1 goes on (k1w_on); when it waits, for bytes or for D2, the window at its own place
//    (k1w_hold) is, with the bytes of a line that comes. Bits 7:4 of byte 1 (njcc's guess) are the queue's there, as before, if that byte is not in view.
//  - The ROMs. With two bytes in view or more, D1 goes on or its two words are the ones it has: held (the decoder's pick). With one, the queue's port
//    (rom_pre) reads its own place again, for the byte behind it that a line may bring; if D1 goes on, the bytes come from a line only, port A2, at the
//    next place (ln_p). With none, both bytes come from a line only: A2 at D1's place.
//  - The next place is one byte on for a prefix or 0F byte, else behind the instruction, whether they are in view or not: the tables alone say it.
// How many are in view, none, or one or none, comes from the pointers' upper bits: the words left in the queue end with a half (K1NA). Checks "P2I D1STAY"
// (simulation): these two against k1q_avail; the bytes at the port that is picked are the next window's (ROMLN); K1CUR, K1QEQ, D1 WINDOW, ENTDUP, as before.
// +p2i_d1stay_break=N (simulation only, broken versions for them): 1, port A with one byte in view reads the next place; 2, port A2 with none does; 3, a waiting
// D1 takes the window of the next place; 4, bits 7:4 of byte 1 stay as they are; 5 to 7, see decoder.sv.
logic [2:0] d1stay_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_d1stay_break=%d", d1stay_break_sim)) d1stay_break_sim = 3'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire k1_none = (k1p_word[3:2] == pf_wptr[3:2]);
wire                 k1_end  = (k1p_word[1:0] == 2'd3) && (k1p_boff == 2'd3);              // D1 stands at the last byte of a half
`Z486_KEEP_NODE wire k1_few  = (k1p_word[3:2] == pf_wptr[3:2]) || (k1_end && ((k1p_word[3:2] + 2'd1) == pf_wptr[3:2]));
assign k1q_none = k1_none;
assign k1q_few  = k1_few;
wire   k1w_on   = k1p_pre_one || k1p_pre_hand || pfh_blk_r || (d1stay_break_sim == 3'd3);               // D1 goes on, if D2 takes what it hands over
wire   k1_own   = k1_few && !pfh_blk_r && (d1stay_break_sim != 3'd1);
`Z486_KEEP_NODE wire [3:0] win_pre_word = k1p_one_raw ? pre_word1 : pre_wordh;
`Z486_KEEP_NODE wire [1:0] win_pre_boff = k1p_one_raw ? pre_sum1[1:0] : pre_ph[1:0];
`Z486_KEEP_NODE wire [3:0] lnw_p        = k1p_one_raw ? {pre_word1[1:0], pre_sum1[1:0]} : pre_ph[3:0];    // the same once more, for the line's bytes 2 to 7
`Z486_KEEP_NODE wire [4:0] rom_e        = k1_own ? {k1p_word[2:0], k1p_boff} : {pre_word1[2:0], pre_sum1[1:0]};      // (registers)
`Z486_KEEP_NODE wire [2:0] rom_pre_word = (k1_own || k1p_one_raw) ? rom_e[4:2] : pre_wordh[2:0];
`Z486_KEEP_NODE wire [1:0] rom_pre_boff = (k1_own || k1p_one_raw) ? rom_e[1:0] : pre_ph[1:0];
// (for the checks: the place as it was)
wire       pfh_on   = k1p_pre_one || k1p_pre_hand || pfh_blk_r;                             // (pfxh: a byte further with a hint)
wire [5:0] pfh_ref  = ((k1p_pre_one || pfh_blk_r) ? {pre_word1, pre_sum1[1:0]} : {pre_wordh, pre_ph[1:0]}) + {5'd0, pfh_go};
wire [3:0] k1p_preread_word = seed_now ? pre_words          : pfh_on ? pfh_ref[5:2] : k1p_word;
wire [1:0] k1p_preread_boff = seed_now ? pf_fetch_addr[1:0] : pfh_on ? pfh_ref[1:0] : k1p_boff;
logic [1:0] acklast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_acklast_break=%d", acklast_break_sim)) acklast_break_sim = 2'd0;
always @(posedge clk)
    if (reset_n && seed_now && ((k1q_av != 6'd0) || pfh_blk_r || k1p_pre_one || k1p_pre_hand || (k1p_hold_req !== 1'b0)))
        $fatal(1, "P2I ACKLAST MISMATCH: a seed with %0d bytes in view (one %b hand %b hold %b)",
               k1q_avail, k1p_pre_one, k1p_pre_hand, k1p_hold_req);
// synthesis translate_on
// P2i Lab (k1cur, 2026-12-06): the D1 cursor's next position (k1p_word, k1p_boff) with the D1
// window's K1QEQ select. It added k1p_adv to the cursor, and k1p_adv carries i_issue through
// d1_handoff (pb_load): the slim build zj-s1's -5.861 ns paths ran from the fast read's valid
// through the D-cache's VIPT resolve, the issue, pb_load and the two cursor adders into k1p_word.
// Without a flush the cursor moves to the preread position (k1p_preread_word / k1p_preread_boff,
// the presel nodes, a seed included) unless D2 holds the handoff (k1p_hold_req && !i_issue,
// where k1p_adv is 0, see K1QEQ) and the cursor stays; a flush puts it on the flush word and
// byte (a seed needs !q_flush). (flend: the flush, the issue and the held handoff choose in one gate
// among three kept places.) Check "P2I K1CUR" (simulation, below): in every clock the position
// equals the old adder form. +p2i_k1cur_break=1 / 2 (simulation only, broken versions the check
// stops): a held handoff takes the preread position / a flush without issue is ignored.
logic [3:0] k1cur_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_k1cur_break=%d", k1cur_break_sim)) k1cur_break_sim = 4'd0;
// synthesis translate_on
wire k1cur_hold = k1p_hold_req && (k1cur_break_sim != 4'd1);
wire k1cur_fl   = fl_p && ((k1cur_break_sim != 4'd2) || i_issue);
wire [5:0] win_cur = {win_pre_word, win_pre_boff} + {5'd0, pfh_go};                       // (pfxh) the cursor's place: behind the byte taken too
`Z486_KEEP_NODE wire [3:0] k1p_word_nf = seed_nf ? pre_words          : k1w_on ? win_cur[5:2] : k1p_word;        // (flend) k1p_preread_word, if no flush comes (d1stay)
`Z486_KEEP_NODE wire [1:0] k1p_boff_nf = seed_nf ? pf_fetch_addr[1:0] : k1w_on ? win_cur[1:0] : k1p_boff;
assign k1p_word_next = k1cur_fl ? fl_dpos  : (i_issue || !k1cur_hold) ? k1p_word_nf : k1p_word;
assign k1p_boff_next = k1cur_fl ? fl_dboff : (i_issue || !k1cur_hold) ? k1p_boff_nf : k1p_boff;
// synthesis translate_off
logic [3:0] p2i_k1cur_word_old;
logic [1:0] p2i_k1cur_boff_old;
always_comb begin
    p2i_k1cur_word_old = p2i_pfh_sum[5:2];                // (pfxh)
    p2i_k1cur_boff_old = p2i_pfh_sum[1:0];
    if (q_flush) begin
        p2i_k1cur_word_old = fl_dpos;
        p2i_k1cur_boff_old = fl_dboff;
    end
    if (seed_now) begin
        p2i_k1cur_word_old = p2i_k1cur_word_old + seed_delta;
        p2i_k1cur_boff_old = pf_fetch_addr[1:0];
    end
end
integer p2i_k1cur_held = 0;
integer p2i_k1cur_flnoiss = 0;
always @(posedge clk) begin
    if (reset_n && (^{k1p_word, k1p_boff, k1p_adv, q_flush, seed_now, k1p_hold_req, i_issue} !== 1'bx) &&
        ({k1p_word_next, k1p_boff_next} !== {p2i_k1cur_word_old, p2i_k1cur_boff_old}))
        $fatal(1, "P2I K1CUR: position %0d.%0d, old adder form %0d.%0d (flush %b seed %b hold %b issue %b adv %0d)",
               k1p_word_next, k1p_boff_next, p2i_k1cur_word_old, p2i_k1cur_boff_old, q_flush, seed_now,
               k1p_hold_req, i_issue, k1p_adv);
    if (reset_n && k1p_hold_req && !i_issue && !q_flush) p2i_k1cur_held <= p2i_k1cur_held + 1;
    if (reset_n && q_flush && !i_issue) p2i_k1cur_flnoiss <= p2i_k1cur_flnoiss + 1;
end
final $display("[prefetch] k1cur coverage: held handoffs %0d, flushes without issue %0d",
               p2i_k1cur_held, p2i_k1cur_flnoiss);
// synthesis translate_on
// synthesis translate_off
// P2i Lab: POSDUP check (posdup), every clock edge out of reset: the two copies are equal. (d1stay: with two bytes in view; with fewer the ROMs' is D1's own place)
always @(posedge clk)
    if (reset_n && (^{win_pre_word, win_pre_boff} !== 1'bx) &&
        (({rom_pre_word, rom_pre_boff} !== (k1_own ? {k1p_word[2:0], k1p_boff} : {win_pre_word[2:0], win_pre_boff})) || (lnw_p !== {win_pre_word[1:0], win_pre_boff})))
        $fatal(1, "P2I POSDUP MISMATCH: rom %0d.%0d line %h main %0d.%0d (seed %b one %b hand %b few %b)",
               rom_pre_word, rom_pre_boff, lnw_p, win_pre_word, win_pre_boff, seed_now,
               k1p_pre_one, k1p_pre_hand, k1_few);
// P2I D1STAY: how many bytes are in view, by the pointers' upper bits; and how D1 waits
longint p2i_d1s_n [0:5] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ({k1_none, k1_few} !== {k1q_av == 6'd0, k1q_av <= 6'd1})
        $fatal(1, "P2I D1STAY MISMATCH: no byte in view %b, one or none %b; there are %0d (D1 at %0d.%0d, the queue from %0d to %0d)", k1_none, k1_few, k1q_avail, k1p_word, k1p_boff,
               pf_rptr, pf_wptr);
    if (k1p_pre_one && !k1p_one_raw)
        $fatal(1, "P2I D1STAY MISMATCH: a prefix or 0F byte is taken, and its place is not the next one (window %h, %0d bytes in view)", k1q, k1q_avail);
    if (k1p_pre_hand && k1p_one_raw)
        $fatal(1, "P2I D1STAY MISMATCH: an instruction is handed over, and its first byte counts as a prefix (window %h, %0d bytes in view)", k1q, k1q_avail);
    if (!q_flush && !k1w_on) begin
        if (k1_none && good_ack)            p2i_d1s_n[0] <= p2i_d1s_n[0] + 1;
        if (!k1_none && k1_few && good_ack) p2i_d1s_n[1] <= p2i_d1s_n[1] + 1;
        if (!k1_few && good_ack)            p2i_d1s_n[2] <= p2i_d1s_n[2] + 1;
        if (!k1_few && !good_ack)           p2i_d1s_n[3] <= p2i_d1s_n[3] + 1;
    end
    if (!q_flush && k1w_go0 && k1_few && good_ack)                      p2i_d1s_n[4] <= p2i_d1s_n[4] + 1;
    if (!q_flush && k1p_hold_req && !i_issue && k1_few && good_ack)     p2i_d1s_n[5] <= p2i_d1s_n[5] + 1;
end
final $display("[prefetch] d1stay coverage: lines that came to a waiting D1 with no byte in view %0d, with one %0d, with more %0d (it waited %0d more clocks then), to one that went on from its last byte %0d, that D2 held there %0d",
               p2i_d1s_n[0], p2i_d1s_n[1], p2i_d1s_n[2], p2i_d1s_n[3], p2i_d1s_n[4], p2i_d1s_n[5]);
// synthesis translate_on
// synthesis translate_off
// P2i Lab: PRESEL check (presel), every clock edge out of reset: the decoder's three cases must
// give k1p_preread_adv, a seed must have a zero advance, and the position must be the old adder
// form's. Combinational identities on the current signals.
logic [3:0] p2i_preread_word_old;
logic [1:0] p2i_preread_boff_old;
always_comb begin
    p2i_preread_word_old = p2i_pfh_psum[5:2];             // (pfxh)
    p2i_preread_boff_old = p2i_pfh_psum[1:0];
    if (seed_now) begin
        p2i_preread_word_old = p2i_preread_word_old + seed_delta;
        p2i_preread_boff_old = pf_fetch_addr[1:0];
    end
end
always @(posedge clk)
    if (reset_n && (^{k1p_word, k1p_boff, k1p_preread_adv, k1p_pre_one, k1p_pre_hand,
                      k1p_pre_hadv, seed_now, seed_delta, pf_fetch_addr[1:0]} !== 1'bx)) begin
        if (k1p_preread_adv !== (k1p_pre_one ? 4'd1 : k1p_pre_hand ? k1p_pre_hadv : 4'd0))
            $fatal(1, "P2I PRESEL MISMATCH: decoder cases adv %0d one %b hand %b hadv %0d",
                   k1p_preread_adv, k1p_pre_one, k1p_pre_hand, k1p_pre_hadv);
        if (seed_now && (k1p_preread_adv != 4'd0))
            $fatal(1, "P2I PRESEL MISMATCH: seed with advance %0d", k1p_preread_adv);
        if ({k1p_preread_word, k1p_preread_boff} !== {p2i_preread_word_old, p2i_preread_boff_old})
            $fatal(1, "P2I PRESEL MISMATCH: position %0d.%0d old %0d.%0d (one %b hand %b hadv %0d seed %b)",
                   k1p_preread_word, k1p_preread_boff, p2i_preread_word_old,
                   p2i_preread_boff_old, k1p_pre_one, k1p_pre_hand, k1p_pre_hadv, seed_now);
    end
// synthesis translate_on

// P2i Lab (timing study 8, grpsrc): bytes 0-1 of the no-flush preread window by source. Byte k
// of d1_window(queue_nf, w, b) is queue_nf's byte at position p + k (p = {w[2:0], b}, mod 32),
// and by queue_nf's definition above that byte is this cycle's fill byte pf_rdata[8 (p+k)[3:0]
// +: 8] when the fill writes its slot (good_ack, (p+k)[4] == pf_wptr[2], (p+k)[3:2] >=
// pf_fetch_word_start), else the registered prefetch_queue byte. The fill line thus reaches
// bytes 0-1 through a 16:1 select instead of queue_nf and the 32:1 window, and the decoder's
// group ROM reads the two sources of byte 0 at two addresses (decoder.sv, group_rom_fill_r).
// Bytes 2-7 keep the window over queue_nf. The check GRPSRC (below) compares bytes 0-1 and the
// ModR/M bits with the old window on every edge.
// P2i Lab (winsh, timing and area, 2026-12-17): the bytes by rows and columns. Byte k of a window at p used to be a 32:1 select of
// its own at p + k, so that an adder stood behind the position, which comes late (the instruction's length), and no byte shared
// anything with its neighbours. Row a holds the fifteen bytes from 8a on (mod 32): a 4:1 select at p[4:3], common to the eight
// bytes; byte k is the row's byte p[2:0] + k, an 8:1 select at p[2:0] with k in the wiring. The same for the fill's line: rows of
// eleven bytes from 4a on (mod 16) at p[3:2], columns at p[1:0]. And "the fill writes the byte's slot" is made for the window's
// three words (fill_slot: six signals each), p[1:0] then names the word of byte k. The checks GRPSRC, M8 and D1 WINDOW below hold
// every byte to the old windows. +p2i_winsh_break=N (simulation only, broken versions for them): 1, the last row does not wrap;
// 2, byte 1's fill test is always the first word's.
function automatic logic [119:0] q_rows(input logic [255:0] q, input logic [1:0] a, input logic brk);
    q_rows = a[1] ? (a[0] ? {brk ? q[255:200] : q[55:0], q[255:192]} : q[247:128])
                  : (a[0] ? q[183:64] : q[119:0]);
endfunction
function automatic logic [87:0] l_rows(input logic [127:0] l, input logic [1:0] a);
    l_rows = a[1] ? (a[0] ? {l[55:0], l[127:96]} : {l[23:0], l[127:64]})
                  : (a[0] ? l[119:32] : l[87:0]);
endfunction
function automatic logic fill_slot(input logic [2:0] w, input logic half, input logic [1:0] start);
    fill_slot = (w[2] == half) && (w[1:0] >= start);
endfunction
// P2i Lab (colst, space only, both cores, 2026-12-23): the columns in two gates: nine bytes from byte 2a of the row on, a 4:1 select at p[2:1]
// common to the window's bytes; byte k is then the one at p[0] + k, two bytes apart in the last gate, which has room for another choice. Each
// byte was an 8:1 select of its own, three gates that shared nothing with their neighbours. The same bytes at every place: the checks of the
// windows below (GRPSRC, K1QEQ, D1 WINDOW, FLWIN). +p2i_colst_break=1 (simulation only, a broken version for them): the last column is the third.
logic colst_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_colst_break")) colst_break_sim = 1'b1;
// synthesis translate_on
function automatic logic [71:0] q_cols(input logic [119:0] r, input logic [1:0] a, input logic brk);
    q_cols = a[1] ? ((a[0] && !brk) ? r[119:48] : r[103:32]) : (a[0] ? r[87:16] : r[71:0]);
endfunction
// P2i Lab (k1na, timing and space, both cores, 2026-12-23): THE LINE'S ARRIVAL DOES NOT CHOOSE IN D1'S WINDOW. The queue takes a line only when four
// words or fewer are left (nl_room; the 486 core asks for one only then), into the half that pf_wptr[2] names; the words that are left stand in
// the other half. So with that room (k1w_room) a byte whose place is in the line's half is the line's when the line comes, and in nobody's view
// (k1q_avail) when it does not: it is taken from the line, by registers, and the decoder's ROM word with it (k1q_pre_b0_f, k1q_pre_ack). The window
// was made with the line and without it for both outcomes of the issue, four windows, with the cache's hit in the last gate. The decoder reads bits
// 7:4 of byte 1 before they are in view (njcc's guess): these four take the line's only when it comes (k1x_*). Checks D1 WINDOW, D1 EARLY WINDOW, K1QEQ, M8: the
// former window, in every byte in view and in these bits; K1VIEW (at the registers, below): nobody asks the other bytes. +p2i_k1na_break=N
// (simulation only, broken versions for them): 1, the room is not looked at; 2, byte 2 does not go over the end of a half; 3 and 4, see K1VIEW.
// +p2i_k1na_junk (simulation only): pseudo-random bits on the line in every clock in which none comes; no program may see that.
`Z486_KEEP reg [63:0] k1q_r;
logic [63:0]  k1v_x = 64'd0;                                        // 0; in simulation the check K1VIEW drives it
assign k1q = k1q_r ^ k1v_x;                                         // the decoder's; this unit reads k1q_r
(* preserve, dont_merge *) reg [18:0] k1q_lr;                       // P2i Lab (len2g): its bits 18:0 once more, with a last gate of their own (k1q_ln)
assign k1q_len = k1q_lr ^ k1v_x[18:0];
logic [2:0]   k1na_break_sim = 3'd0;
logic [127:0] k1na_junk = 128'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_k1na_break=%d", k1na_break_sim)) k1na_break_sim = 3'd0;
initial if ($test$plusargs("p2i_k1na_junk")) k1na_junk = {64'h2545_F491_4F6C_DD1D, 64'hD1B5_4A32_D192_ED03};
function automatic logic [63:0] k1v_step(input logic [63:0] s);     // the next pseudo-random bits (xorshift; 0 stays 0)
    logic [63:0] a;
    a = s ^ (s << 13);
    a = a ^ (a >> 7);
    k1v_step = a ^ (a << 17);
endfunction
always @(posedge clk) k1na_junk <= {k1v_step(k1na_junk[127:64]), k1v_step(k1na_junk[63:0])};
// synthesis translate_on
wire         k1w_room = (pf_word_count <= 4'd4) || (k1na_break_sim == 3'd1);
wire         k1w_g1   = k1w_room && pf_wptr[2];                     // the line's half is the upper one
wire         k1w_g0   = k1w_room && !pf_wptr[2];                    //   the lower one
wire [127:0] k1w_line = pf_rdata ^ (k1na_junk & {128{!pf_ack_edge}});
// which bytes of the window at p stand in the line's half: byte k goes over the end of p's half when p[3:0] + k >= 16
function automatic logic [7:0] k1w_sel(input logic [4:0] p, input logic g1, input logic g0, input logic brk);
    logic [7:0] c;
    c = {p[3:0] >= 4'd9, p[3:0] >= 4'd10, p[3:0] >= 4'd11, p[3:0] >= 4'd12, p[3:0] >= 4'd13, (p[3:0] >= 4'd14) && !brk, p[3:0] == 4'd15, 1'b0};
    for (int k = 0; k < 8; k++) k1w_sel[k] = (p[4] ^ c[k]) ? g1 : g0;
endfunction
wire [4:0] pre_p0 = {rom_pre_word, rom_pre_boff};   // P2i Lab (posdup): the private copy
`ifdef P2I_CORE_FAST
`Z486_KEEP_NODE wire [255:0] pq_sh = pfh_go ? {pq_flat[7:0], pq_flat[255:8]} : pq_flat;    // P2i Lab (pfxh): one byte further
`else
wire [255:0] pq_sh = pq_flat;
`endif
wire [119:0] pre_ra_w = q_rows(pq_sh, pre_p0[4:3], winsh_break_sim == 4'd1);
`Z486_KEEP_NODE wire [71:0] pre_ra = pre_ra_w[71:0];     // bytes 0-8 of the row: what bytes 0 and 1 may need
wire [71:0] pre_ca_w = q_cols({48'd0, pre_ra}, pre_p0[2:1], colst_break_sim);
`Z486_KEEP_NODE wire [23:0] pre_ca = pre_ca_w[23:0];     // (colst)
wire [15:0] pre_b10_q = pre_p0[0] ? pre_ca[23:8] : pre_ca[15:0];
`Z486_KEEP_NODE wire [7:0] pre_b0_q = pre_b10_q[7:0];
wire [7:0] pre_b1_q = pre_b10_q[15:8];
// P2i Lab (romln, timing only, both cores, 2026-12-23): THE DECODE ROMS' WORD OF A LINE THAT COMES, FROM THE LINE ALONE. Port A2 (decoder.sv) read byte 0 and byte 1
// of the queue or of the line: the cache's hit passed the line's row, its column and that choice on its way to the ROMs, and the next instruction's place
// (known behind three tables) all of them too. Now A2 takes both bytes out of the line: in each word at the place's lower bits, known first, then among the
// words; a byte 1 that comes with the line behind the queue's last byte goes to port A, from the line's first place (ln_last). And a line that comes
// for a taken branch goes through A2 as well, no more through port B, behind the kept lines: no line is both the queue's and a target's (rot1), so A2
// stands at the target while a target's line is on its way. Check "P2I ROMLN" (simulation): the port picked reads the next window's bytes, those in view.
// +p2i_romln_break=N (simulation only, broken versions for it): 1, port A does not take the line's byte; 2, A2 does not go to the target; 3, a flush
// takes port B always; 4, see decoder.sv.
logic [2:0] romln_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_romln_break=%d", romln_break_sim)) romln_break_sim = 3'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
assign k1q_pre_tgt = spec_inflight;
assign k1q_pre_fl  = !tl_hit_t && !spec_valid && (romln_break_sim != 3'd3);
wire [3:0] ln_c = (spec_inflight && (romln_break_sim != 3'd2)) ? tl_t_r[3:0] : {k1p_word[1:0], k1p_boff};
`else
assign k1q_pre_tgt = 1'b0;
assign k1q_pre_fl  = 1'b0;
wire [3:0] ln_c = {k1p_word[1:0], k1p_boff};
`endif
`Z486_KEEP_NODE wire ln_at = k1q_pre_tgt || (k1_none && !pfh_blk_r && (d1stay_break_sim != 3'd2));          // (d1stay) at the target, or at D1's own place: no byte is in view
`Z486_KEEP_NODE wire [3:0] ln_e = ln_at ? ln_c : {pre_word1[1:0], pre_sum1[1:0]};             // (registers)
`Z486_KEEP_NODE wire [3:0] ln_p = (ln_at || k1p_one_raw) ? ln_e : pre_ph[3:0];                // where byte 0 stands in the line
`Z486_KEEP_NODE wire [1:0] ln_q = (ln_at || k1p_one_raw) ? ln_e[1:0] : pre_ph[1:0];           // (its lower bits again, for byte 1)
function automatic logic [31:0] l_bytes(input logic [127:0] l, input logic [1:0] b);       // byte b of each word
    for (int w = 0; w < 4; w++)
        l_bytes[8*w +: 8] = b[1] ? (b[0] ? l[32*w + 24 +: 8] : l[32*w + 16 +: 8]) : (b[0] ? l[32*w + 8 +: 8] : l[32*w +: 8]);
endfunction
`Z486_KEEP_NODE wire [31:0] ln_c0 = l_bytes(k1w_line, ln_p[1:0]);
wire [31:0] ln_c1_w = l_bytes({k1w_line[7:0], k1w_line[127:8]}, ln_q);                     // the byte behind it
`Z486_KEEP_NODE wire [19:0] ln_c1 = {ln_c1_w[31:27], ln_c1_w[23:19], ln_c1_w[15:11], ln_c1_w[7:3]};       // (lnown) its bits 7:3 are what the rows need
`Z486_KEEP_NODE wire [7:0] pre_b0_r = ln_p[3] ? (ln_p[2] ? ln_c0[31:24] : ln_c0[23:16]) : (ln_p[2] ? ln_c0[15:8] : ln_c0[7:0]);
wire [7:0] pre_b1_r = {ln_p[3] ? (ln_p[2] ? ln_c1[19:15] : ln_c1[14:10]) : (ln_p[2] ? ln_c1[9:5] : ln_c1[4:0]),
                       ln_p[3] ? (ln_p[2] ? ln_c1_w[26:24] : ln_c1_w[18:16]) : (ln_p[2] ? ln_c1_w[10:8] : ln_c1_w[2:0])};     // (bits 2:0 for the checks only)
`Z486_KEEP_NODE wire ln_last = k1w_room && (&pre_p0[3:0]) && (romln_break_sim != 3'd1);    // byte 1 is the line's first, if it comes
wire [7:0] pre_b1_n = ln_last ? k1w_line[7:0] : pre_b1_q;
assign k1q_pre_lo_n = {pre_b1_n[5:3], (pre_b1_n[7:6] != 2'b11)};
assign k1q_pre_lo_r = {pre_b1_r[5:3], (pre_b1_r[7:6] != 2'b11)};
wire pre_fa0  = fill_slot(win_pre_word[2:0], pf_wptr[2], pf_fetch_word_start);             // (d1stay: at the next place)
wire pre_fa1  = fill_slot(win_pre_word[2:0] + 3'd1, pf_wptr[2], pf_fetch_word_start);
wire pre_b1_s = ((win_pre_boff == 2'd3) && (winsh_break_sim != 4'd2)) ? pre_fa1 : pre_fa0;    // (acklast) byte 1's slot
wire pre_b0_f = good_ack && pre_fa0;
wire pre_b1_f = good_ack && pre_b1_s;
wire [63:0] k1q_preread_win = d1_window(queue_nf, k1p_preread_word, k1p_preread_boff);
// P2i Lab (M7, 2026-12-04): bytes 2-7 by source too, as bytes 0-1 above: byte k is the fill byte
// pf_rdata[8 (p+k)[3:0] +: 8] when the fill writes its slot, else the registered queue byte. The
// I-cache hit (good_ack) then reaches k1q_r, and k1q_early's bytes 2-7, through the last select
// only, instead of through queue_nf and the 32:1 window (the worst CPU paths of most seeds:
// dcache req_addr_r -> I-cache store-patch conflict -> lookup_read_hit_now -> good_ack ->
// queue_nf -> window -> k1q_r). The position is the main copy (k1p_preread_*), which drives the
// 64-bit windows already; the window over queue_nf (k1q_preread_win) is left to the check GRPSRC,
// which now compares all eight bytes on every edge. +p2i_m7_break=K (K = 2..7, simulation only):
// byte K without its fill test, a broken version for the check.
reg [2:0] m7_break_sim = 3'd0;
// synthesis translate_off
integer m7_pa;
initial if ($value$plusargs("p2i_m7_break=%d", m7_pa)) m7_break_sim = m7_pa[2:0];
// synthesis translate_on
wire [4:0] pre_pm = {win_pre_word[2:0], win_pre_boff};      // (acklast)
// P2i Lab (winsh): by rows and columns, as bytes 0 and 1 above
wire [119:0] pre_rm_w = q_rows(pq_sh, pre_pm[4:3], winsh_break_sim == 4'd1);
// P2i Lab (lnown, timing only, both cores, 2026-12-24): PORT A2'S GATES ARE ITS OWN. The line's bytes 0 and 1 for the window at the next place were those of the
// decode ROMs' port A2: gates between the line and the ROMs, held beside the queue by the window's readers. The window takes them as its bytes 2 to 7 now,
// from the line's rows at the next place. Checks GRPSRC (the whole window, whenever D1 goes on), K1QEQ, D1 WINDOW, as before. +p2i_lnown_break=1 (simulation
// only, a broken version for them): these two bytes do not look at the place's lowest bit.
logic lnown_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_lnown_break=1")) lnown_break_sim = 1'b1;
// synthesis translate_on
wire [87:0]  pre_lm_w = l_rows(k1w_line, lnw_p[3:2]);              // (d1stay)
`Z486_KEEP_NODE wire [103:0] pre_rm = pre_rm_w[119:16];  // bytes 2-14 of the row
`Z486_KEEP_NODE wire [87:0]  pre_lm = pre_lm_w;          // bytes 0-10 (lnown)
wire [1:0]  pre_lb   = {lnw_p[1], lnw_p[0] && !lnown_break_sim};
wire [15:0] pre_lo_r = pre_lb[1] ? (pre_lb[0] ? pre_lm[39:24] : pre_lm[31:16]) : (pre_lb[0] ? pre_lm[23:8] : pre_lm[15:0]);
wire [71:0] pre_cm_w = q_cols({pre_rm, 16'd0}, pre_pm[2:1], colst_break_sim);
`Z486_KEEP_NODE wire [55:0] pre_cm = pre_cm_w[71:16];    // (colst)
wire [47:0] pre_hi_q = pre_pm[0] ? pre_cm[55:8] : pre_cm[47:0];
wire [47:0] pre_hi_r = lnw_p[1] ? (lnw_p[0] ? pre_lm[87:40] : pre_lm[79:32]) : (lnw_p[0] ? pre_lm[71:24] : pre_lm[63:16]);
wire pre_fm0 = fill_slot(win_pre_word[2:0], pf_wptr[2], pf_fetch_word_start);
wire pre_fm1 = fill_slot(win_pre_word[2:0] + 3'd1, pf_wptr[2], pf_fetch_word_start);
wire pre_fm2 = fill_slot(win_pre_word[2:0] + 3'd2, pf_wptr[2], pf_fetch_word_start);
wire [7:2] pre_fm = {(win_pre_boff == 2'd0) ? pre_fm1 : pre_fm2,    // byte 7
                     win_pre_boff[1]        ? pre_fm2 : pre_fm1,
                     (win_pre_boff == 2'd3) ? pre_fm2 : pre_fm1,
                     pre_fm1,
                     (win_pre_boff == 2'd0) ? pre_fm0 : pre_fm1,
                     win_pre_boff[1]        ? pre_fm1 : pre_fm0};   // byte 2
wire [47:0] pre_hi_a;                                               // (acklast) with the line
genvar gk;
generate for (gk = 2; gk < 8; gk++) begin : g_pre_hi
    wire bf = pre_fm[gk];                                           // (k1na: m7_break stands in k1w_f)
    assign pre_hi_a[8*(gk-2) +: 8] = bf ? pre_hi_r[8*(gk-2) +: 8] : pre_hi_q[8*(gk-2) +: 8];
end endgenerate
wire [63:0] k1q_pre_n = {pre_hi_q, pre_b1_q, pre_b0_q};             // P2i Lab (acklast): without the line, and with it
wire [63:0] k1q_pre_a = {pre_hi_a, pre_b1_s ? pre_lo_r[15:8] : pre_b1_q, pre_fa0 ? pre_lo_r[7:0] : pre_b0_q};      // (lnown)
wire [63:0] k1q_preread_nf = good_ack ? k1q_pre_a : k1q_pre_n;
assign k1q_pre_b0_q = pre_b0_q;
assign k1q_pre_b0_r = pre_b0_r;
assign k1q_pre_b0_f = k1w_room && pre_fa0;                          // (k1na: it was pre_b0_f)
// P2i Lab (rot1, space only, the Fast core, 2026-12-23): ONE ROTATOR FOR THE LINE THAT COMES, IN TWO PLACES. An instruction that D2 makes wait takes the
// line's bytes at D1's place (the hold window, below), a taken branch takes them at its target (the flush window). A line is never both:
// good_ack takes no target's line (spec_inflight), a flush takes nothing else. So the rotator stands at the target while a target's line is on
// its way. A line that lands before its branch takes it leaves its window in spec_win, beside spec_line; a second rotator cut it out of
// spec_line at the flush. The target stands still from the request to the flush ("P2I TLINE (a)"). Check "P2I FLWIN": the former window, in every
// flush that takes a line. +p2i_rot1_break=N (simulation only, broken versions for it): 1, the rotator stays at D1's place; 2, a line that lands
// does not load spec_win.
logic [1:0] rot1_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_rot1_break=%d", rot1_break_sim)) rot1_break_sim = 2'd0;
// synthesis translate_on
wire [4:0] hld_p = {k1p_word[2:0], k1p_boff};
`ifdef P2I_CORE_FAST
reg [63:0] spec_win;                                                // spec_line's window at the target
wire [3:0] rot_p = (spec_inflight && (rot1_break_sim != 2'd1)) ? tl_t_r[3:0] : hld_p[3:0];
`else
wire [3:0] rot_p = hld_p[3:0];
`endif
wire [87:0] hld_l_w = l_rows(k1w_line, rot_p[3:2]);                 // (winsh)
`Z486_KEEP_NODE wire [87:0] hld_l = hld_l_w;
wire [63:0] hld_r = hld_l[{rot_p[1:0], 3'b000} +: 64];

// (k1na, romln: bytes 0 and 1 are those that the ROMs' words are picked by; for the decoder's checks only)
// (d1stay: without a flush the former window at the former place; the bytes of the ports themselves are in the check ROMLN)
assign k1q_early = q_flush ? {k1q_flush_next[63:16], k1q_pre_fl ? {pre_b1_r, pre_b0_r} : k1q_early_fl} : k1q_preread_win;
// P2i Lab: the flush view before the q_flush select, for the decoder's group ROM port B
// (opcode and ModR/M bytes only).
`ifdef P2I_CORE_FAST
// P2i Lab (flsel, timing only, 2026-12-17): the same two bytes, taken from the kept lines (at the target, or behind the
// instruction that comes decoded) and from the fetched line (at the target) apart, the kept lines' hit choosing last. The hit
// compares the tag that comes out of the RAM, and the stores of the last two clocks, with the target: it stood in front of the
// queue's view, the window and the ROMs' addresses. Checks D1 WINDOW, "P2I FLWIN" (simulation, below); +p2i_flsel_break (simulation only, a broken
// version for it): the kept lines always at the target.
logic flsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_flsel_break")) flsel_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire [4:0] flk_p = ((&dtc_sel_p) && (dtc_break_sim != 4'd4) && !flsel_break_sim) ? {tl_t_r[4] ^ dtc_end[4], dtc_end[3:0]} : tl_t_r[4:0];
// P2i Lab (flwin, timing only, 2026-12-17): D1's eight bytes after the flush in the same way: the window from the kept lines, the
// one from the fetched line (in both halves of the queue: it goes round in the line), the hit in the last choice. It chose the
// queue's 256 bits, in front of the window. Check "P2I FLWIN"; +p2i_flwin_break (simulation only, a broken version for it): the
// kept lines' window does not go round from the second line to the first.
logic flwin_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_flwin_break")) flwin_break_sim = 1'b1;
// synthesis translate_on
wire [119:0] flk_w  = q_rows({tl_q1[127:0], tl_q0[127:0]}, flk_p[4:3], flwin_break_sim);
`Z486_KEEP_NODE wire [71:0] flk_c = q_cols(flk_w, flk_p[2:1], colst_break_sim);                      // (colst)
// (rot1) one gate a bit for the four: the kept lines' byte at an even place or at an odd one, the landed line's, the one of the line that comes
`Z486_KEEP_NODE wire fl_s0 = tl_hit_t ? flk_p[0] : (spec_valid || (winsh_break_sim == 4'd3));
assign k1q_flush_next = tl_hit_t ? (fl_s0 ? flk_c[71:8] : flk_c[63:0]) : (fl_s0 ? spec_win : hld_r);
// synthesis translate_off
wire [63:0] p2i_flw_old = d1_window(queue_fl, fl_hpos, fl_hboff);
longint p2i_flw_n = 0, p2i_flw_w = 0, p2i_flw_l = 0, p2i_flw_c = 0;
always @(posedge clk) if (reset_n) begin
    if (q_flush && spec_flush_hit && (k1q_flush_next !== p2i_flw_old))      // (rot1: nobody reads it in another clock)
        $fatal(1, "P2I FLWIN MISMATCH: window %h, before %h (hit %b decoded %b target %08x end %0d, landed %b)",
               k1q_flush_next, p2i_flw_old, tl_hit_t, dtc_sel, tl_t_r, dtc_end, spec_valid);
    if (q_flush && spec_flush_hit && !tl_hit_t) begin
        if (spec_valid) p2i_flw_l <= p2i_flw_l + 1;
        else            p2i_flw_c <= p2i_flw_c + 1;
    end
    if (q_flush && spec_flush_hit && tl_hit_t) begin
        p2i_flw_n <= p2i_flw_n + 1;
        if (flk_p > 5'd24) p2i_flw_w <= p2i_flw_w + 1;
    end
end
final $display("[prefetch] flwin coverage: flushes from the kept lines %0d, windows that go round %0d, from a landed line %0d, from the line that comes %0d",
               p2i_flw_n, p2i_flw_w, p2i_flw_l, p2i_flw_c);
// synthesis translate_on
assign k1q_early_fl = tl_hit_t ? (flk_p[0] ? flk_c[23:8] : flk_c[15:0]) : spec_win[15:0];      // (romln: the line that comes: k1q_pre_fl)
`else
assign k1q_early_fl = k1q_flush_next[15:0];                         // (rot1: no gate of its own behind the rows any more)
`endif
// P2i Lab (rombyt, timing only, both cores, 2026-12-24): THE FIRST-LEVEL DECODE ROMS HAVE THEIR ADDRESS FROM GATES OF THEIR OWN. Each byte went to eight memories
// of the first level, all over their columns, and to the gates of the second level's rows: one gate between the two, 1.4 to 2.4 ns away from both. Now that
// gate is there twice, for each of the three ports: for the memories, and for the rows and D1's window. Check "P2I ROMBYT" (simulation), in every clock.
// +p2i_rombyt_break=N (simulation only, broken versions for it): 1, the queue's does not look at the place's lowest bit; 2, the line's not at its highest; 3,
// the flush's does not ask whether the target's line is a kept one.
logic [1:0] rombyt_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_rombyt_break=%d", rombyt_break_sim)) rombyt_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [7:0] rom_b0_q = (pre_p0[0] && (rombyt_break_sim != 2'd1)) ? pre_ca[15:8] : pre_ca[7:0];
`Z486_KEEP_NODE wire [7:0] rom_b0_r = (ln_p[3] && (rombyt_break_sim != 2'd2)) ? (ln_p[2] ? ln_c0[31:24] : ln_c0[23:16]) : (ln_p[2] ? ln_c0[15:8] : ln_c0[7:0]);
`ifdef P2I_CORE_FAST
`Z486_KEEP_NODE wire [7:0] rom_b0_fl = (tl_hit_t && (rombyt_break_sim != 2'd3)) ? (flk_p[0] ? flk_c[15:8] : flk_c[7:0]) : spec_win[7:0];
`else
wire [7:0] rom_b0_fl = k1q_flush_next[7:0];
`endif
assign k1q_rom_q  = rom_b0_q;
assign k1q_rom_r  = rom_b0_r;
assign k1q_rom_fl = rom_b0_fl;
// synthesis translate_off
longint p2i_rby_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ({rom_b0_q, rom_b0_r, rom_b0_fl} !== {pre_b0_q, pre_b0_r, k1q_early_fl[7:0]})
        $fatal(1, "P2I ROMBYT MISMATCH: the first-level ROMs' bytes %02x %02x %02x, the second level's %02x %02x %02x", rom_b0_q, rom_b0_r, rom_b0_fl, pre_b0_q, pre_b0_r,
               k1q_early_fl[7:0]);
    if (good_ack) p2i_rby_n[0] <= p2i_rby_n[0] + 1;
    if (q_flush)  p2i_rby_n[1] <= p2i_rby_n[1] + 1;
end
final $display("[prefetch] rombyt coverage: clocks with a line %0d, with a flush %0d", p2i_rby_n[0], p2i_rby_n[1]);
// synthesis translate_on

// P2i Lab (M8, 2026-12-06): the hold window by source. Byte k of the hold window d1_window(queue_nf,
// k1p_word, k1p_boff) is queue_nf's byte at position p + k (p = {k1p_word[2:0], k1p_boff}, mod 32):
// this cycle's fill byte pf_rdata[8 (p+k)[3:0] +: 8] when the fill writes its slot (good_ack,
// (p+k)[4] == pf_wptr[2], (p+k)[3:2] >= pf_fetch_word_start), else the registered prefetch_queue
// byte, and that byte is k1q's byte k whenever k1p_hold_req is set: k1q_r was loaded with the
// window at this same position over this same queue. The D1 WINDOW check below holds k1q_next to
// that window on every edge but a flush that misses the buffered line; such a flush leaves an
// empty queue, where k1q_avail is 0, so that no structure is ready (struct_len is 1 or 2) and
// k1p_hold_req is 0 on the next edge; after reset the pointers are 0 and the queue empty too. So
// the hold window is k1q with the fill bytes put in: the 32:1 window over queue_nf goes (a 16:1
// select of the fill line per byte instead, from registered positions), and the I-cache hit
// (good_ack) reaches k1q_r through the last selects only (zp-s3's worst CPU path: good_ack ->
// queue_nf -> window -> k1q_next_hld -> k1q_r). k1q is the port of k1q_r (declared above). The
// old window k1q_hold_next is left to the checks. Check M8 (in the check block below, ahead of
// K1QEQ): whenever k1p_hold_req is set, k1q is the window at the D1 cursor over the queue and the
// hold window by source is the old one. +p2i_m8_break=K (K = 0..7, simulation only): byte K
// without its fill test, a broken version for the check.
reg [3:0] m8_break_sim = 4'd8;
// synthesis translate_off
integer m8_pa;
initial if ($value$plusargs("p2i_m8_break=%d", m8_pa)) m8_break_sim = m8_pa[3:0];
// synthesis translate_on
// (k1na) the two windows with the line's bytes in them, and the four bits apart
wire [7:0]  k1w_fs = k1w_sel(pre_pm, k1w_g1, k1w_g0, k1na_break_sim == 3'd2) & ~((m7_break_sim >= 3'd2) ? (8'd1 << m7_break_sim) : 8'd0);
wire [7:0]  k1w_f = {k1w_fs[7:2], k1w_room && pre_b1_s, k1w_room && pre_fa0};      // bytes 0 and 1 as the ROMs' addresses
wire [7:0]  k1w_h = (k1w_sel(hld_p, k1w_g1, k1w_g0, 1'b0) & ~(m8_break_sim[3] ? 8'd0 : (8'd1 << m8_break_sim[2:0]))) |
                    {8{acklast_break_sim == 2'd2}};
wire [63:0] k1w_r = {pre_hi_r, pre_lo_r};                           // (lnown)
wire [63:0] k1w_q = {pre_hi_q, pre_b1_q, pre_b0_q};
`Z486_KEEP_NODE wire [63:0] k1w_pre;                                // the window at the next place
`Z486_KEEP_NODE wire [63:0] k1w_hold;                               // and at D1's own, for an instruction that D2 makes wait
// Bits 7:4 of byte 1, which the decoder reads before they are in view, are the line's only when it comes and writes the byte's word.
// P2i Lab (flown): in these two windows, as the other bits. They had four windows of their own, for the line's arrival and the issue, with the flush in each
// of them: the line passed three gates more than for the others, a flush's window one. The arrival (good_ack) is known long before the flush.
wire       k1x_hw = (k1p_boff == 2'd3) ? fill_slot(k1p_word[2:0] + 3'd1, pf_wptr[2], pf_fetch_word_start)
                                       : fill_slot(k1p_word[2:0], pf_wptr[2], pf_fetch_word_start);
wire       k1x_pf = good_ack && pre_b1_s && (acklast_break_sim != 2'd1);
wire       k1x_hf = good_ack && ((k1x_hw && (m8_break_sim != 4'd1)) || (acklast_break_sim == 2'd2));
genvar gh;
generate for (gh = 0; gh < 8; gh++) begin : g_k1w
    wire [7:0] fp = {{4{(gh == 1) ? k1x_pf : k1w_f[gh]}}, {4{k1w_f[gh]}}};
    wire [7:0] fh = {{4{(gh == 1) ? k1x_hf : k1w_h[gh]}}, {4{k1w_h[gh]}}};
    assign k1w_pre[8*gh +: 8]  = (fp & k1w_r[8*gh +: 8]) | (~fp & k1w_q[8*gh +: 8]);
    // (d1stay) byte 1's bits 7:4, if it is not in view: the queue's (rom_pre stands at D1's place then)
    wire [7:0] kh = {((gh == 1) && k1_few && (d1stay_break_sim != 3'd4)) ? pre_b1_q[7:4] : k1q_r[8*gh+4 +: 4], k1q_r[8*gh +: 4]};
    assign k1w_hold[8*gh +: 8] = (fh & hld_r[8*gh +: 8]) | (~fh & kh);
end endgenerate

// q_flush gives both cursor views the same redirected origin. Otherwise the
// real cursor advances exactly when structural preread and committed advance
// agree; disagreement means D2 held the handoff.
// P2i Lab: they agree exactly when !k1p_hold_req || i_issue (the decoder's k1p_hold_req has
// no i_issue term), for every input. The 4-bit compare (k1p_adv == k1p_preread_adv), whose
// k1p_adv carried i_issue through d1_handoff (pb_load), is gone: i_issue is the last select,
// the Shannon expansion on i_issue of
//     q_flush ? flush : ((!k1p_hold_req || i_issue) ? preread : hold),
// with both cofactors kept as nodes so that Quartus does not rebuild a shared select of
// i_issue ahead of the 64 window bits. The unused k1p_commit_preread (the same compare) is
// dropped.
// (k1na) the flush, the issue and the held instruction choose among three kept windows in one gate, kept too: its register takes no
// load signal in its place, which would come a block's wire later. (flown: the flush, and the issue or no held instruction, come each from one gate for
// bytes 0 and 1, which stand beside the decoder, and from one for the others)
// P2i Lab (gostop, z486.sv). +p2i_gostop_break=1 (simulation only, a broken version for the check): what stops the issue does not stop the window.
logic gostop_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_gostop_break=1")) gostop_break_sim = 1'b1;
longint p2i_gst_n = 0;
always @(posedge clk) if (reset_n) begin
    if ((i_iss_x && !i_stop) !== i_issue) $fatal(1, "P2I GOSTOP MISMATCH: the issue %b, its parts %b stopped %b", i_issue, i_iss_x, i_stop);
    if ({k1w_go0, k1w_go1} !== {2{k1w_on && (i_issue || !k1p_hold_req)}})
        $fatal(1, "P2I GOSTOP MISMATCH: D1's window goes on %b %b, by the issue %b (D1 goes on %b, held %b, issue %b)", k1w_go0, k1w_go1,
               k1w_on && (i_issue || !k1p_hold_req), k1w_on, k1p_hold_req, i_issue);
    if (k1w_on && k1p_hold_req && i_iss_x && i_stop) p2i_gst_n <= p2i_gst_n + 1;
end
final $display("[prefetch] gostop coverage: clocks in which only the stop holds D1's window %0d", p2i_gst_n);
// synthesis translate_on
// (d1stay) and only when D1 goes on: it takes the window at its own place too when it waits for bytes
`Z486_KEEP_NODE wire k1w_go0 = k1w_on && ((i_iss_x && !(i_stop && !gostop_break_sim)) || !k1p_hold_req);       // (gostop: i_issue in its two parts)
`Z486_KEEP_NODE wire k1w_go1 = k1w_on && ((i_iss_x && !(i_stop && !gostop_break_sim)) || !k1p_hold_req);
`Z486_KEEP_NODE wire [63:0] k1q_next = {fl_w1 ? k1q_flush_next[63:16] : k1w_go1 ? k1w_pre[63:16] : k1w_hold[63:16],
                                        fl_w0 ? k1q_flush_next[15:0]  : k1w_go0 ? k1w_pre[15:0]  : k1w_hold[15:0]};
`Z486_KEEP_NODE wire [18:0] k1q_ln = fl_w0 ? k1q_flush_next[18:0] : k1w_go0 ? k1w_pre[18:0] : k1w_hold[18:0];       // P2i Lab (len2g)
// P2i Lab (pfxh): the hint's byte compared, the table and its keys (explained above, at pfh_go)
`ifdef P2I_CORE_FAST
logic       pfxh_off_sim = 1'b0, pfxh_rnd_sim = 1'b0;
logic [1:0] pfxh_rnd_k   = 2'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_pfxh_off")) pfxh_off_sim = 1'b1;
initial if ($test$plusargs("p2i_pfxh_rnd")) pfxh_rnd_sim = 1'b1;
logic [31:0] pfxh_lf = 32'h2545_F491;
function automatic logic [31:0] pfxh_step(input logic [31:0] x);
    pfxh_step = x ^ (x << 13); pfxh_step = pfxh_step ^ (pfxh_step >> 17); pfxh_step = pfxh_step ^ (pfxh_step << 5);
endfunction
always @(posedge clk) pfxh_lf <= pfxh_step(pfxh_lf);
always_comb pfxh_rnd_k = (pfxh_lf[9:7] < 3'd3) ? 2'd0 : (pfxh_lf[9:7] < 3'd6) ? 2'd1 : 2'd2;
// synthesis translate_on
wire [7:0] pfh_is;                                                                         // byte k of the window is the one that the hint names
assign pfh_is[0] = 1'b0;
genvar gpf;
generate for (gpf = 1; gpf < 8; gpf++) begin : g_pfh
    assign pfh_is[gpf] = (k1q_r[8*gpf +: 8] == (pfh66_r ? 8'h66 : 8'h0F));
end endgenerate
wire [3:0] pfh_len   = {1'b0, ps_ha} + {1'b0, ps_hb};
wire       pfh_hit   = k1p_one_raw ? (pfh_is[1] && !pfh66_r && (k1q_r[7:0] != 8'h0F) && !k1p_pfc8)      // behind a prefix byte only the 0F
                                   : (pfh_is[pfh_len[2:0]] && !pfh_len[3]);
wire       pfh_ok    = pfh_hit || (pfxh_break_sim == 3'd1);
wire       pfh_st    = pfh_go && good_ack && (pre_fm0 || pre_fm1 || pre_fm2);                 // the next window needs the line that comes
wire       pfh_tk    = pfh_go && k1w_go0 && !fl_p;
wire       pfh_bad_n = pfh_tk && !pfh_ok;
wire       pfh_blk_n = pfh_tk && (!pfh_ok || (pfh_st && (pfxh_break_sim != 3'd2)));
wire       pfh_step  = k1w_go0 && !pfh_blk_r;                                                 // D1 takes a step, unless a flush comes
wire [16:0] pfh_lin  = {k1p_word[2] ? {pfh_hq1, tl_hq1} : {pfh_hq0, tl_hq0}, k1p_word[1:0], k1p_boff};
wire [17:0] pfh_ad   = fl_p ? {1'b1, tl_t_r[16:0]} : {1'b0, pfh_lin};
reg  [18:0] pfh_k1, pfh_k2, pfh_k3;           // {known, a target, linear bits 16:0} of the last step, the one before, the one before that
reg         pfh_s0_r, pfh_s6_r;               // the last step could have taken an 0F, a 66 behind it, and took none
reg         pfh_first_r;
reg  [1:0]  pfh_hold_r;
`Z486_BLOCK_RAM reg [9:0] pfh_ram [0:1023];   // {kind, key bits 17:10}
reg  [9:0]  pfh_q;
// synthesis translate_off
initial for (int k = 0; k < 1024; k++) pfh_ram[k] = 10'd0;
// synthesis translate_on
wire        pfh_l0 = k1p_pre_one && (k1q_r[7:0] == 8'h0F) && !k1_few && pfh_s0_r;            // a byte took a clock of its own: learn it (0F: the opcode in view, no pair 0F 8x)
wire        pfh_l6 = k1p_pre_one && (k1q_r[7:0] == 8'h66) && pfh_s6_r;
wire        pfh_we = (pfh_l0 || pfh_l6 || pfh_bad_r) && pfh_k3[18];
always_ff @(posedge clk) begin
    pfh_q <= pfh_ram[{pfh_ad[9] ^ pfh_ad[17], pfh_ad[8:0]}];
    if (pfh_we) pfh_ram[{pfh_k3[9] ^ pfh_k3[17], pfh_k3[8:0]}] <= {pfh_l6, pfh_l0, pfh_k3[17:10]};
end
wire [1:0]  pfh_qk = (pfh_k1[18] && (pfh_q[7:0] == pfh_k1[17:10])) ? pfh_q[9:8] : 2'd0;      // the word read with the last step's place
wire [1:0]  pfh_nk = pfxh_rnd_sim ? pfxh_rnd_k : pfh_first_r ? pfh_qk : pfh_hold_r;
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        {pfh66_r, pfh_r, pfh_bad_r, pfh_blk_r, pfh_s0_r, pfh_s6_r, pfh_first_r} <= 7'd0;
        pfh_hold_r <= 2'd0;
        pfh_k1 <= 19'd0;
        pfh_k2 <= 19'd0;
        pfh_k3 <= 19'd0;
    end else begin
        pfh_bad_r <= pfh_bad_n;
        pfh_blk_r <= pfh_blk_n;
        pfh_first_r <= fl_p || pfh_step;
        if (pfh_first_r)
            pfh_hold_r <= pfh_qk;
        if (fl_p) begin
            pfh_r <= pfxh_rnd_sim && (pfxh_rnd_k != 2'd0);
            pfh66_r <= pfxh_rnd_sim && pfxh_rnd_k[1];
            pfh_s0_r <= 1'b0;
            pfh_s6_r <= 1'b0;
            pfh_k1 <= {tl_own, 1'b1, tl_t_r[16:0]};
            pfh_k2[18] <= 1'b0;
            pfh_k3[18] <= 1'b0;
        end else if (pfh_step) begin
            pfh_r <= (pfh_nk != 2'd0) && !pfxh_off_sim;
            pfh66_r <= pfh_nk[1];
            pfh_s0_r <= !pfh_go && (k1p_one_raw ? ((k1q_r[7:0] != 8'h0F) && !k1p_pfc8) : !pfh_len[3]);
            pfh_s6_r <= !pfh_go && !k1p_one_raw && !pfh_len[3];
            pfh_k3 <= pfh_k2;
            pfh_k2 <= pfh_k1;
            pfh_k1 <= {1'b1, 1'b0, pfh_lin};
        end
    end
end
// synthesis translate_off
longint p2i_pfh_n [0:6] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (pfh_tk && pfh_hit)              p2i_pfh_n[pfh66_r ? 1 : 0] <= p2i_pfh_n[pfh66_r ? 1 : 0] + 1;
    if (pfh_tk && !pfh_hit)             p2i_pfh_n[2] <= p2i_pfh_n[2] + 1;
    if (pfh_tk && pfh_hit && pfh_st)    p2i_pfh_n[3] <= p2i_pfh_n[3] + 1;
    if (pfh_we && !pfh_bad_r)           p2i_pfh_n[4] <= p2i_pfh_n[4] + 1;
    if (k1p_pre_one && !fl_p)           p2i_pfh_n[5] <= p2i_pfh_n[5] + 1;
    if (pfh_r && !pfh_go && pfh_step && !fl_p) p2i_pfh_n[6] <= p2i_pfh_n[6] + 1;
    if (pfh_tk && (k1q_av < 6'd9))
        $fatal(1, "P2I PFXH MISMATCH: a byte is taken too, and only %0d are in view (D1 at %0d.%0d, the queue from %0d to %0d)", k1q_av, k1p_word, k1p_boff, pf_rptr, pf_wptr);
    if (pfh_blk_r && (k1p_pre_one || k1p_pre_hand || k1p_hold_req || ((k1q_av == 6'd0) && !pfh_bad_r)))
        $fatal(1, "P2I PFXH MISMATCH: D1 stands still and takes something (one %b hand %b held %b, %0d bytes in view)", k1p_pre_one, k1p_pre_hand, k1p_hold_req, k1q_av);
end
final $display("[prefetch] pfxh coverage: bytes taken with the instruction in front: 0F %0d, 66 %0d; another byte %0d, a window read again for a line %0d; learned %0d; prefix and 0F bytes with a clock of their own %0d; hints with less than nine bytes in view %0d",
               p2i_pfh_n[0], p2i_pfh_n[1], p2i_pfh_n[2], p2i_pfh_n[3], p2i_pfh_n[4], p2i_pfh_n[5], p2i_pfh_n[6]);
// synthesis translate_on
`else
wire       pfh_st = 1'b0, pfh_blk_n = 1'b0;
`endif
// synthesis translate_off
longint p2i_lno_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n && !q_flush && good_ack && k1w_go0 && k1w_f[0]) p2i_lno_n[lnw_p != 4'd0] <= p2i_lno_n[lnw_p != 4'd0] + 1;
final $display("[prefetch] lnown coverage: next windows that begin with the first byte of a line that comes %0d, with a later one (D1 stands behind the queue's last byte) %0d",
               p2i_lno_n[0], p2i_lno_n[1]);
// synthesis translate_on
// synthesis translate_off
// (k1na) the bytes in view of a window with a bytes in view, and with x the four bits that are read before
function automatic logic [63:0] k1w_view(input logic [5:0] a, input logic x);
    k1w_view = x ? 64'h0000_0000_0000_F000 : 64'd0;
    for (int k = 0; k < 8; k++) if (a > 6'(k)) k1w_view[8*k +: 8] = 8'hFF;
endfunction
wire [5:0]  k1w_av_n = pfh_blk_n ? 6'd0 : d1_avail(rptr_next, wptr_next, byte_offset_next, k1p_word_next, k1p_boff_next);     // the next clock's k1q_avail
// synthesis translate_on
// synthesis translate_off
// P2i Lab: the old select and the old window, kept here only, for the K1QEQ check (in the
// check block below, ahead of the D1 window checks).
wire        p2i_k1qeq_take_old = (k1p_adv == k1p_preread_adv);
wire [63:0] p2i_k1qeq_next_old = q_flush ? k1q_flush_next :
                                 p2i_k1qeq_take_old ? k1q_preread_win : k1q_hold_next;                 // (d1stay: the former window)
wire        p2i_k1qeq_known = (^{q_flush, k1p_adv, k1p_preread_adv, k1p_hold_req, i_issue} !== 1'bx);
// synthesis translate_on

// synthesis translate_off
wire [31:0] k1p_reference_word_cur = queue_next[ptr_idx(k1p_word_next)];
wire [31:0] k1p_reference_word_nxt = queue_next[ptr_idx(k1p_word_next + 4'd1)];
wire [31:0] k1p_reference_word_2nd = queue_next[ptr_idx(k1p_word_next + 4'd2)];
wire [63:0] k1q_reference =
    k1p_boff_next == 2'd0 ? {k1p_reference_word_nxt,
                             k1p_reference_word_cur} :
    k1p_boff_next == 2'd1 ? {k1p_reference_word_2nd[7:0],
                             k1p_reference_word_nxt,
                             k1p_reference_word_cur[31:8]} :
    k1p_boff_next == 2'd2 ? {k1p_reference_word_2nd[15:0],
                             k1p_reference_word_nxt,
                             k1p_reference_word_cur[31:16]} :
                           {k1p_reference_word_2nd[23:0],
                             k1p_reference_word_nxt,
                             k1p_reference_word_cur[31:24]};
// The pre-split early window: the preread cursor (flush leg included) over
// the full next queue.
logic [3:0] ref_preread_word;
logic [1:0] ref_preread_boff;
always_comb begin
    ref_preread_word = p2i_pfh_psum[5:2];                 // (pfxh)
    ref_preread_boff = p2i_pfh_psum[1:0];
    if (q_flush) begin
        ref_preread_word = fl_dpos;
        ref_preread_boff = fl_dboff;
    end else if (seed_now) begin
        ref_preread_word = ref_preread_word + seed_delta;
        ref_preread_boff = pf_fetch_addr[1:0];
    end
end
logic [255:0] queue_next_packed;
always_comb for (int k = 0; k < 8; k++) queue_next_packed[32*k +: 32] = queue_next[k];
wire [63:0] k1q_early_reference = d1_window(queue_next_packed, ref_preread_word, ref_preread_boff);
wire [63:0] p2i_early_view = k1w_view(d1_avail(rptr_next, wptr_next, byte_offset_next, ref_preread_word, ref_preread_boff), 1'b0);      // (k1na)
// A flush that misses the buffered line leaves an empty queue: no window is
// read until the refill, so only that case may differ.
wire k1q_window_dont_care = q_flush && !spec_flush_hit;
// P2i Lab (acklast): nor is one read in the clock behind a seed, which leaves the queue empty too.
wire k1q_seed_dont_care = seed_now && !q_flush;
// P2i Lab (M8): the window at the D1 cursor over the registered queue, for the M8 check; coverage
// counts the edges where the hold window is selected and takes at least one new fill byte (the
// case +p2i_m8_break=K can break).
wire [63:0] p2i_m8_k1q_ref = d1_window(pq_flat, k1p_word, k1p_boff);
integer p2i_m8_fill_n = 0;
// (k1na) the held window's bytes in view, with the line if it comes
wire [5:0]  p2i_m8_av = d1_avail(pf_rptr, good_ack ? pf_wptr + {1'b0, fetch_write_words} : pf_wptr, pf_byte_offset, k1p_word, k1p_boff);
wire [63:0] p2i_m8_view = k1w_view(p2i_m8_av, 1'b0);
always @(posedge clk)
    if (reset_n && !q_flush && (k1p_hold_req === 1'b1) && !i_issue && (((k1q_hold_next ^ k1q_r) & p2i_m8_view) != 64'd0))      // (k1na)
        p2i_m8_fill_n <= p2i_m8_fill_n + 1;
longint p2i_k1na_n[3];
initial for (int k = 0; k < 3; k++) p2i_k1na_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if (good_ack && (pf_word_count > 4'd4))
        $fatal(1, "P2I K1NA: a line comes in with %0d words left in the queue", pf_word_count);
    if (!q_empty && (pf_wptr[1:0] != 2'd0))
        $fatal(1, "P2I K1NA: the words left in the queue do not end with a half (rptr %0d wptr %0d)", pf_rptr, pf_wptr);
    if (!q_flush) begin
        if (good_ack) p2i_k1na_n[0] <= p2i_k1na_n[0] + 1;
        if (!good_ack && (|(k1w_go0 ? k1w_f[6:0] : k1w_h[6:0]))) p2i_k1na_n[1] <= p2i_k1na_n[1] + 1;
        if (!good_ack && (k1w_av_n != 6'd0) && (k1w_av_n < 6'd7)) p2i_k1na_n[2] <= p2i_k1na_n[2] + 1;
    end
end
final $display("[prefetch] k1na coverage: lines that came %0d, clocks without one whose window takes a line's byte %0d, with a byte in view and one that is not %0d",
               p2i_k1na_n[0], p2i_k1na_n[1], p2i_k1na_n[2]);
final $display("[prefetch] m8 coverage: hold edges whose window takes new fill bytes %0d", p2i_m8_fill_n);
// (romln) the ModR/M bits of the port that is picked, and what the words read are
// (d1stay) the port that the decoder picks: 0 the queue's (A), 1 the line's (A2), 2 the flush's (B), 3 none, the words are held
wire [1:0]  p2i_rl_p  = q_flush ? (k1q_pre_fl ? 2'd1 : 2'd2) : k1w_go0 ? {1'b0, k1q_pre_b0_f} : k1p_hold_req ? 2'd3 : k1_none ? 2'd1 : k1_few ? 2'd0 : 2'd3;
wire [7:0]  p2i_rl_b0 = (p2i_rl_p == 2'd1) ? pre_b0_r : (p2i_rl_p == 2'd2) ? k1q_early_fl[7:0] : (p2i_rl_p == 2'd0) ? pre_b0_q : k1q_r[7:0];
wire [3:0]  p2i_rl_lo = (p2i_rl_p == 2'd1) ? k1q_pre_lo_r : (p2i_rl_p == 2'd2) ? {k1q_early_fl[13:11], (k1q_early_fl[15:14] != 2'b11)} :
                        (p2i_rl_p == 2'd0) ? k1q_pre_lo_n : {k1q_r[13:11], (k1q_r[15:14] != 2'b11)};
wire [63:0] p2i_rl_v  = k1w_view(k1w_av_n, 1'b0);                      // the next window's bytes in view
longint     p2i_rl_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n && p2i_rl_v[7] && (p2i_rl_p != 2'd3)) begin
    if (!q_flush && (p2i_rl_p == 2'd1))                 p2i_rl_n[0] <= p2i_rl_n[0] + 1;
    if (!q_flush && (p2i_rl_p == 2'd0) && (&pre_p0[3:0]) && k1w_room && p2i_rl_v[15]) p2i_rl_n[1] <= p2i_rl_n[1] + 1;
    if (q_flush && k1q_pre_fl)                          p2i_rl_n[2] <= p2i_rl_n[2] + 1;
    if (q_flush && !k1q_pre_fl)                         p2i_rl_n[3] <= p2i_rl_n[3] + 1;
end
final $display("[prefetch] romln coverage: decode ROM words from a line that comes %0d, behind the queue's last byte with the line's first %0d, from a target's line that comes %0d, from one that was here %0d",
               p2i_rl_n[0], p2i_rl_n[1], p2i_rl_n[2], p2i_rl_n[3]);
always_ff @(posedge clk) begin
    // P2i Lab: GRPSRC check (grpsrc), every clock edge out of reset, first in this block: the
    // no-flush preread window by source (bytes 0-1 since grpsrc, bytes 2-7 since M7) must be the
    // old window over queue_nf. A combinational identity on the current signals.
    if (reset_n && !seed_now && k1w_on && !k1_few && !pfh_st && (^{k1q_preread_win, k1q_preread_nf} !== 1'bx) &&      // (acklast: no window then; d1stay: D1 goes on)
        (k1q_preread_nf !== k1q_preread_win))
        $fatal(1, "P2I GRPSRC MISMATCH: bytes %h old %h (p %0d f %b%b ack %b wptr %0d start %0d)",
               k1q_preread_nf, k1q_preread_win, pre_p0,
               pre_b0_f, pre_b1_f, good_ack, pf_wptr, pf_fetch_word_start);
    // P2i Lab (romln): the bytes that the decode ROMs' words are picked by, as far as they are in view next: the next window's
    // (d1stay: against the next window itself. An instruction of one byte that D2 holds in the queue's last place keeps its words: the second byte is not its own)
    if (reset_n && !k1q_window_dont_care && !k1q_seed_dont_care && !pfh_st &&                   // (pfxh: that window is read again in the next clock, and compared there)
        ((p2i_rl_v[7] && (p2i_rl_b0 !== k1q_reference[7:0])) ||
         (p2i_rl_v[15] && !((p2i_rl_p == 2'd3) && k1_few) && (p2i_rl_lo !== {k1q_reference[13:11], (k1q_reference[15:14] != 2'b11)}))))
        $fatal(1, "P2I ROMLN MISMATCH: byte 0 %02x ModR/M bits %h, the window %h (in view %h; port %0d, flush %b line %b %b target %b, place %0d, room %b ack %b, D1 goes on %b)",
               p2i_rl_b0, p2i_rl_lo, k1q_reference, p2i_rl_v, p2i_rl_p, q_flush, k1q_pre_b0_f, k1q_pre_fl, k1q_pre_tgt, ln_p, k1w_room, good_ack, k1w_go0);
    // P2i Lab: M8 check (m8), every clock edge out of reset where k1p_hold_req is set, ahead of
    // K1QEQ (which also sees a broken hold window when it is selected): k1q is the window at the
    // D1 cursor over the queue, and the hold window by source is the old window over queue_nf.
    // (k1na: the bytes in view, and the four bits that the decoder reads before they are.)
    if (reset_n && (k1p_hold_req === 1'b1) && (((k1q_r ^ p2i_m8_k1q_ref) & k1w_view(k1q_avail, 1'b1)) !== 64'd0))
        $fatal(1, "P2I M8: k1q %h, the window over the queue %h (p %0d, %0d bytes in view)", k1q_r, p2i_m8_k1q_ref, hld_p, k1q_avail);
    if (reset_n && (k1p_hold_req === 1'b1) && (((k1w_hold ^ k1q_hold_next) & k1w_view(p2i_m8_av, 1'b1)) !== 64'd0))
        $fatal(1, "P2I M8: hold window %h, old %h (p %0d ack %b wptr %0d start %0d, %0d bytes in view)",
               k1w_hold, k1q_hold_next, hld_p, good_ack, pf_wptr, pf_fetch_word_start, p2i_m8_av);
    // P2i Lab: K1QEQ check, every clock edge out of reset, first in this block so that a
    // broken select is reported before the window reference sees it. Both are combinational
    // identities on the current signals (no start-up delay; testbench writes cannot upset
    // them): the decoder's hold term with i_issue gives the old select, and k1q_next is the
    // old 64-bit window. The X guard only matters to a 4-state simulator.
    if (reset_n && p2i_k1qeq_known && ((!k1p_hold_req || i_issue) !== p2i_k1qeq_take_old))
        $fatal(1, "P2I K1QEQ MISMATCH: select hold_req %b issue %b, old (adv %0d == preread %0d) %b",
               k1p_hold_req, i_issue, k1p_adv, k1p_preread_adv, p2i_k1qeq_take_old);
    if (reset_n && p2i_k1qeq_known && (((k1q_next ^ p2i_k1qeq_next_old) & k1w_view(k1w_av_n, k1w_av_n != 6'd0)) !== 64'd0))      // (k1na; d1stay: the four bits with a byte 0 in view)
        $fatal(1, "P2I K1QEQ MISMATCH: window %h old %h (flush %b hold_req %b issue %b adv %0d preread %0d)",
               k1q_next, p2i_k1qeq_next_old, q_flush, k1p_hold_req, i_issue,
               k1p_adv, k1p_preread_adv);
    if (reset_n && k1q_seed_dont_care && (wptr_next != rptr_next))
        $fatal(1, "P2I ACKLAST MISMATCH: a seed left queue words (rptr %0d wptr %0d)", rptr_next, wptr_next);
    if (reset_n && !k1q_window_dont_care && !k1q_seed_dont_care && (((k1q_next ^ k1q_reference) & k1w_view(k1w_av_n, k1w_av_n != 6'd0)) !== 64'd0))      // (k1na, d1stay)
        $fatal(1, "PF D1 WINDOW MISMATCH: selected=%h reference=%h (%0d bytes in view)",
               k1q_next, k1q_reference, k1w_av_n);
    if (reset_n && !k1q_window_dont_care && !k1q_seed_dont_care && (((k1q_early ^ k1q_early_reference) & p2i_early_view) !== 64'd0))      // (k1na)
        $fatal(1, "PF D1 EARLY WINDOW MISMATCH: selected=%h reference=%h (in view %h)",
               k1q_early, k1q_early_reference, p2i_early_view);
    if (reset_n && k1q_window_dont_care && (wptr_next != rptr_next))
        $fatal(1, "PF: a flush missing the buffered line left queue words (rptr %0d wptr %0d)",
               rptr_next, wptr_next);
end
// synthesis translate_on

// Keep the queue/decoder boundary physical. Quartus retiming this register
// turns an icache response into a same-cycle cache -> aligner -> D1 PLA path.
// (k1q_r and k1q: k1na, above)
// synthesis translate_off
// P2I K1VIEW (k1na): NOBODY ASKS A BYTE THAT IS NOT IN VIEW, but for bits 7:4 of byte 1 behind a byte 0 that is (njcc's guess). The checks of the
// window (above) look at the bytes in view and at these bits only, so a decoder that reads others would pass them. Here the others of bytes 1 to
// 7 take pseudo-random bits in the second half of a clock, the same ones in every run: the decoder's answers to this unit may not move, and its
// registers take what it makes of them at the edge, so that a program's words show a use elsewhere, or its clocks beside a run with
// +p2i_k1view_off (simulation only: without this check). Byte 0 stays as it is: the decode ROMs' word goes with it (their checks, +p2i_k1na_junk).
// fetch_blocked is not compared: the stall comes into it (z486.sv), and a simulator may move the memory's pins between two edges.
// +p2i_k1na_break=3: the last byte in view is taken for one that is not, as by a decoder that looks one byte too far; 4, the four bits too.
logic        k1v_off = 1'b0, k1v_on = 1'b0;
logic [63:0] k1v_rnd = 64'h9E37_79B9_7F4A_7C15;
logic [1:0]  k1v_ctl = 2'd0;
logic [22:0] k1v_ans = 23'd0;
longint      p2i_k1v_n = 0, p2i_k1v_one = 0, p2i_k1v_other = 0;
initial if ($test$plusargs("p2i_k1view_off")) k1v_off = 1'b1;
wire [5:0]   k1v_av = ((k1na_break_sim == 3'd3) && (k1q_avail > 6'd1)) ? k1q_avail - 6'd1 : k1q_avail;
wire [63:0]  k1v_hid = ~k1w_view(k1v_av, (k1v_av != 6'd0) && (k1na_break_sim != 3'd4)) & 64'hFFFF_FFFF_FFFF_FF00;
wire [22:0]  k1v_now = {k1p_one_raw && !k1_none, k1p_adv, k1p_preread_adv, k1p_hold_req, k1p_pre_one, k1p_pre_hand, halt_speculative,       // (d1stay)
                        {10{k1p_pre_hand}} & {k1p_pre_hadv, k1p_pre_ha, k1p_pre_hb}};
always @(posedge clk or negedge clk)
    if (clk) begin                                                  // the edge: with these bits still there
        if (k1v_on && (!reset_n || ({i_issue, q_flush} !== k1v_ctl)))
            p2i_k1v_other <= p2i_k1v_other + 1;                     // (a reset, or an input that moved in the clock: the answers may move too)
        else if (k1v_on && (k1v_now !== k1v_ans))
            $fatal(1, "P2I K1VIEW MISMATCH: the decoder asks a byte that is not in view: answers %h, with other bytes there %h (window %h, %h; %0d bytes in view)",
                   k1v_ans, k1v_now, k1q_r, k1q, k1q_avail);
        if (k1v_on) p2i_k1v_n <= p2i_k1v_n + 1;
        if (k1v_on && (k1q_avail == 6'd1)) p2i_k1v_one <= p2i_k1v_one + 1;
        k1v_on <= 1'b0;
        k1v_x <= 64'd0;
    end else if (reset_n && !k1v_off && (k1v_hid != 64'd0)) begin   // the middle of the clock
        k1v_on <= 1'b1;
        k1v_ctl <= {i_issue, q_flush};
        k1v_ans <= k1v_now;
        k1v_x <= k1v_rnd & k1v_hid;
        k1v_rnd <= k1v_step(k1v_rnd);
    end
final $display("[prefetch] k1view coverage: clocks with other bits in the bytes that are not in view %0d, with one byte in view %0d, not compared %0d",
               p2i_k1v_n, p2i_k1v_one, p2i_k1v_other);
// P2I PFFA: the refused fetch's address as it was kept before; p2i_pffa_on: from its first load after a reset on
reg  [31:0] p2i_pffa_r = 32'h0;
reg         p2i_pffa_on = 1'b0;
longint     p2i_pffa_n = 0;
always @(posedge clk) begin
    if (!reset_n)
        p2i_pffa_on <= 1'b0;
    else begin
        if (pf_ack_edge && !q_flush && !spec_inflight && pf_fault && !pf_drop_inflight) begin
            p2i_pffa_r <= pf_fault_addr;
            p2i_pffa_on <= 1'b1;
        end
        if (pf_suspended && !pf_vid_r && p2i_pffa_on && (ifetch_fault_addr !== p2i_pffa_r))                    // (vidcode)
            $fatal(1, "P2I PFFA MISMATCH: the fetch refused at %08x, before %08x (raised now %b)", ifetch_fault_addr, p2i_pffa_r, ifetch_fault);
        if (ifetch_fault) p2i_pffa_n <= p2i_pffa_n + 1;
    end
end
final $display("[prefetch] pffa coverage: fetch faults raised %0d", p2i_pffa_n);
// synthesis translate_on

`ifdef P2I_CORE_FAST
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        pf_rptr <= 4'h0;
        pf_wptr <= 4'h0;
        pf_byte_offset <= 2'h0;
        k1p_word <= 4'h0;
        k1p_boff <= 2'h0;
        pf_fetch_word_start <= 2'h0;
        pf_suspended <= 1'b0;
        ifetch_fault <= 1'b0;
        pf_fault_reported <= 1'b0;
        pf_fault_code_r <= 3'b000;
        pf_drop_inflight <= 1'b0;
        pf_fetch_addr <= {RESET_CS_BASE[31:16], 16'hFFF0};  // Reset vector, cache-line aligned (romlow)
        pf_req_toggle <= 1'b0;
        pf_redirect_queued <= 1'b0;
        pf_ack_prev <= 1'b0;
        k1q_r <= 64'h0;
        k1q_lr <= 19'h0;                                // (len2g)
        spec_pend <= 1'b0;
        spec_inflight <= 1'b0;
        spec_mine <= 1'b0;
        spec_valid <= 1'b0;
        tl_t_r <= 32'h0;
        tl_hq0 <= 6'h0;
        pfh_hq0 <= 7'h0;
        pfh_hq1 <= 7'h0;
        tl_hq1 <= 6'h0;
    end else begin
        pf_ack_prev <= pf_ack_toggle;
        ifetch_fault <= 1'b0;

        pf_rptr <= rptr_next;
        pf_wptr <= wptr_next;
        pf_byte_offset <= byte_offset_next;
        k1p_word <= k1p_word_next;
        k1p_boff <= k1p_boff_next;
        k1q_r <= k1q_next;                              // (the queue's words: pqen, above)
        k1q_lr <= k1q_ln;                               // (len2g)

        if (pf_vid_go_r)                                // P2i Lab (vidcode): the line refused before is asked for again
            pf_suspended <= 1'b0;

        // The landed line dies with a store to it.
        if (tl_kall_r || tl_k_st1)
            spec_valid <= 1'b0;
        // A branch that is not taken no longer wants its line.
        if (spec_drop)
            spec_pend <= 1'b0;
        if (tl_rd)
            tl_t_r <= {spec_linear[31:12], tl_s};

        if (fl_a) begin                                     // (flown, flend)
            pf_fetch_addr <= {fl_line, 4'b0000};
            pf_fetch_word_start <= fl_hit ? 2'd0 : bt_v ? tl_t_r[3:2] : pf_flush_addr[3:2];
            pf_suspended <= 1'b0;
            pf_fault_reported <= 1'b0;
            spec_pend <= 1'b0;
            spec_inflight <= 1'b0;
            spec_mine <= 1'b0;
            spec_valid <= 1'b0;
            if (fl_hit) begin
                tl_hq0 <= {tl_t_r[9:5] + {4'b0000, tl_t_r[4]}, 1'b0};
                tl_hq1 <= {tl_t_r[9:5], 1'b1};
                pfh_hq0 <= tl_t_r[16:10] + {6'd0, &tl_t_r[9:4]};                      // (pfxh)
                pfh_hq1 <= tl_t_r[16:10];
            end
            // A fetch still on its way is the target's own, then it is the fill after the flush
            // (spec_adopt), or it is dropped. The redirect request is queued behind it: when the old
            // line completes, paging can launch it at once, instead of waiting for prefetch to toggle
            // in the following cycle. Not behind two seeded lines: the queue has no room for a third;
            // then a redirect queued by the flush just before is taken back too.
            if (pf_inflight && !pf_ack_edge && !spec_adopt) begin
                pf_drop_inflight <= 1'b1;
                if (!fl_two) begin
                    pf_redirect_queued <= 1'b1;
                    pf_req_toggle <= pf_ack_toggle;
                end
            end else if (pf_ack_edge && !pf_inflight) begin
                // the last line asked for came in this very clock: nothing more to drop
                pf_drop_inflight <= 1'b0;
                pf_redirect_queued <= 1'b0;
            end else if (fl_two && pf_drop_inflight && !pf_inflight)
                pf_req_toggle <= ~pf_req_toggle;
            // synthesis translate_off
            if (TRACE_FLUSH_EN)
                $display("BIU FLUSH: pf_flush_addr=%08x word_start=%d byte_offset=%d",
                         pf_flush_addr, pf_flush_addr[3:2], pf_flush_addr[1:0]);
            // synthesis translate_on
        end

        // P2i Lab (splin, timing only, 2026-12-23): the target's line and its window are kept without asking for the flush, which stood in front of their
        // 192 enables: a flush clears spec_valid, so that nobody reads them then before the next target's line.
        if (pf_ack_edge && spec_inflight) begin
            spec_line <= pf_rdata;
            if (rot1_break_sim != 2'd2) spec_win <= hld_r;       // P2i Lab (rot1)
        end
        // P2i Lab (flend): the code of a refused fetch, without the flush
        if (pf_ack_edge && pf_fault && !spec_inflight && !pf_drop_inflight && (flend_break_sim != 3'd4))
            pf_fault_code_r <= pf_fault_code;
        if (pf_ack_edge && !fl_a) begin
            if (spec_inflight) begin
                // A target's line. A fault only drops it (never suspends: the fetch may be down a
                // wrong path).
                spec_inflight <= 1'b0;                           // (its line: splin, above)
                spec_valid <= spec_mine && !pf_refused && !tl_fp_now;              // (vidcode)
            end else if (pf_drop_inflight || pf_refused) begin
                pf_drop_inflight <= 1'b0;
                pf_redirect_queued <= 1'b0;
                if (pf_refused && !pf_drop_inflight)
                    pf_suspended <= 1'b1;
            end else if (nl_room || nl_break_sim) begin      // P2i Lab (nline): no room: the same line again
                pf_fetch_addr <= pf_fetch_addr + 32'd16;
                pf_fetch_word_start <= 2'd0;
                if (pf_wptr[2])
                    tl_hq1 <= pf_fetch_addr[9:4];
                else
                    tl_hq0 <= pf_fetch_addr[9:4];
                if (pf_wptr[2]) pfh_hq1 <= pf_fetch_addr[16:10];                      // (pfxh)
                else            pfh_hq0 <= pf_fetch_addr[16:10];
            end
        end

        if (pf_refuse_end)                                                          // P2i Lab (pfagain)
            pf_suspended <= 1'b0;

        if (pf_suspended && !pf_vid_r && !pf_fault_reported && fetch_blocked && pf_refuse_now && !fl_a) begin                   // (vidcode)
            ifetch_fault <= 1'b1;
            pf_fault_reported <= 1'b1;
        end

        if (spec_req && !fl_a) begin
            // A new target: what was fetched for the last one is not for it.
            spec_valid <= 1'b0;
            spec_mine <= 1'b0;
            spec_pend <= !spec_nofetch;
        end else if (tl_hit_t)
            spec_pend <= 1'b0;

        if (spec_launch) begin
            pf_req_toggle <= ~pf_req_toggle;
            spec_inflight <= 1'b1;
            spec_mine <= 1'b1;
            spec_pend <= 1'b0;
        end else if (pf_can_fetch_after_flush || pf_can_fetch) begin
            pf_req_toggle <= ~pf_req_toggle;
            if (!pf_can_fetch_after_flush) begin         // at a flush: the address set above
                if (!good_ack) begin
                    if (q_empty && pf_fetch_addr[3:0] != 4'h0) begin
                        pf_fetch_word_start <= pf_fetch_addr[3:2];
                        pf_fetch_addr <= {pf_fetch_addr[31:4], 4'b0000};
                    end
                end
            end
        end
    end
end

// P2i Lab (pfnext, timing only, 2026-12-18): the address of the line that is asked for. It was written when a fetch left: whether one
// may leave (room, suspend, halt, a fetch on its way) stood in front of it, behind the instruction cache's hit. It counts only
// while a request is on its way, or waits behind a line to drop (the paging unit reads it then, and the stores and the target
// lines compare with it). So it now moves in every clock without one on its way, and with one only when the answer comes: that
// answer, the hit, just lets the register load. What it takes comes from registers: the line behind the one that comes, or the
// same line again when that one is dropped, faults, finds no room or was a target's; a target's line when one is wanted (it
// leaves in this very clock then); at a flush the line to go to (with two seeded lines none leaves, and the paging unit may still
// read the address of the one on its way). Check "P2I PFNEXT MISMATCH" against the former register. +p2i_pfnext_break (simulation
// only, a broken version for it): the line behind also when the one that comes finds no room.
logic       pfnext_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_pfnext_break")) pfnext_break_sim = 1'b1;
// synthesis translate_on
wire        pf_out_r   = (pf_req_toggle != pf_ack_prev);             // a request was on its way when this clock began
wire        pf_seq_inc = pf_out_r && !pf_drop_inflight && !pf_refused && !spec_inflight && (nl_room || pfnext_break_sim);      // (vidcode)
wire [27:0] pf_line_inc = pf_fetch_addr[31:4] + 28'd1;
// P2i Lab (flend): a target asked for in this clock comes out of an adder behind D2's displacement. It goes into the last gate, with the flush's line; whether
// it is asked for (the stall, a taken branch) had two gates and 38 readers in front of that.
`Z486_KEEP_NODE wire        pf_sp_go    = spec_req && pf_sp_new && (flend_break_sim != 3'd5);
`Z486_KEEP_NODE wire [27:0] pf_line_oth = (pf_sp_old && !spec_req) ? tl_t_r[31:4] : pf_seq_inc ? pf_line_inc : pf_fetch_addr[31:4];
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n)
        pf_linear_addr <= 32'h0;
    else if (fl_a ? !fl_two : (!pf_out_r || pf_ack_edge))
        pf_linear_addr <= {fl_a ? fl_line : pf_sp_go ? spec_linear[31:4] : pf_line_oth, 4'b0000};     // (flown, flend)
end
// synthesis translate_off
// (flend) the line asked for without a flush and the target's launch, before
wire        p2i_fe_spw = !pf_suspend && !pf_redirect_queued && !pf_drop_inflight &&
                         ((spec_req && !spec_nofetch && !tl_late_sim) || (spec_pend && !spec_req && !tl_hit_t));
wire [27:0] p2i_fe_seq = p2i_fe_spw ? (spec_req ? spec_linear[31:4] : tl_t_r[31:4]) : pf_seq_inc ? pf_line_inc : pf_fetch_addr[31:4];
longint     p2i_fe_s [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((pf_sp_go ? spec_linear[31:4] : pf_line_oth) !== p2i_fe_seq)
        $fatal(1, "P2I FLEND MISMATCH: the line asked for next %07x0, before %07x0 (target asked for %b, wanted %b, fetched %b, hit %b)",
               pf_sp_go ? spec_linear[31:4] : pf_line_oth, p2i_fe_seq, spec_req, spec_pend, !spec_nofetch, tl_hit_t);
    if (spec_launch !== (!pf_inflight && !q_flush && p2i_fe_spw))
        $fatal(1, "P2I FLEND MISMATCH: a target's fetch leaves %b, before %b", spec_launch, !pf_inflight && !q_flush && p2i_fe_spw);
    if (pf_sp_go)                                       p2i_fe_s[0] <= p2i_fe_s[0] + 1;
    if (pf_sp_old && !spec_req)                         p2i_fe_s[1] <= p2i_fe_s[1] + 1;
    if (pf_sp_old && spec_req && !pf_sp_new)            p2i_fe_s[2] <= p2i_fe_s[2] + 1;
end
final $display("[prefetch] flend coverage: clocks in which a new target's line is asked for %0d, an older one's %0d, an older one's beside a new target that is not fetched %0d", p2i_fe_s[0],
               p2i_fe_s[1], p2i_fe_s[2]);
// (flend) the code of the refused fetch as it was kept before; p2i_fe_cd_on: from its first load after a reset on
reg  [2:0] p2i_fe_cd_r = 3'd0;
logic      p2i_fe_cd_on = 1'b0;
longint    p2i_fe_cd_n = 0;
always @(posedge clk)
    if (!reset_n)
        p2i_fe_cd_on <= 1'b0;
    else begin
        if (pf_ack_edge && !q_flush && !spec_inflight && pf_fault && !pf_drop_inflight) begin
            p2i_fe_cd_r <= pf_fault_code;
            p2i_fe_cd_on <= 1'b1;
        end
        if (ifetch_fault) p2i_fe_cd_n <= p2i_fe_cd_n + 1;
        if (pf_suspended && p2i_fe_cd_on && (pf_fault_code_r !== p2i_fe_cd_r))
            $fatal(1, "P2I FLEND MISMATCH: the code of the fetch refused at %08x %b, before %b", ifetch_fault_addr, pf_fault_code_r, p2i_fe_cd_r);
    end
final $display("[prefetch] flend coverage: codes of refused fetches read %0d", p2i_fe_cd_n);
// synthesis translate_on
// synthesis translate_off
reg  [31:0] p2i_pfn_old;
logic       p2i_pfn_on = 1'b0;      // p2i_pfn_old is followed from its first load after a reset on: a state just restored
initial p2i_pfn_on = 1'b0;          // from a build without it does not hold it
longint     p2i_pfn_n = 0, p2i_pfn_q = 0, p2i_pfn_free = 0;
always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        p2i_pfn_old <= 32'h0;
        p2i_pfn_on <= 1'b0;
    end else begin
        if ((q_flush && !fl_two) || spec_launch || pf_can_fetch)
            p2i_pfn_on <= 1'b1;
        if (q_flush && !fl_two)
            p2i_pfn_old <= {spec_flush_hit ? tl_next_line : bt_v ? tl_t_r[31:4] : pf_flush_addr[31:4], 4'b0000};
        if (spec_launch)
            p2i_pfn_old <= {spec_req ? spec_linear[31:4] : tl_t_r[31:4], 4'b0000};
        else if (pf_can_fetch)
            p2i_pfn_old <= good_ack ? pf_fetch_addr + 32'd16 : {pf_fetch_addr[31:4], 4'b0000};
    end
end
always @(posedge clk) if (reset_n && p2i_pfn_on) begin
    if (pf_out_r || pf_redirect_queued || pf_drop_inflight) begin
        if (pf_ack_edge) p2i_pfn_n <= p2i_pfn_n + 1;
        if (!pf_out_r && pf_ack_edge) p2i_pfn_q <= p2i_pfn_q + 1;
        if (pf_linear_addr !== p2i_pfn_old)
            $fatal(1, "P2I PFNEXT MISMATCH: the line asked for %08x, as it was asked for before %08x (on its way %b, queued %b, to drop %b)",
                   pf_linear_addr, p2i_pfn_old, pf_out_r, pf_redirect_queued, pf_drop_inflight);
    end else if (pf_linear_addr !== p2i_pfn_old)
        p2i_pfn_free <= p2i_pfn_free + 1;
end
final $display("[prefetch] pfnext coverage: answers %0d (behind a queued redirect %0d), clocks with another address and no request %0d",
               p2i_pfn_n, p2i_pfn_q, p2i_pfn_free);
// synthesis translate_on

// P2i Lab (tline): the RAMs, the stores, the marks.
wire        tl_on     = tl_sw[7];
wire        tl_s1x    = tl_st1_x && (tl_break_sim != 4'd2);
wire        tl_end0   = tl_st1_v && (!tl_st1_l[0] || tl_s1x);     // the store's line or the next one
wire        tl_end1   = tl_st1_v && ( tl_st1_l[0] || tl_s1x);
wire [6:0]  tl_ei0    = tl_st1_l[7:1] + {6'd0, tl_st1_l[0]};
wire [6:0]  tl_ei1    = tl_st1_l[7:1];
logic [2:0] vidcode_tbreak_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_vidcode_break=%d", vidcode_tbreak_sim)) vidcode_tbreak_sim = 3'd0;
// synthesis translate_on
wire        tl_fill   = pf_ack_edge && !pf_refused && !pf_drop_inflight && (!pf_vid_go || (vidcode_tbreak_sim == 3'd4)) &&      // (vidcode)
                        (!tl_fp_r || (tl_break_sim == 4'd3)) && tl_on;
// synthesis translate_off
always @(posedge clk) if (reset_n && tl_fill && pf_vid_go)
    $fatal(1, "P2I VIDCODE MISMATCH: the target lines keep the line %08x of the video memory", pf_linear_addr);
// synthesis translate_on
wire        tl_we0    = !tl_on || tl_end0 || (tl_fill && !pf_linear_addr[4]);
wire        tl_we1    = !tl_on || tl_end1 || (tl_fill &&  pf_linear_addr[4]);
wire [6:0]  tl_wa0    = !tl_on ? tl_sw[6:0] : tl_end0 ? tl_ei0 : pf_linear_addr[11:5];
wire [6:0]  tl_wa1    = !tl_on ? tl_sw[6:0] : tl_end1 ? tl_ei1 : pf_linear_addr[11:5];
always_ff @(posedge clk) begin
    if (tl_we0)
        tl_ram0[tl_wa0] <= {tl_on && !tl_end0, tl_puser_r, pf_linear_addr[31:12], pf_rdata};
    if (tl_rd)
        tl_q0 <= tl_ram0[tl_ra0];
end
always_ff @(posedge clk) begin
    if (tl_we1)
        tl_ram1[tl_wa1] <= {tl_on && !tl_end1, tl_puser_r, pf_linear_addr[31:12], pf_rdata};
    if (tl_rd)
        tl_q1 <= tl_ram1[tl_ra1];
end
// P2i Lab (dtc): a line that comes in ends the decoded instruction of its index (decoder.sv, DECODED TARGETS), unless it is
// the line kept there already: the prefetch reads the lines of a loop again at each turn, and ending their entries cost a
// third of the gain. The target lines' RAMs have no read port for that: a copy of their valid and address bits, written with
// them, is read at the address of the line on its way. Its answer counts from the second clock behind the request (tl_fq1_r;
// no line comes sooner) and not behind the clearing of all (tl_onq_r). A line that a store ended since that read is not kept
// when it comes in (tl_fp_r, tl_end0/1). Check "P2I DTC (c)": a line taken for the kept one is the same, all its bytes.
`Z486_BLOCK_RAM reg [20:0] tl_tag0 [0:127];
`Z486_BLOCK_RAM reg [20:0] tl_tag1 [0:127];
reg  [20:0] tl_tq0, tl_tq1;
reg         tl_onq_r;
always_ff @(posedge clk) begin
    if (tl_we0 && !(tl_on && tl_end0 && (dtc_break_sim == 4'd5)))
        tl_tag0[tl_wa0] <= {tl_on && !tl_end0, pf_linear_addr[31:12]};
    tl_tq0 <= tl_tag0[pf_linear_addr[11:5]];
end
always_ff @(posedge clk) begin
    if (tl_we1 && !(tl_on && tl_end1 && (dtc_break_sim == 4'd5)))
        tl_tag1[tl_wa1] <= {tl_on && !tl_end1, pf_linear_addr[31:12]};
    tl_tq1 <= tl_tag1[pf_linear_addr[11:5]];
end
always_ff @(posedge clk)
    tl_onq_r <= tl_on;
wire [20:0] tl_tq     = pf_linear_addr[4] ? tl_tq1 : tl_tq0;
wire        tl_same   = tl_tq[20] && (tl_tq[19:0] == pf_linear_addr[31:12]) && !tl_fq1_r && tl_onq_r;
// P2i Lab (dtx): the instruction kept for the line in front may end in this one: that entry ends too, in the next clock. No line
// comes in then: one is asked for at the earliest in the clock of the answer before, and takes a clock or more. Check "P2I DTX (a)".
// +p2i_dtx_break=1 (simulation, a broken version for the checks): it does not end.
wire        dtx_clr1  = tl_fill && !tl_same;
reg         dtx_c2_r;
reg  [7:0]  dtx_i2_r;
always_ff @(posedge clk) begin
    dtx_c2_r <= reset_n && dtx_clr1 && !dtx_off_sim && (dtx_break_sim != 3'd1);
    dtx_i2_r <= pf_linear_addr[11:4] - 8'd1;
end
assign      dtc_clr   = dtx_clr1 || dtx_c2_r;
assign      dtc_clr_i = dtx_c2_r ? dtx_i2_r : pf_linear_addr[11:4];
// synthesis translate_off
always @(posedge clk) if (reset_n && dtx_clr1 && dtx_c2_r)
    $fatal(1, "P2I DTX (a): a line comes in at index %02x while the entry %02x of the one before ends", pf_linear_addr[11:4], dtx_i2_r);
// synthesis translate_on
// synthesis translate_off
longint p2i_dtc_same_n = 0;
wire [TL_W-1:0] p2i_dtc_kept = pf_linear_addr[4] ? tl_ram1[pf_linear_addr[11:5]] : tl_ram0[pf_linear_addr[11:5]];
always @(posedge clk) if (reset_n && tl_fill && !(pf_linear_addr[4] ? tl_end1 : tl_end0)) begin
    if (tl_same) p2i_dtc_same_n <= p2i_dtc_same_n + 1;
    if (tl_same && (dtc_break_sim == 4'd0) &&
        ({p2i_dtc_kept[TL_W-1], p2i_dtc_kept[147:0]} !== {1'b1, pf_linear_addr[31:12], pf_rdata}))
        $fatal(1, "P2I DTC (c): the line %07x0 that comes in is taken for the one kept, which is %05x..., valid %b: %h against %h",
               pf_linear_addr[31:4], p2i_dtc_kept[147:128], p2i_dtc_kept[TL_W-1], pf_rdata, p2i_dtc_kept[127:0]);
end
final $display("[prefetch] dtc coverage: lines that came in again as they were kept %0d", p2i_dtc_same_n);
// synthesis translate_on
// a request leaves, or is queued behind the one on its way: what comes back is its line
wire        tl_fnew   = spec_launch || pf_can_fetch || (fl_a && !spec_adopt);
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        tl_st1_v <= 1'b0;
        tl_st2_v <= 1'b0;
        tl_st1_l <= 8'h00;
        tl_st2_l <= 8'h00;
        tl_st1_x <= 1'b0;
        tl_st2_x <= 1'b0;
        tl_first_r <= 1'b0;
        tl_k_r <= 1'b1;
        tl_fp_r <= 1'b1;
        tl_fq1_r <= 1'b0;
        tl_puser_r <= 1'b0;
        tl_kall_r <= 1'b1;
        tl_sw <= 8'd0;
    end else begin
        tl_st1_v <= spec_store_valid;
        tl_st1_l <= st_pl;
        tl_st1_x <= st_px;
        tl_st2_v <= tl_st1_v;
        tl_st2_l <= tl_st1_l;
        tl_st2_x <= tl_st1_x;
        tl_puser_r <= tl_puser;
        tl_kall_r <= (spec_global_kill || tl_kill_all) && (tl_break_sim != 4'd5);
        if (tl_kall_r)
            tl_sw <= 8'd0;
        else if (!tl_on)
            tl_sw <= tl_sw + 8'd1;
        tl_first_r <= tl_rd;
        tl_k_r <= tl_rd ? (tl_kall_r || !tl_on) : tl_k_now;
        tl_fq1_r <= tl_fnew;
        tl_fp_r <= tl_fnew ? tl_kall_r : (tl_fp_r || tl_fp_hit);
    end
end
// P2i Lab (bjh): the linear bits 9:2 of the D1 cursor's dword (the Jcc's opcode at its handoff): bits
// 9:4 of the line in the queue half it reads and its word in that line (the queue slots are
// line-aligned). Registers only. A stale tag only gives a wrong hint (timing, never what executes).
assign bjh_ridx = {k1p_word[2] ? tl_hq1 : tl_hq0, k1p_word[1:0]};
// synthesis translate_off
// The clocks of taken branches by the source of their target, for the final line.
longint p2i_tl_n [0:9];
initial for (int k = 0; k < 10; k++) p2i_tl_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if (q_flush && tl_own) begin
        if (fl_two)              p2i_tl_n[0] <= p2i_tl_n[0] + 1;
        else if (tl_hit_t)       p2i_tl_n[1] <= p2i_tl_n[1] + 1;
        else if (tl_land)        p2i_tl_n[2] <= p2i_tl_n[2] + 1;
        else if (spec_data_now)  p2i_tl_n[3] <= p2i_tl_n[3] + 1;
        else if (spec_adopt)     p2i_tl_n[4] <= p2i_tl_n[4] + 1;
        else                     p2i_tl_n[5] <= p2i_tl_n[5] + 1;
    end else if (q_flush)        p2i_tl_n[6] <= p2i_tl_n[6] + 1;
    if (tl_fill)                 p2i_tl_n[7] <= p2i_tl_n[7] + 1;
    if (spec_store_valid)        p2i_tl_n[8] <= p2i_tl_n[8] + 1;
    if (tl_kall_r)               p2i_tl_n[9] <= p2i_tl_n[9] + 1;
end
final $display("[prefetch] tline coverage: flushes from two target lines %0d, one %0d, a landed line %0d, the line arriving %0d, adopted %0d, none %0d, without a request %0d; lines kept %0d, stores %0d, clocks that end all %0d",
               p2i_tl_n[0], p2i_tl_n[1], p2i_tl_n[2], p2i_tl_n[3], p2i_tl_n[4], p2i_tl_n[5], p2i_tl_n[6],
               p2i_tl_n[7], p2i_tl_n[8], p2i_tl_n[9]);
// synthesis translate_on
`else
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        pf_rptr <= 4'h0;
        pf_wptr <= 4'h0;
        pf_byte_offset <= 2'h0;
        k1p_word <= 4'h0;
        k1p_boff <= 2'h0;
        pf_fetch_word_start <= 2'h0;
        pf_suspended <= 1'b0;
        ifetch_fault <= 1'b0;
        pf_fault_reported <= 1'b0;
        pf_fault_code_r <= 3'b000;
        pf_drop_inflight <= 1'b0;
        pf_fetch_addr <= {RESET_CS_BASE[31:16], 16'hFFF0};  // Reset vector, cache-line aligned (romlow)
        pf_req_toggle <= 1'b0;
        pf_linear_addr <= 32'h0;
        pf_redirect_queued <= 1'b0;
        pf_ack_prev <= 1'b0;
        k1q_r <= 64'h0;
        k1q_lr <= 19'h0;                                // (len2g)
        spec_pend <= 1'b0;
        spec_inflight <= 1'b0;
        spec_valid <= 1'b0;
        spec_adopted_r <= 1'b0;
        spec_poison <= 1'b0;
        spec_pend_addr <= '0;
        spec_addr <= '0;
        spec_off <= '0;
        spec_b_valid <= 1'b0;
        spec_b_addr <= '0;
    end else begin
        pf_ack_prev <= pf_ack_toggle;
        ifetch_fault <= 1'b0;

        pf_rptr <= rptr_next;
        pf_wptr <= wptr_next;
        pf_byte_offset <= byte_offset_next;
        k1p_word <= k1p_word_next;
        k1p_boff <= k1p_boff_next;
        k1q_r <= k1q_next;                              // (the queue's words: pqen, above)
        k1q_lr <= k1q_ln;                               // (len2g)
        if (pf_vid_go_r)                                // P2i Lab (vidcode): the line refused before is asked for again
            pf_suspended <= 1'b0;

        if (q_flush) begin
            pf_fetch_addr <= {pf_flush_addr[31:4], 4'b0000};
            pf_fetch_word_start <= pf_flush_addr[3:2];
            pf_linear_addr <= {pf_flush_addr[31:4], 4'b0000};
            pf_suspended <= 1'b0;
            pf_fault_reported <= 1'b0;
            if (spec_flush_hit) begin
                // Target line already buffered (or arriving right now): the
                // queue was seeded combinationally; continue sequentially.
                pf_fetch_addr <= {pf_flush_next_line, 4'b0000};    // P2i Lab (fl16)
                pf_fetch_word_start <= 2'd0;
                pf_linear_addr <= {pf_flush_next_line, 4'b0000};   // P2i Lab (fl16)
                if (pf_inflight && !pf_ack_edge && !spec_inflight) begin
                    pf_drop_inflight <= 1'b1;
                    pf_redirect_queued <= 1'b1;
                    pf_req_toggle <= pf_ack_toggle;
                end
            end else if (spec_adopt) begin
                // The spec fetch for exactly this target is still in flight:
                // adopt it as the post-flush fill (no drop, no new request).
            end else if (pf_inflight && !pf_ack_edge && !spec_inflight) begin
                // Queue the redirect request behind the current prefetch.  When
                // the old line completes, paging can immediately launch this
                // target request instead of waiting for prefetch to toggle in
                // the following cycle.
                pf_drop_inflight <= 1'b1;
                pf_redirect_queued <= 1'b1;
                pf_req_toggle <= pf_ack_toggle;
            end
            spec_pend <= 1'b0;
            if (spec_adopt || (spec_inflight && pf_ack_edge))
                spec_inflight <= 1'b0;
            spec_adopted_r <= spec_adopt;
            if (spec_pend_adopt) begin
                // The fetch launched below is the pending target request: buffer its line.
                spec_addr      <= spec_pend_addr[31:4];
                spec_off       <= spec_pend_addr[3:0];
                spec_valid     <= 1'b0;
                spec_adopted_r <= 1'b1;
            end
            if (spec_data_now) begin
                // Ack in the flush cycle itself: seed consumed it; buffer too.
                spec_line  <= pf_rdata;
                spec_valid <= 1'b1;
            end
            spec_poison <= 1'b0;
            // A flush that bypasses an in-flight spec fetch invalidates its
            // context (CR3/CS may change before the late response lands).
            if (spec_inflight && !spec_adopt && !pf_ack_edge)
                spec_poison <= 1'b1;
            // synthesis translate_off
            if (TRACE_FLUSH_EN)
                $display("BIU FLUSH: pf_flush_addr=%08x word_start=%d byte_offset=%d",
                         pf_flush_addr, pf_flush_addr[3:2], pf_flush_addr[1:0]);
            // synthesis translate_on
        end

        if (pf_ack_edge && !q_flush) begin
            spec_adopted_r <= 1'b0;
            if (spec_inflight) begin
                // Speculative target line: buffer it; a fault only drops the
                // buffer (never suspends - the fetch may be down a wrong path).
                spec_inflight <= 1'b0;
                spec_line <= pf_rdata;
                spec_valid <= !pf_refused && !spec_poison;                             // (vidcode)
            end else if (spec_adopted_r && !pf_drop_inflight && !pf_refused) begin
                // Adopted post-flush fill arriving: it fills the queue as
                // usual (fill_commit), AND populates the buffer for the
                // loop's next iteration (re-own via spec_match_now, no
                // refetch).  Faults/drops fall through to the branch below.
                spec_line  <= pf_rdata;
                spec_valid <= !spec_poison;
                pf_fetch_addr <= pf_fetch_addr + 32'd16;
                pf_fetch_word_start <= 2'd0;
            end else if (pf_drop_inflight || pf_refused) begin
                pf_drop_inflight <= 1'b0;
                pf_redirect_queued <= 1'b0;
                if (pf_refused && !pf_drop_inflight) begin
                    pf_suspended <= 1'b1;
                    pf_fault_code_r <= pf_fault_code;
                end
            end else begin
                pf_fetch_addr <= pf_fetch_addr + 32'd16;
                pf_fetch_word_start <= 2'd0;
            end
        end

        if (pf_refuse_end)                                                          // P2i Lab (pfagain)
            pf_suspended <= 1'b0;

        if (pf_suspended && !pf_vid_r && !pf_fault_reported && fetch_blocked && pf_refuse_now && !q_flush) begin                // (vidcode)
            ifetch_fault <= 1'b1;
            pf_fault_reported <= 1'b1;
        end

        if (spec_req && !q_flush) begin
            if (spec_match_now || spec_inflight_match) begin
                // Buffered or in-flight line holds this target: re-own, no refetch.
                spec_off <= spec_linear[3:0];
            end else if (spec_b_match) begin
                // The victim holds this target: swap the two entries.
                spec_off <= spec_linear[3:0];
                spec_addr <= spec_b_addr;
                spec_line <= spec_b_line;
                spec_valid <= 1'b1;
                spec_poison <= 1'b0;
                spec_b_addr <= spec_addr;
                spec_b_line <= spec_line;
                spec_b_valid <= spec_valid && !spec_poison;
            end else begin
                // Keep the line being replaced as the victim.
                if (spec_valid && !spec_poison && !spec_inflight) begin
                    spec_b_addr <= spec_addr;
                    spec_b_line <= spec_line;
                    spec_b_valid <= 1'b1;
                end
                spec_pend <= 1'b1;
                spec_pend_addr <= spec_linear;
                spec_valid <= 1'b0;
                if (spec_inflight)
                    spec_poison <= 1'b1;
            end
        end

        // Store commit / external snoop: the buffered (or in-flight) target
        // line may be stale; poison it (386 jump-must-refetch semantics).
        // A pending (not yet launched) request will fetch fresh data.
        // P2i Lab: also when a store hits the active line in the cycle it moves to the victim
        // (spec_b_move): the copy moved is the line from before the store, and
        // spec_b_store_hit compares the victim it replaces. One term on this flip-flop; the
        // 157-bit move stays as it was. (A 486 refetches after a jump: tests/p2i/p2i_smc_victim.)
        if (spec_global_kill || spec_b_store_hit || (spec_store_hit && spec_b_move))
            spec_b_valid <= 1'b0;
        if (spec_kill) begin
            spec_valid <= 1'b0;
            spec_adopted_r <= 1'b0;
            if (spec_inflight)
                spec_poison <= 1'b1;
        end

        if (spec_launch) begin
            automatic logic [31:0] tgt = (spec_req && !q_flush) ? spec_linear : spec_pend_addr;
            pf_req_toggle <= ~pf_req_toggle;
            pf_linear_addr <= {tgt[31:4], 4'b0000};
            spec_addr      <= tgt[31:4];
            spec_off       <= tgt[3:0];
            spec_valid <= 1'b0;
            // A store committing in this very cycle may still race the icache
            // read: keep the poison.
            spec_poison <= spec_kill;
            spec_inflight <= 1'b1;
            spec_pend <= 1'b0;
        end else if (pf_can_fetch_after_flush || pf_can_fetch) begin
            pf_req_toggle <= ~pf_req_toggle;
            if (pf_can_fetch_after_flush) begin
                // On a spec-hit flush the target line is already in the queue:
                // the post-flush fetch continues at the NEXT line.
                pf_linear_addr <= spec_flush_hit ? {pf_flush_next_line, 4'b0000}   // P2i Lab (fl16)
                                                 : {pf_flush_addr[31:4], 4'b0000};
            end else if (good_ack) begin
                pf_linear_addr <= pf_fetch_addr + 32'd16;
            end else begin
                pf_linear_addr <= {pf_fetch_addr[31:4], 4'b0000};
                if (q_empty && pf_fetch_addr[3:0] != 4'h0) begin
                    pf_fetch_word_start <= pf_fetch_addr[3:2];
                    pf_fetch_addr <= {pf_fetch_addr[31:4], 4'b0000};
                end
            end
        end
    end
end
`endif

endmodule
