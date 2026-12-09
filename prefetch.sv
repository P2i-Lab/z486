//
// Prefetcher
// 32-byte prefetch queue feeding the K1Q decode window and the K2Q literal window
//
`include "z486_platform.svh"
module prefetch
    import z486_pkg::*;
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
    output            k1q_pre_b0_f,   // the fill writes its slot this cycle
    output     [3:0]  k1q_pre_lo,     // the ModR/M address bits {byte1[5:3], byte1[7:6] != 3}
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
    input      [3:0]  k1p_pre_hadv,
    input             i_issue,        // P2i Lab: D2 issues: the last select of the D1 window
    output     [31:0] k2q,       // 4 bytes at pop_cursor + k2p_off
    output     [5:0]  k2q_avail,     // bytes fetched beyond that point
    input      [4:0]  k2p_off,       // literal offset from the pop cursor
    output            q_full,
    input             pop_now,       // one instruction completed D2
    input      [4:0]  pop_len,       // its full byte length (registered source)

    // Flush from microcode
    input             q_flush,
    input      [31:0] pf_flush_addr, // LINEAR address
    input      [31:4] pf_flush_next_line, // P2i Lab (fl16): pf_flush_addr[31:4] + 1, from its own adders

    // Toggle interface to paging unit
    output reg        pf_req_toggle,
    output reg [31:0] pf_linear_addr,
    output reg        pf_redirect_queued,
    input             pf_ack_toggle,
    input      [127:0] pf_rdata,
    input             pf_fault,      // page fault response for this fetch
    input      [2:0]  pf_fault_code,
    input      [31:0] pf_fault_addr,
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
    input             qcap_kill,     // P2i Lab (qcap): an INVLPG runs (z486.sv invlpg_active)
    output     [5:0]  bjh_ridx,      // P2i Lab (bjh): linear bits 7:2 of the D1 cursor's dword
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
reg [31:0] pf_fault_addr_r;
reg        pf_drop_inflight;         // Drop next prefetch result (flush during in-flight)
reg [31:0] pf_fetch_addr;            // Next LINEAR cache-line address to prefetch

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
`ifdef P2I_CORE_FAST
// P2i Lab (qcap): the queue copy, see "QUEUE COPY" below
reg         spec_part;               // the active entry is a copy from the queue (its owner's only)
reg  [3:0]  qcap_lo;                 // first word of the queue window (pointer form of pf_wptr)
logic [1:0][7:0] qcap_tag;           // the line each queue half holds, linear bits 11:4
reg  [1:0]  qcap_dirty;              // a store may have changed that half's line since its fill
reg         qcap_seq_poison;         // such a store came for the fetch now requested / in flight
reg         qcap_st1_v, qcap_st2_v;  // the stores of the last two clocks: valid,
reg  [7:0]  qcap_st1_l, qcap_st2_l;  //   line bits 11:4,
reg         qcap_st1_x, qcap_st2_x;  //   first byte at offset 13-15 (may cross into the next line)
`else
wire        spec_part = 1'b0;
`endif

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
wire [7:0] st_pl = spec_store_linear[11:4];
wire       st_px = (spec_store_linear[3:0] >= 4'd13);
// a store (valid v, in-page line l, may cross x) that may have written the line with bits 'line'
function automatic logic st_hits(input logic v, input logic [7:0] l, input logic x,
                                 input logic [7:0] line);
    st_hits = v && ((l == line) || (x && (l == line - 8'd1)));
endfunction
wire spec_store_hit = speckill_old_sim
    ? (spec_store_valid && (spec_addr == spec_store_linear[31:4]))
    : st_hits(spec_store_valid, st_pl, st_px, spec_addr[11:4]);
wire spec_kill = spec_global_kill || spec_store_hit;
wire spec_b_store_hit = speckill_old_sim
    ? (spec_store_valid && (spec_b_addr == spec_store_linear[31:4]))
    : st_hits(spec_store_valid, st_pl, st_px, spec_b_addr[11:4]);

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
assign k1q_avail = d1_avail(pf_rptr, pf_wptr, pf_byte_offset, k1p_word, k1p_boff);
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
        if (k1q_avail !== p2i_avail_old_live)
            $fatal(1, "P2I AVAIL MISMATCH: avail %0d old %0d (rptr %0d.%0d wptr %0d d1 %0d.%0d)",
                   k1q_avail, p2i_avail_old_live, pf_rptr, pf_byte_offset, pf_wptr,
                   k1p_word, k1p_boff);
        if (p2i_avail_old(pf_rptr, pf_wptr, pf_byte_offset, k1p_word, k1p_boff) !==
            p2i_avail_old_live)
            $fatal(1, "P2I AVAIL MISMATCH: self-test reference %0d, old lines %0d (rptr %0d.%0d wptr %0d d1 %0d.%0d)",
                   p2i_avail_old(pf_rptr, pf_wptr, pf_byte_offset, k1p_word, k1p_boff),
                   p2i_avail_old_live, pf_rptr, pf_byte_offset, pf_wptr, k1p_word, k1p_boff);
    end
// synthesis translate_on

// D2 literal window: pop_cursor + k2p_off, over REGISTERED queue words.
wire [5:0] k2p_sum  = {4'b0000, pf_byte_offset} + {1'b0, k2p_off};
wire [3:0] k2p_word = pf_rptr + {1'b0, k2p_sum[4:2]};
wire [31:0] k2p_word_cur = prefetch_queue[ptr_idx(k2p_word)];
wire [31:0] k2p_word_nxt = prefetch_queue[ptr_idx(k2p_word + 4'd1)];
assign k2q =
    k2p_sum[1:0] == 2'd0 ? k2p_word_cur :
    k2p_sum[1:0] == 2'd1 ? {k2p_word_nxt[7:0],  k2p_word_cur[31:8]} :
    k2p_sum[1:0] == 2'd2 ? {k2p_word_nxt[15:0], k2p_word_cur[31:16]} :
                           {k2p_word_nxt[23:0], k2p_word_cur[31:24]};
wire [6:0] k2q_avail_s = {1'b0, pf_byte_count} - {2'b00, k2p_off};
assign k2q_avail = k2q_avail_s[6] ? 6'd0 : k2q_avail_s[5:0];

wire pf_inflight = (pf_req_toggle != pf_ack_toggle);

reg pf_ack_prev;
wire pf_ack_edge = (pf_ack_toggle != pf_ack_prev);

wire [2:0] fetch_write_words = 3'd4 - {1'b0, pf_fetch_word_start};
// A spec-fetch response goes to the spec buffer, never the queue.
wire good_ack = pf_ack_edge && !pf_drop_inflight && !pf_fault && !spec_inflight;
wire [4:0] pf_words_after_ack =
    {1'b0, pf_word_count} + (good_ack ? {2'b00, fetch_write_words} : 5'd0);
wire pf_has_line_space = (pf_words_after_ack <= 5'd4);

// P2i Lab: halt_ind_xfer holds the sequential fetch as halt_speculative does (seed_now with it).
// The fetch at the flush (pf_can_fetch_after_flush) and the queued redirect are not held: the
// target of the CALL / JMP r/m is fetched as before.
wire pf_can_fetch = pf_has_line_space && !pf_suspended && !pf_suspend &&
                    !q_flush && !pf_inflight && !halt_speculative && !halt_ind_xfer;
wire pf_can_fetch_after_flush = q_flush && !pf_suspend && !pf_inflight;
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
assign ifetch_fault_code = pf_fault_code_r;
assign ifetch_fault_addr = pf_fault_addr_r;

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
                      spec_addr_eq && !spec_part;   // P2i Lab (qcap): a copy is its owner's only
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
// P2i Lab (qcap), Fast core only, 2026-12-05: QUEUE COPY. A relative branch (Jcc, JMP, CALL rel)
// whose target is still in the prefetch queue takes its target line from the queue instead of
// fetching it: in the branch's request clock (spec_req, the branch complete in D2) the queue half
// (one line image) that holds the target is copied into the active spec entry, and the branch's
// taken flush seeds the queue from it as from a fetched line (spec_flush_hit). A taken branch
// whose line would miss the buffer then costs the 3 clocks of a hit instead of 4 or more, and the
// fetch port stays with the sequential prefetch.
// - The copy is its owner's only (spec_part): never matched by a later request, never moved to
//   the victim. The branch that asked owns it through pf_spec_owner_r as it owns a fetched line;
//   spec_addr / spec_off are the requested target's (SPEC OWNER MISMATCH checks them).
// - Position: the pop cursor {pf_rptr, pf_byte_offset} is the D2 branch's first byte (pop_now is
//   i_issue) and pop_len its length, so P = cursor + pop_len is its fall-through and P + d its
//   target. A queue slot holds line word j at {half, j}, so a position's bits 3:0 are the byte's
//   linear address bits. The window [4 * qcap_lo, 4 * pf_wptr) holds the bytes fetched since the
//   last flush, at most 8 words (a fill that would make it longer moves qcap_lo); the target must
//   be in it: 0 <= P + d - 4 * qcap_lo < 4 * (pf_wptr - qcap_lo), with -32 <= d <= 31 and no
//   16-bit wrap of the new IP (qcap_nowrap). pf_wptr is on a half boundary whenever the window is
//   not empty, so the target's word and the rest of its half are in the window.
// - Stores: a half is dirty after a store to its line or one that may cross into it (first byte at
//   offset 13-15 of the line before), compared on the in-page bits 11:4, so a store through a
//   linear alias of the page counts too. A fill is dirty if such a store came while its fetch was
//   in flight or in the two clocks before its request (qcap_seq_poison, qcap_st1 / qcap_st2). A
//   snoop, a CR3 / CR0 write (spec_global_kill) or an INVLPG (qcap_kill) makes both halves dirty.
//   No copy from a window with a dirty half, nor in a clock with a store or a kill; after the
//   copy, spec_kill and qcap_part_kill end it.
// Checked in simulation, "P2I QCAP MISMATCH": the window bookkeeping and, at a flush seeded from a
// copy, the copy's position against the flush address (end of this file); the copied words
// against memory (z486.sv, beside the SMC mirror). Switches: +p2i_qcap_off (no copy: the old
// rule), +p2i_qcap_breakdirty (broken on purpose: dirty halves are copied), +p2i_qcap_breakwin
// (broken on purpose: the window's lower bound is not tested), +p2i_qcap_stats.
logic qcap_off_sim = 1'b0;
logic qcap_breakdirty_sim = 1'b0;
logic qcap_breakwin_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_qcap_off")) qcap_off_sim = 1'b1;
initial if ($test$plusargs("p2i_qcap_breakdirty")) qcap_breakdirty_sim = 1'b1;   // broken on purpose
initial if ($test$plusargs("p2i_qcap_breakwin")) qcap_breakwin_sim = 1'b1;       // broken on purpose
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire [5:0] qcap_pft   = {pf_rptr, pf_byte_offset} + {1'b0, pop_len};  // the fall-through position
wire [5:0] qcap_a     = qcap_pft - {qcap_lo, 2'b00};                   // its offset in the window
wire [3:0] qcap_wl    = pf_wptr - qcap_lo;                             // window length, words
wire [6:0] qcap_al    = {1'b0, qcap_a} - {1'b0, qcap_wl, 2'b00};       // offset - length (<= 0)
wire [6:0] qcap_d7    = {spec_cmp_disp[5], spec_cmp_disp[5:0]};        // d (-32..31 if qcap_small)
wire [6:0] qcap_lo_s  = {1'b0, qcap_a} + qcap_d7;                      // sign clear: not before the window
wire [6:0] qcap_hi_s  = qcap_al + qcap_d7;                             // sign set: before its end
wire [5:0] qcap_t     = qcap_pft + spec_cmp_disp[5:0];                 // the target position
wire       qcap_half  = qcap_t[4];
wire       qcap_win   = (!qcap_lo_s[6] || qcap_breakwin_sim) && qcap_hi_s[6];
wire       qcap_small = (spec_cmp_disp[15:5] == {11{spec_cmp_disp[5]}}) &&
                        (!spec_cmp_d32 || (spec_cmp_disp[31:16] == {16{spec_cmp_disp[5]}}));
// 16-bit operand: the new IP is el + d with no wrap (el = EIP + length, below 64K)
wire       qcap_nowrap = spec_cmp_d32 ||
                         ((spec_cmp_el[31:16] == 16'h0000) && (spec_cmp_zc[16] == spec_cmp_disp[15]));
wire       qcap_kill_all = spec_global_kill || qcap_kill;
wire [1:0] qcap_st_hit = {st_hits(spec_store_valid, st_pl, st_px, qcap_tag[1]),
                          st_hits(spec_store_valid, st_pl, st_px, qcap_tag[0])};
// a store to the line now requested or in flight (pf_linear_addr), this clock or the last two
wire       qcap_seq_hit = qcap_kill_all ||
                          st_hits(spec_store_valid, st_pl, st_px, pf_linear_addr[11:4]) ||
                          st_hits(qcap_st1_v, qcap_st1_l, qcap_st1_x, pf_linear_addr[11:4]) ||
                          st_hits(qcap_st2_v, qcap_st2_l, qcap_st2_x, pf_linear_addr[11:4]);
wire [3:0] qcap_wm1   = pf_wptr - 4'd1;
wire [1:0] qcap_inwin = (pf_wptr == qcap_lo) ? 2'b00
                      : ((2'b01 << qcap_lo[2]) | (2'b01 << qcap_wm1[2]));
wire       qcap_clean = ((qcap_dirty & qcap_inwin) == 2'b00) || qcap_breakdirty_sim;
wire       qcap_take  = !qcap_off_sim && spec_req && !q_flush && !spec_match_now &&
                        !spec_b_match && !spec_inflight && !spec_cmp_ret && qcap_small &&
                        qcap_nowrap && qcap_win && qcap_clean && !spec_store_valid &&
                        !qcap_kill_all;
wire [127:0] qcap_line = qcap_half
    ? {prefetch_queue[7], prefetch_queue[6], prefetch_queue[5], prefetch_queue[4]}
    : {prefetch_queue[3], prefetch_queue[2], prefetch_queue[1], prefetch_queue[0]};
// after the copy: an INVLPG ends it (a store that may reach its line: spec_kill)
wire       qcap_part_kill = spec_part && qcap_kill;
`else
wire       qcap_take = 1'b0;
`endif
`ifdef P2I_CORE_FAST
// P2i Lab (bjh): the linear bits 7:2 of the D1 cursor's dword (the Jcc's opcode at its handoff): the
// line bits 7:4 of the queue half it reads (qcap_tag) and its word in that line (the queue slots are
// line-aligned). Registers only. A stale tag only gives a wrong hint (timing, never what executes).
assign bjh_ridx = {qcap_tag[k1p_word[2]][3:0], k1p_word[1:0]};
`endif
wire spec_b_move = spec_req && !q_flush && !spec_match_now && !spec_inflight_match &&
                   !spec_b_match && spec_valid && !spec_poison && !spec_inflight &&
                   !spec_part;   // P2i Lab (qcap): a copy is not moved to the victim
wire spec_want   = ((spec_req && !spec_match_now && !spec_b_match && !spec_inflight_match) ||
                    spec_pend) && !qcap_take;   // P2i Lab (qcap): a copy needs no fetch
wire spec_launch = spec_want && !pf_inflight && !q_flush && !pf_suspend &&
                   !pf_redirect_queued && !pf_drop_inflight;
wire spec_line_match   = spec_valid && !spec_poison && spec_owner;
wire spec_adopt        = spec_inflight && !spec_poison && !pf_ack_edge && spec_owner;
wire spec_data_now     = spec_inflight && !spec_poison && pf_ack_edge && !pf_fault &&
                         spec_owner;
wire spec_flush_hit    = q_flush && (spec_line_match || spec_data_now);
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
// An unaligned seed starts from an empty queue; this delta moves every cursor
// onto the seed word's slot.
wire [3:0] seed_delta = {pf_wptr[3:2], pf_fetch_addr[3:2]} - pf_wptr;
wire [127:0] spec_hit_line = spec_data_now ? pf_rdata : spec_line;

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
        queue_fl[32*k +: 32] = prefetch_queue[k];
    end
    if (good_ack)
        for (int j = 0; j < 4; j++)
            if (2'(j) >= pf_fetch_word_start)
                queue_nf[{pf_wptr[2], 2'(j), 5'b0} +: 32] = line_word(pf_rdata, 2'(j));
    for (int j = 0; j < 4; j++)
        if (2'(j) >= spec_off[3:2])
            queue_fl[32*j +: 32] = line_word(spec_hit_line, 2'(j));
end

logic [3:0]  rptr_next;
logic [3:0]  wptr_next;
logic [1:0]  byte_offset_next;
logic [3:0]  k1p_word_next;
logic [1:0]  k1p_boff_next;
logic [31:0] queue_next [7:0];

always_comb begin
    rptr_next = pf_rptr;
    wptr_next = pf_wptr;
    byte_offset_next = pf_byte_offset;
    // P2i Lab (k1cur): k1p_word_next and k1p_boff_next are assigned below the presel nodes
    // The queue words come from the two next-queue views above: the fill
    // without a flush, the seeded target line on a flush that hits it.
    for (int k = 0; k < 8; k++)
        queue_next[k] = q_flush ? (spec_flush_hit ? queue_fl[32*k +: 32] : prefetch_queue[k])
                                : queue_nf[32*k +: 32];

    if (pop_now) begin
        byte_offset_next = byte_advance[1:0];
        rptr_next = pf_rptr + byte_advance[5:2];
    end

    // Queue slots are aligned to line words: line word j always lands in
    // slot {half, j}. After a flush the pointers start at the target's word
    // within the line (see below), so a fill needs no per-slot word mux.
    if (fill_commit)
        wptr_next = pf_wptr + {1'b0, fetch_write_words};

    if (q_flush) begin
        rptr_next = {2'b00, flush_word};
        wptr_next = {2'b00, flush_word};
        byte_offset_next = k1pj_boff;
        // A hit seeds the queue from the buffered target line (queue_fl):
        // all placement selects come from the LATCHED spec_off.
        if (spec_flush_hit)
            wptr_next = 4'd4;
    end

    if (seed_now) begin
        // The queue is empty: rebase the pointers onto the seed word so the
        // aligned fill places it at the pop cursor.
        rptr_next = pf_rptr + seed_delta;
        wptr_next = pf_wptr + seed_delta;
        byte_offset_next = pf_fetch_addr[1:0];
    end
end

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
    if (q_flush)
        $display("%0t PF flush addr=%08x hit=%b adopt=%b padopt=%b datanow=%b specv=%b specinfl=%b pfinfl=%b ack=%b off=%h",
                 $time, pf_flush_addr, spec_flush_hit, spec_adopt, spec_pend_adopt, spec_data_now,
                 spec_valid, spec_inflight, pf_inflight, pf_ack_edge, spec_off);
    if (fill_commit)
        $display("%0t PF fill wptr=%h ws=%h data0=%08x (fetch=%08x)",
                 $time, pf_wptr, pf_fetch_word_start, pf_rdata[31:0], pf_fetch_addr);
    if (spec_req)
        $display("%0t PF specreq lin=%08x match=%b (specaddr=%07x0 v=%b)",
                 $time, spec_linear, spec_match_now, spec_addr, spec_valid);
    if (spec_launch)
        $display("%0t PF speclaunch tgt=%08x", $time,
                 (spec_req && !q_flush) ? spec_linear : spec_pend_addr);
    if (pf_ack_edge)
        $display("%0t PF ack drop=%b fault=%b specinfl=%b adopted=%b data0=%08x",
                 $time, pf_drop_inflight, pf_fault, spec_inflight, spec_adopted_r, pf_rdata[31:0]);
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
wire [63:0] k1q_flush_next = d1_window(queue_fl, {2'b00, spec_off[3:2]}, spec_off[1:0]);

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
wire [3:0] pre_sum1  = {2'b00, k1p_boff} + 4'd1;
wire [3:0] pre_sumh  = {2'b00, k1p_boff} + k1p_pre_hadv;
wire [3:0] pre_word1 = k1p_word + {2'b00, pre_sum1[3:2]};
wire [3:0] pre_wordh = k1p_word + {2'b00, pre_sumh[3:2]};
wire [3:0] pre_words = k1p_word + seed_delta;
// P2i Lab (timing study 8, posdup): two kept copies of the position's final select: the main
// one for the 64-bit windows, a private one (rom_pre_*) for the ROM-byte selects of grpsrc (q0,
// q1, r0, r1 and the fill tests), so that the main copy's large net is not on their path. Both
// kept, so that Quartus does not fold one into the other. Check POSDUP below.
`Z486_KEEP_NODE wire [3:0] k1p_preread_word = seed_now ? pre_words : k1p_pre_one ? pre_word1 :
                                              k1p_pre_hand ? pre_wordh : k1p_word;
`Z486_KEEP_NODE wire [1:0] k1p_preread_boff = seed_now ? pf_fetch_addr[1:0] :
                                              k1p_pre_one ? pre_sum1[1:0] :
                                              k1p_pre_hand ? pre_sumh[1:0] : k1p_boff;
`Z486_KEEP_NODE wire [3:0] rom_pre_word = seed_now ? pre_words : k1p_pre_one ? pre_word1 :
                                          k1p_pre_hand ? pre_wordh : k1p_word;
`Z486_KEEP_NODE wire [1:0] rom_pre_boff = seed_now ? pf_fetch_addr[1:0] :
                                          k1p_pre_one ? pre_sum1[1:0] :
                                          k1p_pre_hand ? pre_sumh[1:0] : k1p_boff;
// P2i Lab (k1cur, 2026-12-06): the D1 cursor's next position (k1p_word, k1p_boff) with the D1
// window's K1QEQ select. It added k1p_adv to the cursor, and k1p_adv carries i_issue through
// d1_handoff (pb_load): the slim build zj-s1's -5.861 ns paths ran from the fast read's valid
// through the D-cache's VIPT resolve, the issue, pb_load and the two cursor adders into k1p_word.
// Without a flush the cursor moves to the preread position (k1p_preread_word / k1p_preread_boff,
// the presel nodes, a seed included) unless D2 holds the handoff (k1p_hold_req && !i_issue,
// where k1p_adv is 0, see K1QEQ) and the cursor stays; a flush puts it on the flush word and
// byte (a seed needs !q_flush). Both cofactors of i_issue are kept as nodes and i_issue selects
// last, as for k1q_next. Check "P2I K1CUR" (simulation, below): in every clock the position
// equals the old adder form. +p2i_k1cur_break=1 / 2 (simulation only, broken versions the check
// stops): a held handoff takes the preread position / a flush without issue is ignored.
logic [3:0] k1cur_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_k1cur_break=%d", k1cur_break_sim)) k1cur_break_sim = 4'd0;
// synthesis translate_on
wire k1cur_hold = k1p_hold_req && (k1cur_break_sim != 4'd1);
wire k1cur_fl   = q_flush && (k1cur_break_sim != 4'd2);
`Z486_KEEP_NODE wire [3:0] k1p_word_n_iss = q_flush ? {2'b00, flush_word} : k1p_preread_word;
`Z486_KEEP_NODE wire [1:0] k1p_boff_n_iss = q_flush ? k1pj_boff : k1p_preread_boff;
`Z486_KEEP_NODE wire [3:0] k1p_word_n_hld = k1cur_fl ? {2'b00, flush_word} :
                                            k1cur_hold ? k1p_word : k1p_preread_word;
`Z486_KEEP_NODE wire [1:0] k1p_boff_n_hld = k1cur_fl ? k1pj_boff :
                                            k1cur_hold ? k1p_boff : k1p_preread_boff;
assign k1p_word_next = i_issue ? k1p_word_n_iss : k1p_word_n_hld;
assign k1p_boff_next = i_issue ? k1p_boff_n_iss : k1p_boff_n_hld;
// synthesis translate_off
logic [3:0] p2i_k1cur_word_old;
logic [1:0] p2i_k1cur_boff_old;
always_comb begin
    p2i_k1cur_word_old = k1p_word + {2'b00, k1p_sum[3:2]};
    p2i_k1cur_boff_old = k1p_sum[1:0];
    if (q_flush) begin
        p2i_k1cur_word_old = {2'b00, flush_word};
        p2i_k1cur_boff_old = k1pj_boff;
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
// P2i Lab: POSDUP check (posdup), every clock edge out of reset: the two copies are equal.
always @(posedge clk)
    if (reset_n && (^{k1p_preread_word, k1p_preread_boff} !== 1'bx) &&
        ({rom_pre_word, rom_pre_boff} !== {k1p_preread_word, k1p_preread_boff}))
        $fatal(1, "P2I POSDUP MISMATCH: rom %0d.%0d main %0d.%0d (seed %b one %b hand %b)",
               rom_pre_word, rom_pre_boff, k1p_preread_word, k1p_preread_boff, seed_now,
               k1p_pre_one, k1p_pre_hand);
// synthesis translate_on
// synthesis translate_off
// P2i Lab: PRESEL check (presel), every clock edge out of reset: the decoder's three cases must
// give k1p_preread_adv, a seed must have a zero advance, and the position must be the old adder
// form's. Combinational identities on the current signals.
logic [3:0] p2i_preread_word_old;
logic [1:0] p2i_preread_boff_old;
always_comb begin
    p2i_preread_word_old = k1p_word + {2'b00, k1p_preread_sum[3:2]};
    p2i_preread_boff_old = k1p_preread_sum[1:0];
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
wire [4:0] pre_p0 = {rom_pre_word[2:0], rom_pre_boff};   // P2i Lab (posdup): the private copy
wire [4:0] pre_p1 = pre_p0 + 5'd1;
logic [255:0] pq_flat;
always_comb for (int k = 0; k < 8; k++) pq_flat[32*k +: 32] = prefetch_queue[k];
`Z486_KEEP_NODE wire [7:0] pre_b0_q = pq_flat[{pre_p0, 3'b000} +: 8];
`Z486_KEEP_NODE wire [7:0] pre_b0_r = pf_rdata[{pre_p0[3:0], 3'b000} +: 8];
`Z486_KEEP_NODE wire [7:0] pre_b1_q = pq_flat[{pre_p1, 3'b000} +: 8];
`Z486_KEEP_NODE wire [7:0] pre_b1_r = pf_rdata[{pre_p1[3:0], 3'b000} +: 8];
wire pre_b0_f = good_ack && (pre_p0[4] == pf_wptr[2]) && (pre_p0[3:2] >= pf_fetch_word_start);
wire pre_b1_f = good_ack && (pre_p1[4] == pf_wptr[2]) && (pre_p1[3:2] >= pf_fetch_word_start);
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
wire [4:0] pre_pm = {k1p_preread_word[2:0], k1p_preread_boff};
wire [47:0] pre_hi_nf;
genvar gk;
generate for (gk = 2; gk < 8; gk++) begin : g_pre_hi
    wire [4:0] pk = pre_pm + 5'(gk);
    `Z486_KEEP_NODE wire [7:0] bq = pq_flat[{pk, 3'b000} +: 8];
    `Z486_KEEP_NODE wire [7:0] br = pf_rdata[{pk[3:0], 3'b000} +: 8];
    wire bf = good_ack && (pk[4] == pf_wptr[2]) && (pk[3:2] >= pf_fetch_word_start) &&
              (m7_break_sim != 3'(gk));
    assign pre_hi_nf[8*(gk-2) +: 8] = bf ? br : bq;
end endgenerate
wire [63:0] k1q_preread_nf = {pre_hi_nf,
                              pre_b1_f ? pre_b1_r : pre_b1_q,
                              pre_b0_f ? pre_b0_r : pre_b0_q};
assign k1q_pre_b0_q = pre_b0_q;
assign k1q_pre_b0_r = pre_b0_r;
assign k1q_pre_b0_f = pre_b0_f;
assign k1q_pre_lo = pre_b1_f ? {pre_b1_r[5:3], (pre_b1_r[7:6] != 2'b11)}
                             : {pre_b1_q[5:3], (pre_b1_q[7:6] != 2'b11)};
wire [63:0] k1q_preread_next = q_flush ? k1q_flush_next : k1q_preread_nf;
assign k1q_early = k1q_preread_next;
// P2i Lab: the flush view before the q_flush select, for the decoder's group ROM port B
// (opcode and ModR/M bytes only).
assign k1q_early_fl = k1q_flush_next[15:0];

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
wire [4:0] hld_p = {k1p_word[2:0], k1p_boff};
wire [63:0] k1q_hold_nf;
genvar gh;
generate for (gh = 0; gh < 8; gh++) begin : g_hold
    wire [4:0] pk = hld_p + 5'(gh);
    `Z486_KEEP_NODE wire [7:0] br = pf_rdata[{pk[3:0], 3'b000} +: 8];
    wire bf = good_ack && (pk[4] == pf_wptr[2]) && (pk[3:2] >= pf_fetch_word_start) &&
              (m8_break_sim != 4'(gh));
    assign k1q_hold_nf[8*gh +: 8] = bf ? br : k1q[8*gh +: 8];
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
`Z486_KEEP_NODE wire [63:0] k1q_next_iss = q_flush ? k1q_flush_next : k1q_preread_nf;
`Z486_KEEP_NODE wire [63:0] k1q_next_hld = q_flush ? k1q_flush_next :
                                           k1p_hold_req ? k1q_hold_nf : k1q_preread_nf;
wire [63:0] k1q_next = i_issue ? k1q_next_iss : k1q_next_hld;
// synthesis translate_off
// P2i Lab: the old select and the old window, kept here only, for the K1QEQ check (in the
// check block below, ahead of the D1 window checks).
wire        p2i_k1qeq_take_old = (k1p_adv == k1p_preread_adv);
wire [63:0] p2i_k1qeq_next_old = q_flush ? k1q_flush_next :
                                 p2i_k1qeq_take_old ? k1q_preread_nf : k1q_hold_next;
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
    ref_preread_word = k1p_word + {2'b00, k1p_preread_sum[3:2]};
    ref_preread_boff = k1p_preread_sum[1:0];
    if (q_flush) begin
        ref_preread_word = {2'b00, flush_word};
        ref_preread_boff = k1pj_boff;
    end else if (seed_now) begin
        ref_preread_word = ref_preread_word + seed_delta;
        ref_preread_boff = pf_fetch_addr[1:0];
    end
end
logic [255:0] queue_next_packed;
always_comb for (int k = 0; k < 8; k++) queue_next_packed[32*k +: 32] = queue_next[k];
wire [63:0] k1q_early_reference = d1_window(queue_next_packed, ref_preread_word, ref_preread_boff);
// A flush that misses the buffered line leaves an empty queue: no window is
// read until the refill, so only that case may differ.
wire k1q_window_dont_care = q_flush && !spec_flush_hit;
// P2i Lab (M8): the window at the D1 cursor over the registered queue, for the M8 check; coverage
// counts the edges where the hold window is selected and takes at least one new fill byte (the
// case +p2i_m8_break=K can break).
wire [63:0] p2i_m8_k1q_ref = d1_window(pq_flat, k1p_word, k1p_boff);
integer p2i_m8_fill_n = 0;
always @(posedge clk)
    if (reset_n && !q_flush && (k1p_hold_req === 1'b1) && !i_issue && (k1q_hold_next != k1q))
        p2i_m8_fill_n <= p2i_m8_fill_n + 1;
final $display("[prefetch] m8 coverage: hold edges whose window takes new fill bytes %0d", p2i_m8_fill_n);
always_ff @(posedge clk) begin
    // P2i Lab: GRPSRC check (grpsrc), every clock edge out of reset, first in this block: the
    // no-flush preread window by source (bytes 0-1 since grpsrc, bytes 2-7 since M7) and the
    // group ROM ModR/M bits must be the old window's over queue_nf. A combinational identity on
    // the current signals.
    if (reset_n && (^{k1q_preread_win, k1q_preread_nf, k1q_pre_lo} !== 1'bx) &&
        ((k1q_preread_nf !== k1q_preread_win) ||
         (k1q_pre_lo !== {k1q_preread_win[13:11], (k1q_preread_win[15:14] != 2'b11)})))
        $fatal(1, "P2I GRPSRC MISMATCH: bytes %h old %h lo %h (p %0d f %b%b ack %b wptr %0d start %0d)",
               k1q_preread_nf, k1q_preread_win, k1q_pre_lo, pre_p0,
               pre_b0_f, pre_b1_f, good_ack, pf_wptr, pf_fetch_word_start);
    // P2i Lab: M8 check (m8), every clock edge out of reset where k1p_hold_req is set, ahead of
    // K1QEQ (which also sees a broken hold window when it is selected): k1q is the window at the
    // D1 cursor over the queue, and the hold window by source is the old window over queue_nf.
    if (reset_n && (k1p_hold_req === 1'b1) && (k1q !== p2i_m8_k1q_ref))
        $fatal(1, "P2I M8: k1q %h, the window over the queue %h (p %0d)", k1q, p2i_m8_k1q_ref, hld_p);
    if (reset_n && (k1p_hold_req === 1'b1) && (k1q_hold_nf !== k1q_hold_next))
        $fatal(1, "P2I M8: hold window %h, old %h (p %0d ack %b wptr %0d start %0d)",
               k1q_hold_nf, k1q_hold_next, hld_p, good_ack, pf_wptr, pf_fetch_word_start);
    // P2i Lab: K1QEQ check, every clock edge out of reset, first in this block so that a
    // broken select is reported before the window reference sees it. Both are combinational
    // identities on the current signals (no start-up delay; testbench writes cannot upset
    // them): the decoder's hold term with i_issue gives the old select, and k1q_next is the
    // old 64-bit window. The X guard only matters to a 4-state simulator.
    if (reset_n && p2i_k1qeq_known && ((!k1p_hold_req || i_issue) !== p2i_k1qeq_take_old))
        $fatal(1, "P2I K1QEQ MISMATCH: select hold_req %b issue %b, old (adv %0d == preread %0d) %b",
               k1p_hold_req, i_issue, k1p_adv, k1p_preread_adv, p2i_k1qeq_take_old);
    if (reset_n && p2i_k1qeq_known && (k1q_next !== p2i_k1qeq_next_old))
        $fatal(1, "P2I K1QEQ MISMATCH: window %h old %h (flush %b hold_req %b issue %b adv %0d preread %0d)",
               k1q_next, p2i_k1qeq_next_old, q_flush, k1p_hold_req, i_issue,
               k1p_adv, k1p_preread_adv);
    if (reset_n && !k1q_window_dont_care && (k1q_next !== k1q_reference))
        $fatal(1, "PF D1 WINDOW MISMATCH: selected=%h reference=%h",
               k1q_next, k1q_reference);
    if (reset_n && !k1q_window_dont_care && (k1q_early !== k1q_early_reference))
        $fatal(1, "PF D1 EARLY WINDOW MISMATCH: selected=%h reference=%h",
               k1q_early, k1q_early_reference);
    if (reset_n && k1q_window_dont_care && (wptr_next != rptr_next))
        $fatal(1, "PF: a flush missing the buffered line left queue words (rptr %0d wptr %0d)",
               rptr_next, wptr_next);
end
// synthesis translate_on

// Keep the queue/decoder boundary physical. Quartus retiming this register
// turns an icache response into a same-cycle cache -> aligner -> D1 PLA path.
`Z486_KEEP reg [63:0] k1q_r;
assign k1q = k1q_r;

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
        pf_fault_addr_r <= 32'h0;
        pf_drop_inflight <= 1'b0;
        pf_fetch_addr <= 32'hFFFF_FFF0;  // Reset vector, cache-line aligned
        pf_req_toggle <= 1'b0;
        pf_linear_addr <= 32'h0;
        pf_redirect_queued <= 1'b0;
        pf_ack_prev <= 1'b0;
        k1q_r <= 64'h0;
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
`ifdef P2I_CORE_FAST
        spec_part <= 1'b0;
`endif
    end else begin
        pf_ack_prev <= pf_ack_toggle;
        ifetch_fault <= 1'b0;

        pf_rptr <= rptr_next;
        pf_wptr <= wptr_next;
        pf_byte_offset <= byte_offset_next;
        k1p_word <= k1p_word_next;
        k1p_boff <= k1p_boff_next;
        k1q_r <= k1q_next;
        for (int k = 0; k < 8; k++)
            prefetch_queue[k] <= queue_next[k];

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
`ifdef P2I_CORE_FAST
                spec_part      <= 1'b0;
`endif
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
                spec_valid <= !pf_fault && !spec_poison;
            end else if (spec_adopted_r && !pf_drop_inflight && !pf_fault) begin
                // Adopted post-flush fill arriving: it fills the queue as
                // usual (fill_commit), AND populates the buffer for the
                // loop's next iteration (re-own via spec_match_now, no
                // refetch).  Faults/drops fall through to the branch below.
                spec_line  <= pf_rdata;
                spec_valid <= !spec_poison;
                pf_fetch_addr <= pf_fetch_addr + 32'd16;
                pf_fetch_word_start <= 2'd0;
            end else if (pf_drop_inflight || pf_fault) begin
                pf_drop_inflight <= 1'b0;
                pf_redirect_queued <= 1'b0;
                if (pf_fault && !pf_drop_inflight) begin
                    pf_suspended <= 1'b1;
                    pf_fault_code_r <= pf_fault_code;
                    pf_fault_addr_r <= pf_fault_addr;
                end
            end else begin
                pf_fetch_addr <= pf_fetch_addr + 32'd16;
                pf_fetch_word_start <= 2'd0;
            end
        end

        if (pf_suspended && !pf_fault_reported && fetch_blocked && !q_flush) begin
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
                spec_b_valid <= spec_valid && !spec_poison && !spec_part;   // P2i Lab (qcap): a copy is dropped
`ifdef P2I_CORE_FAST
                spec_part <= 1'b0;
            end else if (qcap_take) begin
                // P2i Lab (qcap): the target is in the queue: copy its half, no fetch. The line it
                // replaces moves to the victim as on a miss (a copy is dropped).
                if (spec_valid && !spec_poison && !spec_part) begin
                    spec_b_addr <= spec_addr;
                    spec_b_line <= spec_line;
                    spec_b_valid <= 1'b1;
                end
                spec_addr <= spec_linear[31:4];
                spec_off <= spec_linear[3:0];
                spec_line <= qcap_line;
                spec_valid <= 1'b1;
                spec_poison <= 1'b0;
                spec_part <= 1'b1;
                spec_pend <= 1'b0;
`endif
            end else begin
                // Keep the line being replaced as the victim.
                if (spec_valid && !spec_poison && !spec_inflight && !spec_part) begin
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
`ifdef P2I_CORE_FAST
        // P2i Lab (qcap): an INVLPG ends a copy too
        if (qcap_part_kill)
            spec_valid <= 1'b0;
`endif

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
`ifdef P2I_CORE_FAST
            spec_part <= 1'b0;
`endif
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

`ifdef P2I_CORE_FAST
// P2i Lab (qcap): the window start, the halves' lines (bits 11:4) and dirty marks, the stores of
// the last two clocks. The fetch whose line fills the queue next is requested at a spec_launch, a
// sequential launch or a flush (not one that adopts the target fetch in flight: that one keeps its
// marks from its spec_launch); a store from two clocks before that request on counts against it
// (it may miss the I-cache read).
wire [3:0] qcap_fill_span = wptr_next - qcap_lo;
wire       qcap_new_fetch = spec_launch || pf_can_fetch || (q_flush && !spec_adopt);
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        qcap_lo <= 4'h0;
        qcap_tag <= '0;
        qcap_dirty <= 2'b11;
        qcap_seq_poison <= 1'b1;
        qcap_st1_v <= 1'b0;
        qcap_st1_l <= 8'h00;
        qcap_st1_x <= 1'b0;
        qcap_st2_v <= 1'b0;
        qcap_st2_l <= 8'h00;
        qcap_st2_x <= 1'b0;
    end else begin
        qcap_st1_v <= spec_store_valid;
        qcap_st1_l <= st_pl;
        qcap_st1_x <= st_px;
        qcap_st2_v <= qcap_st1_v;
        qcap_st2_l <= qcap_st1_l;
        qcap_st2_x <= qcap_st1_x;
        qcap_dirty <= qcap_kill_all ? 2'b11 : (qcap_dirty | qcap_st_hit);
        if (qcap_new_fetch)
            qcap_seq_poison <= qcap_kill_all;
        else if (qcap_seq_hit)
            qcap_seq_poison <= 1'b1;
        if (q_flush) begin
            // the window restarts at the target's word (on a hit: half 0, seeded from the buffer)
            qcap_lo <= {2'b00, flush_word};
            if (spec_flush_hit) begin
                qcap_tag[0] <= spec_addr[11:4];
                qcap_dirty[0] <= qcap_kill_all ||
                                 st_hits(spec_store_valid, st_pl, st_px, spec_addr[11:4]) ||
                                 (spec_data_now && (qcap_seq_poison || qcap_seq_hit));
            end
        end else if (seed_now) begin
            qcap_lo <= wptr_next;
        end else if (fill_commit) begin
            qcap_tag[pf_wptr[2]] <= pf_fetch_addr[11:4];
            qcap_dirty[pf_wptr[2]] <= qcap_seq_poison || qcap_seq_hit;
            if (qcap_fill_span > 4'd8)
                qcap_lo <= wptr_next - 4'd8;
        end
    end
end
// synthesis translate_off
// P2I QCAP MISMATCH: (a) every clock: the window is at most 8 words and holds the pop cursor; no
// copy while an adopted fill is awaited; (c) at a flush seeded from a copy: the copy's position
// (the line the queue recorded for its half, the target's bits 3:0) must be the flush address (a
// copy used for another target). (b), the copied words against memory, is in z486.sv.
logic [1:0][27:0] p2i_qcap_ltag;       // the linear line each half holds (full address)
logic [31:0]      p2i_qcap_part_lin;   // the active copy's position, as a linear address
wire  [31:0]      p2i_qcap_tgt = {p2i_qcap_ltag[qcap_half], qcap_t[3:0]};
wire  [3:0]       p2i_qcap_rl  = pf_rptr - qcap_lo;
bit     P2I_QCAP_STATS;
initial P2I_QCAP_STATS = $test$plusargs("p2i_qcap_stats");
longint p2i_qcap_copies = 0, p2i_qcap_used = 0;
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_qcap_ltag <= '0;
        p2i_qcap_part_lin <= '0;
    end else begin
        if ((qcap_wl > 4'd8) || (p2i_qcap_rl > qcap_wl))
            $fatal(1, "P2I QCAP MISMATCH: window lo %0d pop %0d.%0d write %0d",
                   qcap_lo, pf_rptr, pf_byte_offset, pf_wptr);
        if (qcap_take && spec_adopted_r)
            $fatal(1, "P2I QCAP MISMATCH: a copy for %08x while an adopted fill is awaited", spec_linear);
        if (q_flush && spec_flush_hit && spec_part && (p2i_qcap_part_lin !== pf_flush_addr))
            $fatal(1, "P2I QCAP MISMATCH: flush to %08x seeded from a queue copy taken at %08x",
                   pf_flush_addr, p2i_qcap_part_lin);
        if (q_flush && spec_flush_hit)
            p2i_qcap_ltag[0] <= spec_addr;
        else if (fill_commit)
            p2i_qcap_ltag[pf_wptr[2]] <= pf_fetch_addr[31:4];
        if (qcap_take) begin
            p2i_qcap_part_lin <= p2i_qcap_tgt;
            p2i_qcap_copies <= p2i_qcap_copies + 1;
        end
        if (q_flush && spec_flush_hit && spec_part)
            p2i_qcap_used <= p2i_qcap_used + 1;
    end
end
final
    if (P2I_QCAP_STATS)
        $display("[P2I QCAP] queue copies %0d, taken branches seeded from a copy %0d",
                 p2i_qcap_copies, p2i_qcap_used);
// synthesis translate_on
`endif

endmodule
