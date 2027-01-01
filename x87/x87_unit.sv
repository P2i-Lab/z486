//
// Floating-Point Unit
// CPU-facing x87 top, using the 387 I/O port protocol (0xF8/0xFC)
//
module x87_unit #(
    parameter ENABLE_X87 = 0
)(
    input  logic        clk,
    input  logic        reset_n,

    input  logic        req_valid,          // Paging presents an x87 I/O cycle.
    input  logic        req_rq,             // P2i Lab (dlm): such a request stands, whether the x87 is on or not
    input  logic        req_data_port,      // 0=f8 command/status; 1=fc operand data.
    input  logic        req_write,          // Direction of the CPU-side cycle.
    input  logic [3:0]  req_be,
    input  logic [31:0] req_wdata,
    output logic        req_accepted,       // Bridge captured the request.
    output logic        req_complete,       // Bridge completed the protocol action.
    output logic        req_read_complete,
    output logic [31:0] req_rdata,

    // P2i Lab (dl, the Fast core; data_access.sv "P2i Lab (dl"): an m32 form that goes through the integer loads' pipeline
    input  logic        dl_go,              // Its double word comes in this clock: the queue takes its command,
    input  logic        dl_any,             // ...it is on its way (issued, not over),
    input  logic [31:0] dl_data,            // ...the double word, in the clock after dl_go.
    input  logic        dl_flt,             // The load before is past its segment's limit: its fault is raised in this clock.
    output logic        dl_mode,            // An m32 form issuing now may go so,
    output logic        dl_room,            // ...and the queue has a place for it.
    input  logic        direct_launch,      // Instruction issue checks the m32 overlay.
    input  logic        first_lim,          // P2i Lab (xlim): the first word of an instruction that ends beyond the code segment's limit
    input  logic        direct_candidate,   // Recipe is an eligible m32 x87 form.
    input  logic        direct_allowed,     // CR0 and runtime policy permit x87 use.
    input  logic [10:0] direct_fop,         // FOP of the executing instruction.
    input  logic        direct_reg,         // The issuing x87 form is a register form.
    input  logic        direct_store,       // ...an m32 store (FST/FSTP/FIST/FISTP m32).
    input  logic        direct_data32,      // ...in 32-bit operand size.
    input  logic        direct_m64,         // P2i Lab: the issuing x87 form is a direct m64 load.
    input  logic        load2_word,         // ...and its second wait word is current.
    input  logic        load3_word,         // P2i Lab: ...the third wait word of an m80 load.
    input  logic        load3_go,           // P2i Lab (x80): ...with no memory stall.
    input  logic        store_word,         // The store overlay's command/read word is current.
    input  logic        store_go,           // ...and its destination check completed (no memory stall).
    input  logic        direct_status,      // P2i Lab: the issuing form is FNSTSW AX,
    input  logic        status_word,        // ...and its status word is current.
    input  logic        direct_ldcw,        // P2i Lab: the issuing form is FLDCW m16 (fint: or has an m16 integer operand),
    input  logic        direct_m16,         // P2i Lab (fint): ...the latter,
    input  logic        ldcw_word,          // ...its command word is current,
    input  logic        ldcw_go,            // ...with its operand read (no memory stall).
    input  logic        direct_store64,     // P2i Lab: the issuing store form is an m64 one.
    input  logic        direct_m80,         // P2i Lab: the issuing form is FLD m80 (with direct_m64).
    input  logic        store2_word,        // ...its second read word is current,
    input  logic        store2_go,          // ...with no memory stall.
    input  logic        act_x,              // P2i Lab (x87act, below): microcode runs; and of its word, whether it runs or not:
    input  logic [3:0]  xw_x,               //   ldcw_word, status_word, store2_word, store_word
    output logic        store_opr_commit,   // The store result arrived: write OPR_R.
    output logic        store_hold,         // Hold the ROM at the store word until then.
    output logic [31:0] store_opr_data,
    // P2i Lab (st4, the Fast core): an m32 store in its three-word overlay B34 (below)
    input  logic        direct_st4,         // The issuing store entered it.
    // P2i Lab (st8, the Fast core): an m64 store in its four-word overlay B40 (below)
    input  logic        direct_st8,         // The issuing store entered it.
    input  logic        st8_fit,            // B40: its eight bytes are in one page and inside the limit.
    output logic        st8_split,          // B41: they are not: it redirects to the long overlay's second check.
    // P2i Lab (x80, the Fast core): an m80 store in its five-word overlay D40 (below; direct_st8 is given with it)
    input  logic        direct_st10,        // The issuing store entered it.
    input  logic        st10_fit,           // D40: its ten bytes are in one page and inside the limit.
    input  logic [10:0] iss_fop,            // The issuing instruction's FOP.
    input  logic        st4_exec,           // The word in execution is over (uc_exec).
    output logic        st4_void,           // The bus operation of its word is void in this cycle.
    output logic        st4_fwd,            // Its write takes st4_data, not OPR_R.
    output logic [31:0] st4_data,
    output logic        m16_commit,         // P2i Lab (fint): an m16 integer form's command word (it records the pointers).
    output logic        direct_taken,       // The issued x87 overlay went direct.
    output logic        direct_reg_taken,   // ...as a register form (no operand).
    output logic        direct_reg_go,      // P2i Lab (x87sl): ...and its command is in the bridge or goes there now.
    output logic        direct_mem_go,      // P2i Lab (x87sl): a direct m32 operand goes to x87_control now.
    output logic        direct_reg_dq,      // P2i Lab (xrr): ...the register form's command goes into the queue in this cycle.
    output logic        direct_reg_iss,     // P2i Lab (rgiss): a register form in D2 gives its command if it issues in this clock.
    output logic        direct_active,      // One direct transport owns instruction issue.
    output logic        direct_mem_req,     // Launch fault-checked demand read through paging.
    output logic        direct_iss_req,     // P2i Lab (xrd1): ...an m32 load may read its operand at its issue,
    input  logic        direct_iss_take,    // ...and the data unit's probe of it went (data_access x87_iss_taken).
    input  logic        direct_iss_fill,    // P2i Lab (x87fill): that read missed and waits for its line fill.
    input  logic        m64x_iss,           // P2i Lab (m64y, the Fast core): the issuing instruction enters at B38:
    output logic        direct_iss_wide,    // ...an m64 load reads its low double word at its issue,
    input  logic        direct_iss_xgo,     // ...which hit, and the high one is being read (data_access),
    output logic        direct_wide_fast,   // ...and the two probes of any such read overlap.
    output logic        direct_unread,      // P2i Lab (limx): its operand has not been read yet, whichever its word is.
    output logic        direct_chk,         // P2i Lab (xrd1): that operand's segment check, until it ran,
    input  logic        chk_en,             // ...which it did in a cycle with the check enabled (z486 mem_op_eligible).
    output logic        direct_stall,       // Hold retirement until control accepts the operand.
    output logic [2:0]  direct_stall_p,     // P2i Lab (stallx): the same in three parts: {a register form or the status, a store, a load}
    output logic        direct_stall_rom,   // P2i Lab (bndlast): the part of it with which the ROM moves on (no store_hold)
    // P2i Lab (m64x, the Fast core): an m64 load entered at B38 (z486.sv x87m64x_r) asks for both
    // double words in its first read (direct_wide); data_access answers with both at once
    // (wide_hit: the high one on mem_rdata, the low one on wide_lo) or with the low one alone;
    // then m64x_split tells z486.sv to redirect the load's first executing word (B38, or B39 when
    // the ROM moved on while the read waited) to the second read of the overlay 9F6.
    input  logic        m64x_entry,
    output logic        direct_wide,
    input  logic        wide_hit,
    input  logic [31:0] wide_lo,
    output logic        m64x_split,

    input  logic        mem_accepted,
    input  logic [1:0]  mem_addr_low,
    input  logic        mem_read_complete,
    input  logic        mem_servicing,
    input  logic [31:0] mem_rdata,
    // P2i Lab (xdir): its pieces, for the operand's register: the cache's answer to a request, the probe's, a fill's dword;
    input  logic [31:0] op_normal,
    input  logic        op_bus,             // P2i Lab (opnrm): that word is the bus's (op_din), not the cache's (op_cache)
    input  logic [31:0] op_din,
    input  logic [31:0] op_cache,
    input  logic [31:0] op_probe,
    input  logic [31:0] op_fill,
    input  logic [1:0]  op_sel,             // ...a read by a probe (bit 0) or its fill (bit 1) is under way: registers
    input  logic [31:0] split_rdata,
    input  logic        cancel,             // Fault, interrupt, or frontend squash.
    input  logic        cancel_x,           // P2i Lab (xcanc): the same without the flush by the word in EX itself (z486.sv)
    input  logic        cancel_o,           // P2i Lab (poplim): cancel_x without the segment's limit check
    input  logic        abort,              // P2i Lab: fault or interrupt taken, the instruction in
                                            // execution is abandoned (used by the fpu64 x87).
    input  logic [3:0]  abort_lim,          // P2i Lab (limlast): the same in its parts: the limit check's four halves,
    input  logic        abort_lim_on,       //   whether they count,
    input  logic        abort_oth,          //   the other faults and an interrupt
    input  logic        int_pending,        // P2i Lab: an interrupt (INTR with IF, NMI) is pending.
    input  logic        x87_ne,             // P2i Lab (mfx): CR0.NE (an x87 error raises #MF).

    // P2i Lab: 486 durations of the fpu64 x87, with the pacer (pace486)
    input  logic [16:0] t_rate,
    input  logic [24:0] t_credit,
    input  logic [2:0]  t_extra,
    output logic [24:0] t_take,
    output logic        t_take_v,
    output logic [24:0] t_over,
    output logic        t_over_v,
    output logic [24:0] t_lim,
    output logic        t_lim_grow,
    output logic        t_ecross,
    output logic        t_hold,
    output logic        t_wait,
    output logic        t_pend,
    output logic        t_late,

    output logic        busy_n,
    output logic        quiet,              // P2i Lab (wait1): nothing in the x87 or on its way (umx_free)
    output logic        pereq,
    output logic        error_n,
    output logic [31:0] debug_state
);

logic        queue_safe;           // Masked-exception mode permits one queued command.
wire         _unused_mfx = x87_ne; // P2i Lab (mfx): read by the fpu64 x87 only
logic        queue_safe_iss;       // P2i Lab (cwla): ...for the decisions at the issue (x87_control).
logic        direct_ready;         // x87_control can capture the direct FOP/data pair.
logic        direct_issued_r;      // Demand read has crossed the paging handshake.
logic        direct_crossing_r;    // Dword spans two naturally aligned memory words.
logic        direct_data_valid_r;  // Complete fault-checked operand is buffered.
logic [31:0] direct_data_r;        // Buffered direct m32 operand.
// P2i Lab (xdir, timing only, 2026-12-20): what the operand's register takes. mem_rdata chooses between the fill's dword, the probe's (with
// its hit), an x87 port's (never an operand) and the cache's answer, three gates in a row behind the store queue's forwarding. Which read
// is under way is in registers, and the operand counts only once the read has ended (payfree): the two late words join in the last gate.
// Check "P2I PAYFREE MISMATCH (x87)". +p2i_xdir_break (simulation only, a broken version for it): the probe's read takes the request's word.
logic xdir_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xdir_break")) xdir_break_sim = 1'b1;
// synthesis translate_on
wire op_s_prb = op_sel[0] && !op_sel[1] && !direct_crossing_r && !xdir_break_sim;
wire op_s_nrm = (!op_sel[0] || xdir_break_sim) && !op_sel[1] && !direct_crossing_r;
// P2i Lab (opnrm, timing only, 2026-12-22): the cache's word, late behind the store queue's forwarding, is no longer chosen against the
// bus's word before this select (op_normal). Check "P2I OPNRM". +p2i_opnrm_break (simulation only, a broken version for it): the cache's
// word whatever the read.
logic opnrm_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_opnrm_break")) opnrm_break_sim = 1'b1;
// synthesis translate_on
wire op_isbus = op_bus && !opnrm_break_sim;
wire op_s_cch = op_s_nrm && !op_isbus;
`Z486_KEEP_NODE wire [31:0] op_rest = (split_rdata & {32{direct_crossing_r}}) | (op_fill & {32{op_sel[1] && !direct_crossing_r}}) |
                                      (op_din & {32{op_s_nrm && op_isbus}});
logic [1:0]  payfree_break_sim = 2'd0;      // (payfree, below)
logic        x87canc_break_sim = 1'b0;      // (x87canc, below)
// synthesis translate_off
initial if (!$value$plusargs("p2i_payfree_break=%d", payfree_break_sim)) payfree_break_sim = 2'd0;
initial if ($test$plusargs("p2i_x87canc_break=1")) x87canc_break_sim = 1'b1;
// synthesis translate_on
logic        direct_iss_r;         // P2i Lab (xrd1): the operand was read at the issue (the cycle after it)
logic        direct_chkp_r;        // P2i Lab (xrd1 (chk)): ...and its segment check has not run yet
wire         direct_valid = direct_active && direct_data_valid_r && !direct_chkp_r;   // (P2i Lab, xrd1 (chk))
// Register forms: the FOP is posted to the bridge as a command write, in the
// executing instruction's first cycle. Taken only when the 386 routine would
// post it at once: CR0 allows x87 use, no unmasked exception is pending, the
// x87 is idle or may queue one command.
// P2i Lab (R13, R14): (behind_ok, below) also while the bridge still holds a posted write
// (the command of the instruction before, which waits for the FPU): every exception is masked
// then (busy_n is low, so queue_safe), and the command waits in dcmd_pending_r. The
// instruction's first word is held (reg_hold) until the bridge takes the command: the
// instruction is over only once its command is in the bridge, where a fault or an interrupt no
// longer drops it. An interrupt that comes during the hold takes the command back and lets the
// instruction fall back to the 80386 routine, which waits for the FPU with interrupts sampled
// (as before the hold).
logic        direct_reg_r;         // The issued instruction took the register path.
logic        dcmd_pending_r;       // ...and its command awaits bridge acceptance.
logic        posted_pending;       // The bridge holds a posted write.
logic        br_idle;              // The bridge holds no request: it takes the next one at once.
// P2i Lab (xq2, the Fast core, 2026-12-16): its command goes into x87_control's queue (reg_dq) instead of the bridge when that queue
// has a place, every exception is masked and the bridge holds nothing (posted_pending: an older command, which goes first, or
// the last operand word of an instruction on the 80386 route: a queued command would drop that operand): the bridge takes
// a command every two cycles only, the queue one per cycle. Else the bridge takes it, or it is held, as before. From
// registers alone (direct_free).
logic        direct_free;
logic        direct_free1;         // P2i Lab (cw4): its first place
`ifdef P2I_CORE_FAST
logic        xq2r_off_sim = 1'b0;
logic        xq2r_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_xq2_off") || $test$plusargs("p2i_xq2r_off")) xq2r_off_sim = 1'b1;
    if ($test$plusargs("p2i_xq2r_break")) xq2r_break_sim = 1'b1;      // a broken version: behind a posted operand word too
end
// synthesis translate_on
logic        xq2r_on_r;            // the Fast setting, from a register
always_ff @(posedge clk)
    xq2r_on_r <= reset_n && (t_rate == 17'd0) && !xq2r_off_sim;
// P2i Lab (dl): reg_dq0 without dl_flt, the fault of the m32 form before it (that one went as a direct load, and the register form behind it
// issued in the clock in which the operand hit): the command does not go then, and the flush of that fault drops it.
logic [2:0]  dl_break_sim = 3'd0;
logic        dl_off_sim = 1'b0;
// synthesis translate_off
initial begin
    if (!$value$plusargs("p2i_dl_break=%d", dl_break_sim)) dl_break_sim = 3'd0;
    if ($test$plusargs("p2i_dl_off")) dl_off_sim = 1'b1;
end
// synthesis translate_on
wire         dl_fltq  = dl_flt && (dl_break_sim != 3'd2);
wire         reg_dq0  = dcmd_pending_r && !first_lim && direct_free && xq2r_on_r && (!posted_pending || xq2r_break_sim);
wire         reg_dq   = reg_dq0 && !dl_fltq;
`else
wire         dl_fltq  = 1'b0;
wire         reg_dq0  = 1'b0;
wire         reg_dq   = 1'b0;
`endif
// P2i Lab (xlim, 2026-12-20): a register form's command goes in its first word. The fault of an instruction whose bytes end beyond the code
// segment's limit comes in that same word: the command of such a one stays here, and the fault drops it (it used to change the stack
// all the same: an FADD at CS:FFFFh in real mode added before its #GP); its pointers (FIP, FCS, FOP) are not recorded either (z486.sv).
// Test: tests/p2i/p2i_x87_cslim.
wire         reg_hold = dcmd_pending_r && !first_lim && !br_idle && !reg_dq0;
// P2i Lab (umx, 2026-12-10): the direct paths under a control word that leaves an exception
// unmasked. A 486 starts an x87 instruction once the one before it is over, and raises the
// exception that one left pending before it starts (#MF, or the wait for FERR#'s interrupt),
// whatever the masks: the masks change no timing. Before, a load or an arithmetic form with a
// memory operand (direct_active) went direct only with every exception masked (queue_safe_iss),
// a register form only with the FPU idle at its issue: under the control word of the C runtimes
// (0x1332: IM, ZM and OM unmasked) these forms ran the 80386 routine and its port cycles
// (WinPlay3's synthesis loop 2.3x slower at Fast, 1.75x at the 486 setting, than under an
// all-masked word). Now they go direct and wait for the FPU: a load reads its operand at once and
// its command goes once the FPU is idle with nothing queued, posted or in transfer (umx_free) and
// no error pending; a register form holds its first word (reg_umx_r) and posts its command then.
// When the instruction before ends with an error pending, or an interrupt comes during the wait,
// the instruction falls back to the 80386 routine from its first word, which raises the exception
// or takes the interrupt as before. The wait holds the microcode ROM on that first word
// (store_hold): with the stall alone the ROM goes on to the next word, and a fallback taken there
// ran the overlay's RNI word and lost the instruction (p2i_mfx 35, 38, 39, 46). The load hands its
// operand to x87_control only with its release, and both use umx_go_r, the registered umx_go:
// while the load waits nothing else can start in the FPU, so a free FPU stays free, and no FPU
// state reaches the CPU's stall through umx_go. The release can come while the first word still
// waits on another stall (stall_ucrd, one cycle): that word then runs once the transport is over
// (direct_active = 0), and the released load stays taken (direct_rel_r, to the next issue) so that
// it does not fall back: with the ROM held there, the fallback ran the 80386 routine and the
// instruction twice (an FDIV m32 twice in x87rand_umx; outside umx the ROM is not held there and
// the RNI word in the delay slot ends such a fallback, as before). +p2i_umx_off (simulation): as
// before.
// +p2i_umx_break (simulation, a broken version for the checks): the error pending at the end of
// the wait is not looked at (a register form runs after it; a load waits for ever).
logic        umx_idle;             // x87_control's quiet: the FPU idle, nothing queued or in transfer.
logic        direct_umx_r;         // The direct load was taken without queue_safe_iss: it waits.
logic        umx_ab_r;             // P2i Lab (umxab): a load fell back to the 80386 routine in the clock before
logic        umxab_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_umxab_break")) umxab_break_sim = 1'b1;
// synthesis translate_on
logic        direct_rel_r;         // ...and it was released: taken until the next issue.
logic        reg_umx_r;            // The register form waits for the FPU before its command goes.
// P2i Lab (umx2): the direct stores (FST(P) m32 / m64, FIST(P) m32, FSTP m80; fist64: FISTP m64) under such a
// control word too: see st_wait below.
logic        st_umx_r;             // The direct store was taken without queue_safe_iss: it waits.
logic        st_rel_r;             // ...and it was released (its result does not stop it).
logic        spec_res;             // x87_control: the store ahead of its check holds its result,
logic        spec_stop;            // ...and its write-back would stop it (an unmasked exception).
logic        st_sx, st_sa, st_sb;  // P2i Lab (strel): ...the FPU's state, its store, no stop: with the three it may go
wire         st_release;           // The waiting store goes on,
wire         st_abandon;           // ...or falls back to the 80386 routine.
reg          umx_off_sim = 1'b0;
reg          umx_break_sim = 1'b0;
reg          umxst_off_sim = 1'b0;
reg          umxst_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx_off")) umx_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx_break")) umx_break_sim = 1'b1;
    if ($test$plusargs("p2i_umxst_off")) umxst_off_sim = 1'b1;
    if ($test$plusargs("p2i_umxst_break")) umxst_break_sim = 1'b1;
end
// synthesis translate_on
`ifdef X87_FPU64
wire         umx_en = !umx_off_sim;
`else
wire         umx_en = 1'b0;
`endif
wire         st_umx_en = umx_en && !umxst_off_sim;
logic        br_accepted, br_complete;
logic        br_read_complete;
logic [31:0] br_rdata;
logic  [3:0] ct_brk = 4'd0;        // +p2i_x87ct_break=N (simulation only; x87_control): 7: the answer's halves exchanged; 8: a register form's FOP not given
// synthesis translate_off
initial if (!$value$plusargs("p2i_x87ct_break=%d", ct_brk)) ct_brk = 4'd0;
// synthesis translate_on
// m32 stores: in the store word, post the FOP, then read the result from the
// data port; the sequencer holds in that word until it arrives.
typedef enum logic [1:0] {ST_IDLE, ST_CMD, ST_READ, ST_DONE} st_state_t;
st_state_t   st_state;
logic        direct_st_r;          // The issued instruction took the store path.
// P2i Lab (st4, the Fast core, 2026-12-16): an m32 store (FST, FSTP, FIST, FISTP m32; a quarter of Quake's x87 time with
// the FXCH before it) in 32-bit operand size enters the three-word overlay B34 (decoder.sv instr_x87st4) instead of 9D3's six
// words: B34 checks the destination for writing and is the fallback point; B35 is the store word (the command's go-ahead
// and its result), writes that result and retires; B36 is the RNI delay slot. The command goes to the FPU at the issue as
// before. 7 -> 5 cycles.
// Its command is in x87_control's queue one cycle earlier still (st_iss: written at the issue itself, not in the cycle after)
// when that queue is free, every exception is masked and nothing older is on its way to it: 4 cycles.
// The bus operation of B34 and of B35 is void (st4_void: z486.sv uc_data_busreq, and the word's segment check) while the
// word may not make it:
//   B34, until the store is sure to go direct. Under a masked control word it is, from its issue. Under an unmasked
//   exception (umx2, st_wait) B34 waits with the ROM held until the FPU lets the store go (st_release), and checks in the
//   next cycle. Not taken at the issue (CR0, a pending error) or given up in that wait (st_abandon), B34 runs with its
//   check void and redirects to the 80386 routine 53C, so #NM and #MF come before any fault of the operand, as before;
//   B35, that jump's delay slot, writes nothing.
//   B35, until its double word is there (held with the ROM: store_hold): at x87_control (ST_READ: st4_fwd, the write takes
//   it there) or in OPR_R (ST_DONE: the write was not taken at once).
// st4_void_r is a register, as the bus request starts the longest paths: the cycle in which the double word comes is known
// in the one before (st4_look: the FPU works the image out and the destination is checked). A store whose image takes
// the long way (a denormal, an indefinite...) writes the cycle after its double word came.
// B34's check is over once paging is idle (mem_servicing) in B35: answered in its own clock (cwfast) or by paging; a fault
// there cancels the store. +p2i_st4_off (simulation, decoder.sv): 9D3; +p2i_st4q_off: no
// command at the issue. +p2i_st4_break=N (broken versions for the checks):
// 1, B34's check is made although the store falls back; 2, the write goes one cycle early, with what OPR_R holds; 3, the
// write takes OPR_R in the cycle its double word comes; 4, B35's write is made in the fallback's delay slot; 5, the command of
// the issue passes a register form's that is still on its way.
logic        st4_w1_r;             // B34 is the word in execution,
logic        st4_w2_r;             // ...B35 is
logic        st4_void_r;           // ...and its bus operation is void in this cycle
// P2i Lab (st8, the Fast core, 2026-12-16): an m64 store (FST, FSTP m64, FISTP m64: every double a compiled program
// stores) in 32-bit operand size enters the four-word overlay B40 instead of A00's nine words: B40 checks the destination for
// writing and is the fallback point; B41 is the store word, writes the low double word and moves IND; B42 writes the high
// one and retires; B43 is the RNI delay slot. B40 and B41 are B34 and B35 of a short m32 store (st4_w1_r, st4_w2_r, and
// everything said above of their void bus operation), with a second double word: x87_control has it in the cycle after the first
// one was taken, so B42 (st8_w3_r) never waits for it: its write takes it there in B42's first cycle, and from OPR_R when
// that write was not taken at once (st8_two_r).
// B40's one check stands for the eight bytes when they are in one page and inside the segment's limit (st8_fit, registered
// as st8_fit_r at the end of B40). Else B41 gives no go-ahead, writes nothing, and goes on at A03 (st8_split: IND is at the
// high double word then), which checks the high double word; the store goes on as the overlay A00. B42 is that jump's delay
// slot and does nothing (void, its RNI not acting; x87_control has no double word for it, without the go-ahead). A store that falls back (B40 to B44) has B41 as
// its delay slot: B44 takes back the 4 it adds to IND. +p2i_st8_off (simulation, decoder.sv): A00.
// +p2i_st8_break=N (broken versions for the checks): 1, the eight bytes are always taken to fit; 2, B42 writes in the delay slot
// of B41's redirect; 3, B42 writes what OPR_R holds.
logic        st8_r;                // The short store in execution is an m64 one
logic        st8_w3_r;             // ...and B42 is the word in execution,
logic        st8_two_r;            // ...with its double word taken into OPR_R.
logic        st8_fit_r;            // B40's check stands for the whole operand (always for an m32 one).
logic        st8_take;             // B42 takes its double word now.
// P2i Lab (x80, the Fast core, 2026-12-29): AN M80 NUMBER IN SIX CLOCKS. A program that keeps x87 registers over a call spills them as m80 numbers (Quake's
// particles: three before each of thousands of calls a second, three behind it): 20 clocks each here, 6 on a 486.
// FSTP m80, in 32-bit operand size, enters D40 (decoder.sv als_st10): B40, B41, B42 with one word more. D40 checks, D41 gives the go-ahead and writes the first double
// word, D42 the second one, D43 the last word: x87_control has each unit in the clock after the one before it was taken, so D43 is a second B42 (st8_w3_r stands
// for both words; st10_r: D43 is still to come). D40's check stands for the ten bytes (st10_fit); else D41 redirects to D48, the overlay A30's three checks.
// FLD m80 enters D38 (als_ld10): its first two double words come together as an m64 operand's do (m64x, m64y: at the issue when they can), and are taken together
// (direct_w10_r, direct_lo_take); D39 moves IND, D3A reads the last word as any microcode word does, and D3B, once that read is over (load3_go), gives the command with it
// (direct_w3_r: from OPR_R). When the low double word came alone, or in a fallback, the first of D38 and D39 that executes redirects (m64x_split), D39 is the jump's delay
// slot. +p2i_x80_off (simulation, decoder.sv): A30 and A48. Checks "P2I X80", "P2I ST8", "P2I DOPND".
// +p2i_x80_break=N (simulation only, broken versions for the tests): 1, the ten bytes are always taken to fit; 2, the low double word alone is taken for both; 3, the last word is taken from the
// second double word; 4, the command goes one clock early (the first clock of a DLY word shows no stall even when its read missed); 5, the double word at +4 is taken for the one at +0; 6, the store ends without its last word's own unit.
logic        st10_r;               // The short store is an m80 one, and D43 is still to come.
logic        direct_w10_r;         // The m80 load entered at D38, and its double words at +0 and +4 came together,
logic        direct_w3_r;          // ...and are taken: its last word comes by OPR_R;
logic        load3_go_r;           // ...no memory stall in the clock before either: OPR_R holds it (as ldcw_go_r).
logic [2:0]  x80_break_sim = 3'd0;
logic        direct_m80st_sim = 1'b0;       // (simulation only: the short store entered at D40)
// synthesis translate_off
initial if (!$value$plusargs("p2i_x80_break=%d", x80_break_sim)) x80_break_sim = 3'd0;
// synthesis translate_on
logic [2:0]  st8_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_st8_break=%d", st8_break_sim)) st8_break_sim = 3'd0;
// synthesis translate_on
logic        st_pre;               // x87_control: the double word comes in the next cycle if spec_go holds
logic [3:0]  st4_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_st4_break=%d", st4_break_sim)) st4_break_sim = 4'd0;
// synthesis translate_on
logic        st4q_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_st4q_off")) st4q_off_sim = 1'b1;
// synthesis translate_on
wire         st_iss;               // the issuing short store writes its command into the queue now
wire         st_iss_c;             // P2i Lab (x87canc): ...if no flush comes
wire         st_iss_s;             // P2i Lab (fopsel): a short store in D2 would write it if it issued now
// P2i Lab (rgiss, the Fast core, 2026-12-23): a register form (FXCH, FADDP, FMUL ST, FLD ST...) gives its command to x87_control's queue in the
// clock of its issue, as a short store does, no longer in its own first clock: an idle FPU starts a clock sooner (FXCH then FISTP: 5 -> 4
// clocks). From registers and D2's instruction: the Fast setting, CR0 allows the x87, every exception masked, no error, a place in the queue
// (direct_free), nothing in the bridge and no other command on its way to the queue. Nothing older can end the instruction any more once it
// is issued (x87ds, x87sl), but a direct m32 load right in front of it, whose limit is known a clock later: behind any direct load (dl_any) the command waits for the
// instruction's own first clock, and that is more than a wait for a place; its own fault, bytes that end beyond the code segment's limit (first_lim), comes in its first clock: the FPU
// takes no command in that clock and the queue drops this one, the last it was given (rg_drop, x87_control). Otherwise as before.
// Check "P2I RGISS": one command for each register form, none for one that faults, nothing else ends it. +p2i_rgiss_off (simulation): in the
// clock after, as before. +p2i_rgiss_break=N (simulation only, broken versions for the checks): 1, the limit is not looked at; 2, the command
// goes in the clock after too; 3, a load's operand on its way is not looked at.
wire         rg_iss_e;             // a register form in D2 would give its command now if it issued,
wire         rg_iss;               // ...it does,
logic        rg_iss_r;             // ...it did in the clock before: this is its first clock,
wire         rg_drop;              // ...and its bytes end beyond the limit.
assign       direct_reg_iss = rg_iss_e;
logic        rgiss_off_sim = 1'b0;
logic [1:0]  rgiss_break_sim = 2'd0;
logic        stale64_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_rgiss_off")) rgiss_off_sim = 1'b1;
    if (!$value$plusargs("p2i_rgiss_break=%d", rgiss_break_sim)) rgiss_break_sim = 2'd0;
    if ($test$plusargs("p2i_stale64_break")) stale64_break_sim = 1'b1;
end
// synthesis translate_on
wire         st4_chk_over = st4_w2_r && !mem_servicing;
wire         st_cmd = direct_st_r && (st4_w2_r ? (st4_chk_over && st8_fit_r) : store_go) && !cancel_x &&      // (st8: st8_fit_r)
                      (st_state == ST_IDLE || st_state == ST_CMD);
// P2i Lab, fpu64: the store command goes to x87_control through its direct queue at the issue
// of the instruction, ahead of the destination check (the conversion runs meanwhile; nothing
// changes in the x87 before spec_go, given from the store word on), and the result double
// words are taken from x87_control with no port cycle.
`ifdef X87_FPU64
localparam   ST_SPEC = 1'b1;
`else
localparam   ST_SPEC = 1'b0;
`endif
logic        spec_pending_r;       // The store command waits for the direct queue.
logic        st_gone_r;            // The store word was reached: the destination is checked.
// P2i Lab (R13): not while the bridge holds a posted write of an older instruction (a command,
// or the last operand word of one on the 80386 route): the direct queue goes first in
// x87_control, and a queued command would there drop an operand still expected. The store is
// taken at its issue with a posted write too; its command waits here, its store word waits.
// (umx2: nor in the cycle a waiting store falls back, which drops it)
wire         spec_valid = ST_SPEC && spec_pending_r && !cancel_x && !posted_pending && !st_abandon;
wire         spec_go    = ST_SPEC && direct_st_r && (st_gone_r || st_cmd);
wire         spec_drop  = ST_SPEC && direct_st_r && (cancel || st_abandon);
wire         spec_drop_nl = ST_SPEC && direct_st_r && (cancel_o || st_abandon);         // P2i Lab (poplim, x87_control): without the limit check
wire         abort_lim_x = abort_lim_on && (|abort_lim);
logic        st_unit_valid;        // x87_control: a result double word is ready.
logic [31:0] st_unit_data;
// P2i Lab, fpu64: FLDCW m16. The microcode reads the word operand into OPR_R (split_rdata);
// in the command word the FOP and that word go to x87_control through its direct queue.
logic        direct_cw_r;          // The issued instruction took the FLDCW path.
// P2i Lab (fint, 2026-12-16): the same path for FILD m16 (DF /0) and the integer arithmetic with an m16 operand (DE /0-7): the
// microcode reads the word into OPR_R (the overlay B50: FLDCW's words), and the command goes with it. x87_control takes it as
// an m32 command whose operand's upper half is the word (fpu_core's operand is top-aligned). As FLDCW: only with every
// exception masked and no error; otherwise the 80386 routine (4E0). +p2i_fint_break=N (simulation, broken versions for the
// checks): 1, the word in the lower half; 2, the pointers are not recorded.
logic        direct_m16_r;         // ...as one of these.
logic  [1:0] fint_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fint_break=%d", fint_break_sim)) fint_break_sim = 2'd0;
// synthesis translate_on
assign       m16_commit = direct_cw_r && direct_m16_r && ldcw_word && (fint_break_sim != 2'd2);
logic        cw_sent_r;            // ...and its command is in the direct queue.
// The read ends in the first cycle of the command word (the grace cycle of a DLY word):
// OPR_R holds the operand from the cycle after.
logic        ldcw_go_r;
// (P2i Lab, R13: not while the bridge holds a posted write either, as spec_valid)
wire         cw_valid = direct_cw_r && ldcw_go && ldcw_go_r && !cw_sent_r && !cancel_x && !posted_pending;
// P2i Lab (cwsel, timing only, 2026-12-20): which operand the queue's register takes was chosen by "the command of an FLDCW (or of an m16
// form) goes now", which waits for the stall and for the segment check, in front of the 80 bits. The register is written in every clock in
// which the place is free, and counts only with a command: that the instruction is such a form (a register; no other command with an
// operand comes while it stands) is enough. Check "P2I CWSEL" (x87_control). +p2i_cwsel_break (simulation only, a broken version for it):
// the operand of an FLDCW is not told from another one.
logic        cwsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_cwsel_break")) cwsel_break_sim = 1'b1;
// synthesis translate_on
wire         cw_form = direct_cw_r && !cwsel_break_sim;
logic [15:0] cw_now;               // x87_control: the control word (valid when quiet).
// P2i Lab (cw4, both cores, 2026-12-17): FLDCW m16 and the m16 integer forms in three words, four clocks (six words and eight clocks
// before; a 486's FLDCW takes 4). The first word (A20, B50) reads the operand and is the fallback point; the second one (A21, B51), the
// RNI word, waits for the operand (DLY) and gives the command to x87_control's queue; the third one is the RNI delay slot.
// The read is void when the instruction falls back (st4_void, a register: known at its issue), so that #NM and #MF come before
// any fault of the operand; the second word is then that jump's delay slot: its RNI does not act and it gives no command.
// The second word goes on in the clock in which the queue takes the command when the queue is known to be free then (cw_rel:
// from registers alone, store_hold is in the CPU's stall), else in the clock after (cw_sent_r).
// The FLDCW (not the m16 integer forms) also goes direct under a control word that leaves an exception unmasked, once nothing in the FPU
// can raise one (umx_go: the runtimes of C and Pascal compilers load such a word, 1332h, around every conversion to an integer).
// +p2i_cw4u_off (simulation): not under such a word. +p2i_cw4_break=N (simulation, broken versions for the checks):
// 1, the read of an instruction that falls back is made; 2, the second word goes on without looking at the queue.
logic        cw4u_off_sim = 1'b0;
logic [1:0]  cw4_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_cw4u_off")) cw4u_off_sim = 1'b1;
    if (!$value$plusargs("p2i_cw4_break=%d", cw4_break_sim)) cw4_break_sim = 2'd0;
end
// synthesis translate_on
wire         cw_rel = ldcw_go_r && !posted_pending &&
                      ((direct_m16_r ? direct_free : direct_free1) || (cw4_break_sim == 2'd2));
// P2i Lab: the second double word of an m64 store: a result read with no command.
// P2i Lab (xcanc, timing only, 2026-12-20): a taken branch and a word that flushes (cancel) stood in front of everything that a store or
// an FLDCW does in its own words: the double word taken from x87_control (its output register, OPR_R) and the command. But it is the
// word in EX that flushes, and in these clocks that word is the x87 instruction's: only a fault, an interrupt or a debug flush can end
// it (cancel_x). Nor does an instruction issue in a clock with a cancel (st_iss). Check "P2I XCANC" (simulation).
// +p2i_xcanc_break (simulation only, a broken version for it): nothing ends it.
logic        xcanc_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xcanc_break")) xcanc_break_sim = 1'b1;
// synthesis translate_on
// (poplim: a second word is taken when the store's whole destination has been checked: the limit check cannot come here)
wire         st_read2 = direct_st_r && store2_go && !(cancel_o && !xcanc_break_sim) && (st_state == ST_IDLE) && !st8_w3_r;      // (st8: B42 has its own, st8_take)
wire         st_read_req = (st_state == ST_READ);
logic        st_read_issued_r;     // The bridge accepted the result read.
wire         dcmd_sel = dcmd_pending_r || st_cmd || st_read_req;
wire         own_cmd = (dcmd_pending_r && !first_lim && !reg_dq0 && !dl_fltq) || (st_cmd && !ST_SPEC);     // a command write (F8)  (xq2: reg_dq; dl)
wire         own_read = st_read_req && !st_read_issued_r && !ST_SPEC;
// The double word is taken in the read state, or at once in the second read word.
wire         st_take = ST_SPEC && st_unit_valid && (st_read_req || st_read2 || st8_take);      // (st8)
wire         st_got  = ST_SPEC ? st_take : (st_read_req && br_read_complete);
// P2i Lab: FNSTSW AX takes the status word straight from the fpu64 x87, once it is idle
// (nothing posted, queued, in transfer or in execution: the word of the instruction before).
logic        direct_sw_r;          // The issued instruction took the status path.
logic        sw_quiet;             // x87_control: idle, nothing pending.
assign       umx_idle = sw_quiet;  // P2i Lab (umx)
logic        cw_quiet;             // P2i Lab (cwq): x87_control: no control-word change in flight.
// P2i Lab (cwq, the Fast setting: t_rate 0): FNSTCW (status path, D9) waits only for the
// control-word changes (cw_quiet), not for the arithmetic in flight. +p2i_cwq_off: as before.
reg          cwq_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_cwq_off")) cwq_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (swcw, timing only, 2026-12-22): which of the two words it is was decoded from the instruction in execution, in front of the
// stall; it is a register loaded with direct_sw_r. Check "P2I SWCW". +p2i_swcw_break (simulation only, a broken version for it): FNSTCW
// is taken for FNSTSW.
logic        status_cw_r;
logic        swcw_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_swcw_break")) swcw_break_sim = 1'b1;
always @(posedge clk)
    if (reset_n && direct_sw_r && status_word && (status_cw_r !== (direct_fop[10:8] == 3'b001)))
        $fatal(1, "P2I SWCW MISMATCH: control word %b, the instruction %03x", status_cw_r, direct_fop);
// synthesis translate_on
wire         cwq_use = (t_rate == 17'd0) && !cwq_off_sim && status_cw_r;
logic [15:0] sw_now;               // ...its status word.
// (P2i Lab, sw3: +p2i_sw3_break, a broken version for the checks: the word is taken without that wait)
reg          sw3_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sw3_break")) sw3_break_sim = 1'b1;
// synthesis translate_on
wire         sw_ready = ((cwq_use ? cw_quiet : sw_quiet) && !posted_pending && !dcmd_pending_r &&
                         (st_state == ST_IDLE) && !direct_active) || sw3_break_sim;
wire         status_commit = direct_sw_r && status_word && sw_ready;
// (FNSTCW m16 and FNSTSW m16 too: the control word for FNSTCW, D9)
wire         status_cw = status_cw_r;                                  // (swcw)
assign direct_taken = direct_active || direct_rel_r || direct_reg_r || direct_st_r || direct_sw_r ||
                      direct_cw_r;
assign direct_reg_taken = direct_reg_r;
// P2i Lab (umx): the FPU is free for an instruction that waits under an unmasked exception: the
// instruction before it is over (its error flags final) and nothing of it is queued, posted or in
// transfer; umx_go: and no error is pending (+p2i_umx_break: not looked at).
// (P2i Lab, st4: the state goes back to ST_IDLE in the cycle after the store word, the RNI delay slot of a short store,
// beside the issue of the next instruction)
wire         st_idle  = (st_state == ST_IDLE) || ((st_state == ST_DONE) && !store_word && !store2_word);
wire         umx_free = umx_idle && !posted_pending && !dcmd_pending_r && st_idle;
assign       quiet    = umx_free;   // P2i Lab (wait1, z486.sv)
// P2i Lab (umx3, the Fast core, 2026-12-11): or the instruction before it still runs but can raise
// no unmasked exception (an add, subtract, multiply or divide of plain operands with PE masked:
// x87_control's p3_quiet, fpu_core's p3_safe), with nothing else queued, posted or in transfer: its
// command may go, and runs once that instruction is over, as under a masked control word (a 486
// starts it then too; that instruction leaves no exception to raise before it). One instruction
// ahead only: the next one waits until this one runs and is found safe in its turn, or is over.
// WinPlay3's loops under 0x133A ran 91059 cycles at Fast for 74724 under an all-masked word.
logic        p3_quiet;
logic        p3_st;                // P2i Lab (umx3s): see st_release
wire         p3_free  = p3_quiet && !posted_pending && !dcmd_pending_r && st_idle;
wire         umx_go   = (umx_free || p3_free) && (error_n || umx_break_sim);
logic        umx_go_r;             // umx_go one cycle later (a waiting load's release)
// P2i Lab (umx4, the Fast core, 2026-12-11): a load (or an arithmetic form with a memory operand)
// issued while umx_go already holds (the FPU free, or running an instruction found safe, p3_free,
// with no error pending) has nothing to wait for: no x87 instruction can come before it any more
// (the CPU is at it), and none in the FPU can raise an exception. It goes as under a masked control
// word (direct_umx_r = 0 at its issue: no hold of its first word, no fallback; its command waits
// for x87_control's direct_ready, which an FPU found safe, p3q_r, or idle with no error gives).
// The hold cost it a cycle (the ROM, held on the first word, goes on to the next one only after the
// release). +p2i_umx4_off (simulation): as before; +p2i_umx4_break (a broken version for the
// checks): every load under an unmasked control word goes so (behind an error it waits for ever).
reg          umx4_off_sim = 1'b0;
reg          umx4_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx4_off")) umx4_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx4_break")) umx4_break_sim = 1'b1;
end
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire         umx4_go  = (t_rate == 17'd0) && !umx4_off_sim && (umx_go || umx4_break_sim);
`else
wire         umx4_go  = 1'b0;
`endif
always_ff @(posedge clk)
    umx_go_r <= reset_n && umx_go;
// P2i Lab (umx2): a direct store taken under a control word that leaves an exception unmasked
// (st_umx_r) waits at its fallback point, the overlay's first word held with the ROM
// (store_hold), until the FPU has run it ahead of its check (the direct queue takes its command
// once the FPU is idle with no error pending) and holds its result (spec_res). It then goes on
// as under a masked control word, unless its write-back would stop it (spec_stop: an unmasked
// exception, nothing stored): it falls back to the 80386 routine then, as when the instruction
// before ends with an error pending, an interrupt comes or CR0 no longer allows the x87 during the
// wait: the FPU drops it with nothing changed (spec_drop) and the routine runs it (stops it, or
// raises #MF, as before). A 486 runs these stores at the same speed whatever the masks; the
// 80386 routine made them about twice as long. +p2i_umxst_off (simulation): stores as before;
// +p2i_umxst_break (a broken version for the checks): spec_stop is not looked at (a store that
// stops then waits for ever for its result).
// P2i Lab (umx3s, the Fast core, 2026-12-11): it also goes on before its result when the instruction
// before it is an arithmetic one that can raise no unmasked exception and leaves its result in
// ST(0), with OM and UM masked (x87_control's p3_st, from the cycle before: p3st_r), and the store
// is a float one (FST, FSTP m32, m64, FSTP m80; not FIST, FISTP: an integer out of range raises IE):
// its source is then that number, which it stores with no unmasked exception (spec_stop stays 0: IE
// needs a NaN, an empty register or an unsupported operand, OE and UE are masked, PE does not stop
// a store). It then goes on as under a masked control word (its store word waits for the result).
// Nothing else is in flight between the two (p3_st: nothing queued but the store; here: nothing
// posted or pending). WinPlay3's FMUL / FSTP m32 pairs under 0x133A waited about 4.5 cycles more
// than under a masked word. +p2i_umx3st_off (simulation): as before; +p2i_umx3st_break (a broken
// version for the checks): integer stores too, and fpu_core looks neither at the result's register
// nor at the masks. UMX3-STCHECK (simulation, fpu_core): a line when a store let go before its
// result stops.
reg          umx3st_off_sim = 1'b0;
reg          umx3st_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx3st_off")) umx3st_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx3st_break")) umx3st_break_sim = 1'b1;
end
// synthesis translate_on
logic        p3st_r;
always_ff @(posedge clk)
    p3st_r <= reset_n && p3_st && !umx3st_off_sim;
// FIST, FISTP m32 (DB /2, /3); P2i Lab (fist64): FISTP m64 (DF /7)
wire         st_int     = ((direct_fop[10:8] == 3'b011) && (direct_fop[5:3] != 3'd7)) ||
                          ((direct_fop[10:8] == 3'b111) && (direct_fop[5:3] == 3'd7));
// P2i Lab (stint, timing only, 2026-12-23): st_int is decoded from the instruction in execution, in front of the store's release, of the
// stall and of the flush: the slowest path of a compile. It is a register loaded with direct_st_r. Check "P2I STINT". +p2i_stint_break
// (simulation only, a broken version for it): an integer store is taken for a float one.
logic        st_int_r;
logic        stint_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_stint_break")) stint_break_sim = 1'b1;
longint      p2i_sti_n = 0;
always @(posedge clk) if (reset_n && direct_st_r) begin
    if (st_int) p2i_sti_n <= p2i_sti_n + 1;
    if (st_int_r !== st_int) $fatal(1, "P2I STINT MISMATCH: an integer store %b, the instruction %03x", st_int_r, direct_fop);
end
final $display("[x87_unit] stint coverage: clocks of integer stores %0d", p2i_sti_n);
// synthesis translate_on
wire         st_early   = p3st_r && (!st_int_r || umx3st_break_sim) && !posted_pending && !dcmd_pending_r;
wire         st_wait    = direct_st_r && st_umx_r && !st_rel_r;
// P2i Lab (strel, timing only, both cores, 2026-12-24): THE RELEASE OF A WAITING STORE. It asked whether an error is pending, which waits for the FPU's state
// (idle: the error of now; at work: that of its instruction's start), then for the store's state and its stop, in front of the stall (-4.90 ns, into the
// data cache's address). A store that holds its result is at work: its own start's word counts (st_sa). One let go before its result stands behind an
// instruction that leaves no error (p3_st, in the clock before, says that none was pending). An FPU that is free is idle. The three answers meet in the
// stall's last gate (ds_st). Check "P2I STREL": the former release and fallback, in every clock; "P2I STALLX" for the stall. +p2i_strel_break=N (simulation
// only, broken versions for them): 1, the store's stop is not looked at; 2, nor the FPU's state; 3, the stall forgets a store let go before its result.
logic [1:0]  strel_break_sim = 2'd0;
wire         st_go_x    = (st_sx || (strel_break_sim == 2'd2)) && st_sa && (st_sb || umxst_break_sim || (strel_break_sim == 2'd1));
assign       st_release = st_wait && (st_go_x || st_early);
assign       st_abandon = st_wait && !st_release &&
                          ((spec_res && !(st_sa && st_sb)) || (sw_now[7] && umx_free) ||
                           int_pending || !direct_allowed);
// synthesis translate_off
initial if (!$value$plusargs("p2i_strel_break=%d", strel_break_sim)) strel_break_sim = 2'd0;
wire         p2i_srl_go = st_wait && error_n && ((spec_res && (!spec_stop || umxst_break_sim)) || st_early);
wire         p2i_srl_ab = st_wait && !p2i_srl_go && ((spec_res && spec_stop) || (!error_n && (umx_free || spec_res)) || int_pending || !direct_allowed);
int          p2i_srl_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ({st_release, st_abandon} !== {p2i_srl_go, p2i_srl_ab})
        $fatal(1, "P2I STREL MISMATCH: a waiting store goes on %b, falls back %b, before %b %b (result %b stop %b early %b error %b)", st_release, st_abandon,
               p2i_srl_go, p2i_srl_ab, spec_res, spec_stop, st_early, !error_n);
    if (st_release && !st_early)       p2i_srl_n[0] <= p2i_srl_n[0] + 1;
    if (st_early && st_wait)           p2i_srl_n[1] <= p2i_srl_n[1] + 1;
    if (st_wait && spec_res && spec_stop) p2i_srl_n[2] <= p2i_srl_n[2] + 1;
    if (st_wait && !error_n)           p2i_srl_n[3] <= p2i_srl_n[3] + 1;
end
final $display("[x87_unit] strel coverage: waiting stores let go with their result %0d, before it %0d, stopped %0d, waits with an error pending %0d",
               p2i_srl_n[0], p2i_srl_n[1], p2i_srl_n[2], p2i_srl_n[3]);
// synthesis translate_on
// P2i Lab: a direct m64 load reads two double words. The first read is the m32 one; its
// data moves to direct_lo_r and the sequencer goes on (IND += 4) to the second wait word,
// where the second read runs and both halves go to x87_control together.
logic        direct_m64_r;         // The direct load in progress is an m64 one.
logic        direct_lo_valid_r;    // ...and its low double word is read.
logic [31:0] direct_lo_r;
wire         direct_m64_lo  = direct_active && direct_m64_r && !direct_lo_valid_r;  // first read
wire         direct_m64_hi  = direct_active && direct_m64_r && direct_lo_valid_r;   // second read
// P2i Lab (m64x, the Fast core): an m64 load entered at B38 asks in its first read for both double
// words (direct_wide: data_access.sv probes them one after the other as a crossing microcode read
// does, when the operand is aligned and its high dword in the same page). Both came (wide_hit):
// the low one goes to direct_lo_r, the high one to direct_data_r as any read's, direct_wide_r
// is set and the load is released from the word that waits (B39, its RNI word, or B38 when it
// was held), as an m32 one (direct_lo_valid_r stays 0). Only the low one came (any miss, a
// misaligned operand, the next page): it is taken as before (direct_lo_take), and m64x_split makes
// z486.sv redirect that first executing word to 9F8 (IND += 4, B39's RNI voided), whose 9F9
// reads the high dword as in the overlay 9F6. +p2i_m64x_break (simulation, a broken version
// for the check p2i_m64x): the high dword is taken for the low one too.
logic        direct_wide_r;        // Both double words of the m64 load are read (m64x).
reg          m64x_break_sim = 1'b0;
logic        lowfree_break_sim = 1'b0;      // P2i Lab (lowfree, below)
// synthesis translate_off
initial if ($test$plusargs("p2i_lowfree_break")) lowfree_break_sim = 1'b1;
logic [31:0] p2i_lo_r = 32'h0;
int          p2i_lo_n = 0, p2i_lo_w = 0;
always @(posedge clk) if (reset_n) begin
    if (direct_issued_r && !direct_crossing_r && mem_read_complete && direct_wide && wide_hit) begin
        p2i_lo_r <= m64x_break_sim ? mem_rdata : wide_lo;
        p2i_lo_n <= p2i_lo_n + 1;
    end
    if (direct_lo_take && !direct_w10_r) p2i_lo_r <= direct_data_r;             // (x80)
    if (direct_valid_x && direct_m64_r && (direct_lo_r !== p2i_lo_r))
        $fatal(1, "P2I LOWFREE MISMATCH: the first double word of an operand is %h, before %h", direct_lo_r, p2i_lo_r);
    if (direct_issued_r && direct_wide && !direct_data_valid_r && !(mem_read_complete && wide_hit)) p2i_lo_w <= p2i_lo_w + 1;
end
final $display("[x87_unit] lowfree coverage: m64 operands read whole %0d, clocks of such a read before its end %0d", p2i_lo_n, p2i_lo_w);
// synthesis translate_on
// synthesis translate_off
initial if ($test$plusargs("p2i_m64x_break")) m64x_break_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
assign       direct_wide    = m64x_entry && direct_m64_lo;                      // (x80: an m80 load that entered at D38 too)
`else
assign       direct_wide    = 1'b0;
`endif
// (umx: an m64 or m80 load taken under an unmasked exception keeps its first read, and so its
// first word, until the FPU is free with no error: its fallback point is there)
// (m64y: nor before the segment check of a read made at the issue)
wire         direct_lo_take = direct_m64_lo && direct_data_valid_r && !direct_wide_r && !direct_chkp_r &&
                              (!direct_umx_r || umx_go_r);
`ifdef P2I_CORE_FAST
assign       m64x_split     = m64x_entry && ((direct_lo_take && !direct_w10_r) || (direct_m64_hi && !direct_mid_valid_r));      // (x80)
`else
assign       m64x_split     = 1'b0;
`endif
// P2i Lab: FLD m80 reads three double words, at +0, +4 and +6: its overlay has a second
// and a third wait word; in the second one the double word at +4 moves to direct_mid_r and
// the sequencer goes on (IND += 2); in the third one the read at +6 gives the last word (its
// high half) and the three parts go to x87_control together. The third read has its own
// word: a second wait word still current after its read (memory stall) must not start it.
logic        direct_m80_r;         // The direct load in progress is an m80 one.
logic        direct_mid_valid_r;   // ...and its double word at +4 is read.
logic [31:0] direct_mid_r;
wire         direct_m80_mid  = direct_m64_hi && direct_m80_r && !direct_mid_valid_r;
wire         direct_m80_end  = direct_m64_hi && direct_m80_r && direct_mid_valid_r;
wire         direct_mid_take = direct_m80_mid && load2_word && direct_data_valid_r;
// the word in which the last read of a multi-part load runs
wire         direct_last_word = direct_m80_r ? (direct_m80_end && load3_word) : load2_word;
wire         direct_valid_x = direct_valid && (!direct_m64_r ||
                                              (direct_lo_valid_r && direct_last_word) ||
                                              direct_wide_r);      // P2i Lab (m64x)
wire         direct_release = direct_valid_x && direct_ready && (!direct_umx_r || umx_go_r);
// P2i Lab (x87sl, hardwired_control.sv): the instruction in execution is over in this cycle, from registers alone. A
// register form: the bridge takes its command now (reg_hold low: it is idle) or took it before. An m32 load: its operand
// is read and checked, and x87_control's queue is free with every exception masked (direct_m32_free): direct_release
// then holds too. Not for an operand across two dwords: its capture lasts as long as direct_issued_r and would
// overwrite the state of an instruction issued in this cycle.
assign direct_reg_go = direct_reg_r && !reg_hold;
assign direct_reg_dq = direct_reg_r && reg_dq;                  // (xrr)
assign direct_mem_go = direct_valid && !direct_m64_r && !direct_umx_r && !direct_crossing_r && direct_free;
// P2i Lab (umx): the wait ends. umx_go: the FPU is free with no error pending, the command goes
// (umx_go_r, one cycle later).
// umx_stop: the instruction falls back to the 80386 routine (an error pending once the FPU is
// free, an interrupt, or CR0 no longer allows the x87); a load only once its read is over.
wire         umx_stop    = !umx_go && ((umx_free && !error_n) || int_pending || !direct_allowed);
wire         umx_abandon = direct_umx_r && umx_stop && !umx_break_sim &&
                           (direct_m64_r ? (direct_m64_lo && direct_data_valid_r && !direct_chkp_r) : direct_valid);
// P2i Lab (umx8, the Fast core, 2026-12-12): a load (or an arithmetic form with a memory operand) that waits for the FPU
// (direct_umx_r: umx_go did not hold at its issue) goes on as umx4's from the cycle umx_go holds during its wait: it can no
// longer fall back (no x87 instruction can come before it, none in the FPU can raise an exception, and a free FPU stays free,
// one found safe runs to its end, until the load's command is taken), so its first word is no longer held with the ROM
// (store_hold): the ROM goes on to the word that waits for the read, as under a masked control word (umx4), and the load is
// released there once its data came. Before, the ROM held the first word to the release and the next word ran only after
// it, a cycle more (WinPlay3's synthesis loop: 77 cycles per pass under 0x133A, 70 under an all-masked word). The load stays
// taken (direct_rel_r, to the next issue) as a released one: its first word may still wait on another stall (stall_ucrd)
// when its data comes. +p2i_umx8_off (simulation): as before; +p2i_umx8_break (a broken version for the checks): the load
// goes on whether umx_go holds or not (behind an error it no longer falls back). UMX8-CHECK (simulation): a line when an
// error is pending while a load gone on so waits.
reg          umx8_off_sim = 1'b0;
reg          umx8_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx8_off")) umx8_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx8_break")) umx8_break_sim = 1'b1;
end
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire         umx8_go     = (t_rate == 17'd0) && !umx8_off_sim && (umx_go || umx8_break_sim);
`else
wire         umx8_go     = 1'b0;
`endif
wire         umx8_commit = direct_active && direct_umx_r && umx8_go && !direct_release && !umx_abandon;
// synthesis translate_off
int          p2i_umx8_n = 0;
always_ff @(posedge clk) begin
    if (reset_n && umx8_commit && !cancel)
        p2i_umx8_n <= p2i_umx8_n + 1;
    if (reset_n && direct_active && !direct_umx_r && direct_rel_r && !error_n && !umx8_break_sim)
        $display("UMX8-CHECK %0t: an error is pending while a load gone on (umx8) waits for its release", $time);
end
final $display("[z486] umx8 coverage: %0d loads went on during their wait", p2i_umx8_n);
// synthesis translate_on

// P2i Lab (umx15, the Fast core, 2026-12-14): a direct store's word (the store word: the command and first double word of an
// FST(P) / FIST(P) m32, m64 or m80) is released in the cycle its double word is taken (st_take in ST_READ), no longer in the
// cycle after (ST_DONE): the double word goes into OPR_R at the end of that cycle (store_opr_commit, as RD_FAST commits on
// the edge that ends its own word), and the word after it (the write) reads it there. Every store overlay has a write word
// after its store word, so the state is back to ST_IDLE before a second read word (store2_word). The release term has only
// registered state and st_unit_valid (x87_control: registers): no stall_mem, no cancel (the take in ST_READ does not look at
// them either). WinPlay3's M/S line: FSTP m32 and FST m32 one cycle each. +p2i_umx15_off (simulation): as before;
// +p2i_umx15_break (a broken version for the checks): the word is released in ST_READ whether the double word came or not
// (the write takes the OPR_R of before). UMX15-CHECK (simulation): a release with no double word taken in that cycle.
reg          umx15_off_sim = 1'b0;
reg          umx15_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx15_off")) umx15_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx15_break")) umx15_break_sim = 1'b1;
end
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire         u15_rel = ST_SPEC && (t_rate == 17'd0) && !umx15_off_sim && direct_st_r && store_word &&
                       (st_state == ST_READ) && (st_unit_valid || umx15_break_sim);
wire         u15_relx = ST_SPEC && (t_rate == 17'd0) && !umx15_off_sim && xw_x[0] && (st_state == ST_READ) && (st_unit_valid || umx15_break_sim);   // (x87act)
`else
wire         u15_rel = 1'b0;
wire         u15_relx = 1'b0;
`endif
// synthesis translate_off
int          p2i_umx15_n = 0;
always_ff @(posedge clk) begin
    if (reset_n && u15_rel && st_take)
        p2i_umx15_n <= p2i_umx15_n + 1;
    if (reset_n && u15_rel && !st_take)
        $display("UMX15-CHECK %0t: a store word released with no double word taken", $time);
end
final $display("[z486] umx15 coverage: %0d store words released at their take", p2i_umx15_n);
// synthesis translate_on

// P2i Lab (xrd1, the Fast core, 2026-12-14): an m32 load (D8, DA, D9 /0, DB /0) reads its operand at its issue. The data
// unit probes the L1 in the issue cycle with the D2 address (issue_load_linear, the one an integer D2 load probes with) when
// the probe port and the microcode read are free and nothing older is in flight (data_access x87_iss_take: a microcode read
// token marked ucrd_iss_r). Its hit gives the operand at the end of the next cycle, one cycle before the overlay's own read
// (direct_mem_req in that cycle, resolved in the one after). In that next cycle the overlay's word presents the operand's
// segment check as its own read would (direct_chk: gp_fault_mem_op, a 4-byte access): a fault cancels the load as before.
// Anything else (a miss, the TLB or the permission, VGA memory, an operand not at a dword's address, a probe the L1 did not
// take) drops the read with no paging and no fill, and the overlay reads the operand from the next cycle as before
// (direct_issued_r cleared): a cycle later than without xrd1. -1 cycle for every m32 load that hits, +1 for one whose
// read at the issue is dropped (x87_heap32 +2: two cold misses). +p2i_xrd1_off
// (simulation): as before; +p2i_xrd1_break (a broken version for the checks, data_access): a read at the issue is used even
// when it missed.
reg          xrd1_off_sim = 1'b0;
reg          xrd1_nochk_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xrd1_off")) xrd1_off_sim = 1'b1;
initial if ($test$plusargs("p2i_xrd1_nochk")) xrd1_nochk_sim = 1'b1;
// synthesis translate_on
// P2i Lab (m64y, 2026-12-16): an m64 load entered at B38 reads its low double word at its issue in the same way, and
// data_access.sv goes on with the high one by itself when the low one hit (direct_iss_xgo: the read stays issued); the two
// come together (wide_hit) as those of the overlay's own read do, two cycles sooner. +p2i_m64y_off (simulation): as before.
reg          m64y_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_m64y_off")) m64y_off_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
assign direct_iss_wide = direct_m64 && m64x_iss && !m64y_off_sim;                // (x80: an m80 load that enters at D38 too)
assign direct_wide_fast = (t_rate == 17'd0) && !m64y_off_sim;
// P2i Lab (xrdiss, timing only, the Fast core, 2026-12-25): THE ISSUE NOT BY WAY OF THIS UNIT. That request held the instruction's issue (direct_launch): the issue came here from the middle of the chip and went back to
// the data access unit with it, two ways of 1.5 ns in front of the data cache's probe (-4.95 ns at 110 MHz). It says now what the instruction in D2 would ask for, and data_access.sv asks its own copy of the
// issue (x87_iss_take0). The registers below load at an issue only, as before. Check "P2I XRDISS": no operand is taken without an issue. +p2i_xrdiss_break (simulation only, a broken version
// for it): the data access unit does not ask the issue.
assign direct_iss_req = (t_rate == 17'd0) && !xrd1_off_sim && ENABLE_X87 && direct_candidate &&
                        !direct_reg && !direct_store && !direct_status && !direct_ldcw && (!direct_m64 || direct_iss_wide) &&
                        direct_allowed && (queue_safe_iss || (umx_en && error_n));
`else
assign direct_iss_wide = 1'b0;
assign direct_wide_fast = 1'b0;
assign direct_iss_req = 1'b0;
`endif
// (chk) The check needs a cycle in which it is enabled (mem_op_eligible: no stall_ucrd, no load token, paging idle...):
// it is presented from the cycle after the issue until such a cycle (direct_chkp_r), as the overlay's own read presents it
// until paging takes it, and the load is not valid before (direct_valid: no command, no release, no fallback). A fault
// cancels the load in that cycle (cancel: gp_fault_trigger), before any command. +p2i_xrd1_nochk: no check (broken).
assign direct_chk = direct_chkp_r && direct_active && !xrd1_nochk_sim;
// synthesis translate_off
int          p2i_xrd1_iss_n = 0, p2i_xrd1_got_n = 0, p2i_xrd1_late_n = 0;
always_ff @(posedge clk) begin
    if (reset_n && direct_launch && direct_iss_req && direct_iss_take)
        p2i_xrd1_iss_n <= p2i_xrd1_iss_n + 1;
    if (reset_n && direct_iss_take && !(direct_launch && direct_iss_req))
        $fatal(1, "P2I XRDISS MISMATCH: an x87 operand taken at its issue: the issue %b, asked for %b", direct_launch, direct_iss_req);
    if (reset_n && direct_iss_r && direct_active && mem_read_complete && !cancel)
        p2i_xrd1_got_n <= p2i_xrd1_got_n + 1;
    if (reset_n && direct_iss_take && !direct_iss_req)
        $display("XRD1-CHECK %0t: the data unit took an x87 read at the issue that was not asked for", $time);
    if (reset_n && direct_iss_r && direct_mem_req)
        $display("XRD1-CHECK %0t: an overlay read beside the read made at the issue", $time);
    if (reset_n && direct_chkp_r && direct_active && !direct_iss_r)
        p2i_xrd1_late_n <= p2i_xrd1_late_n + 1;
    if (reset_n && direct_chkp_r && direct_active && direct_release)
        $display("XRD1-CHECK %0t: an x87 load released before its segment check ran", $time);
end
final $display("[z486] xrd1 coverage: x87 operands read at their issue %0d, used %0d, cycles of a later segment check %0d", p2i_xrd1_iss_n, p2i_xrd1_got_n, p2i_xrd1_late_n);
// synthesis translate_on

// P2i Lab (gpflat, timing only, 2026-12-24; z486.sv): in one gate behind the word: its first dword's request asks for no word, the second one's for LOAD2,
// the third one's (m80) for LOAD3; which of them it is, registers tell. Check "P2I GPFLAT".
logic gpflat4_sim = 1'b0;
// synthesis translate_off
integer p2i_gpfx;
initial if ($value$plusargs("p2i_gpflat_break=%d", p2i_gpfx)) gpflat4_sim = (p2i_gpfx == 4);
// synthesis translate_on
`Z486_KEEP_NODE wire dmr_b = direct_active && !direct_issued_r && !direct_data_valid_r && !direct_w3_r;        // (x80: D3A is the last word's read)
`Z486_KEEP_NODE wire dmr_1 = dmr_b && !(direct_m64_r && direct_lo_valid_r);
`Z486_KEEP_NODE wire dmr_2 = dmr_b && direct_m64_r && direct_lo_valid_r && !(direct_m80_r && (direct_mid_valid_r || gpflat4_sim));
`Z486_KEEP_NODE wire dmr_3 = dmr_b && direct_m64_r && direct_lo_valid_r && direct_m80_r && direct_mid_valid_r;
assign direct_mem_req = dmr_1 || (dmr_2 && load2_word) || (dmr_3 && load3_word);
// synthesis translate_off
longint p2i_dmr_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (direct_mem_req !== (direct_active && !direct_issued_r && !direct_data_valid_r && !direct_w3_r &&
                            (!direct_m64_hi || direct_last_word || (direct_m80_mid && load2_word))))
        $fatal(1, "P2I GPFLAT MISMATCH: the x87's operand request %b, before %b (dword %b%b%b of m64 %b m80 %b, words %b%b)", direct_mem_req, !direct_mem_req,
               dmr_1, dmr_2, dmr_3, direct_m64_r, direct_m80_r, load2_word, load3_word);
    if (dmr_1) p2i_dmr_n[0] <= p2i_dmr_n[0] + 1;
    if (dmr_2 && load2_word) p2i_dmr_n[direct_m80_r ? 2 : 1] <= p2i_dmr_n[direct_m80_r ? 2 : 1] + 1;
    if (dmr_3 && load3_word) p2i_dmr_n[3] <= p2i_dmr_n[3] + 1;
end
final $display("[x87_unit] gpflat coverage: clocks with a request for the first dword %0d, an m64's second %0d, an m80's second %0d, its third %0d", p2i_dmr_n[0],
               p2i_dmr_n[1], p2i_dmr_n[2], p2i_dmr_n[3]);
// synthesis translate_on
assign direct_unread  = direct_active && !direct_issued_r && !direct_data_valid_r && !direct_w3_r;              // (limx; x80)
// store_hold also freezes the microcode ROM (microcode_rom_base_ce in z486.sv): a wait in
// the middle of a routine needs it, the stall alone only stops the execution. The second
// wait word of an m64 load uses it as the store word does.
// (st4: B35 waits for its double word: st4_void_r; B34 of a store that waits under an unmasked exception runs the cycle
// after its release)
assign store_hold = (direct_st_r && (store_word || store2_word) &&
                     ((st4_w2_r || st8_w3_r) ? (st4_w2_r && st4_void_r && st8_fit_r) : ((st_state != ST_DONE) && !u15_rel))) ||      // (st8)
                    (direct_m64_hi && direct_last_word && !direct_release) ||
                    (direct_m80_mid && load2_word && !direct_mid_take) ||
                    (direct_sw_r && status_word && !sw_ready) ||
                    (direct_cw_r && ldcw_word && !cw_sent_r && !cw_rel) ||      // (cw4: cw_rel)
                    // (R13: the ROM keeps the overlay's first word, which does nothing; if
                    // the hold ends in a fallback, the RNI word after it is the delay slot
                    // of the redirect to the 80386 routine, as in any fallback; umx: the same
                    // for a register form that waits for the FPU, and for a load; umx2: and
                    // for a store, until the FPU holds its result)
                    reg_hold || reg_umx_r ||
                    (direct_active && direct_umx_r && !direct_m64_r && !direct_release) ||
                    (direct_m64_lo && direct_umx_r && !direct_lo_take && !direct_release) ||
                    (st_wait && (!st_release || st4_w1_r));
// (m64x: a load whose two double words came is released from its first word)
assign direct_stall = (direct_active && !direct_m64_r && !direct_release) ||
                      (direct_m64_lo && !direct_lo_take && !direct_release) || store_hold;
// P2i Lab (stallx, timing only, both cores, 2026-12-24): THE X87'S STALL IN THREE PARTS. What the x87 says of a load that waits to be released, of a store
// that waits for its result and of a register form that waits for its place went through two gates here (store_hold, then this stall), then
// through the processor's stall into the word's execution. Each part now goes there by itself, one gate deep where its late signal joins
// (z486.sv: the five parts of the stall meet in the last gate of the execution and of the issue). Checks "P2I STALLX" here, "P2I STALLAST"
// in z486.sv. +p2i_stallx_break=N (simulation only, broken versions for them): 1, the last word of an m64 load does not wait for its release; 2, a store does not
// wait for the FPU under an unmasked exception; 3, a register form does not.
logic [1:0] stallx_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stallx_break=%d", stallx_break_sim)) stallx_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire ds_ld = (!direct_release && ((direct_active && !direct_m64_r) || (direct_m64_lo && !direct_lo_take) ||
                                                  (direct_m64_hi && direct_last_word && (stallx_break_sim != 2'd1)))) ||
                             (direct_m80_mid && load2_word && !direct_mid_take);
// P2i Lab (x87act, timing only, both cores, 2026-12-29): THAT THE MICROCODE RUNS, LAST. A register in the middle of the chip (uc_active) said it in front of what the word is to
// the x87, at the other side, and the answer came back: 3.3 ns of wires in front of the stall. What the word is (xw_x) is known without it; it joins at the stall.
// Checks "P2I STALLX" (below) and "P2I X87ACT". +p2i_x87act_break=N (simulation only, broken versions for them): 1, a store's left word counts; 2, the status word's.
logic [1:0] x87act_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_x87act_break=%d", x87act_break_sim)) x87act_break_sim = 2'd0;
always @(posedge clk)
    if (reset_n && ({ldcw_word, status_word, store2_word, store_word} !== ({4{act_x}} & xw_x)))
        $fatal(1, "P2I X87ACT MISMATCH: the word is to the x87 %b, by its parts %b and %b", {ldcw_word, status_word, store2_word, store_word}, act_x, xw_x);
// synthesis translate_on
`Z486_KEEP_NODE wire ds_s1 = (act_x || (x87act_break_sim == 2'd1)) && direct_st_r && (xw_x[0] || xw_x[1]);
`Z486_KEEP_NODE wire ds_s2 = (st4_w2_r || st8_w3_r) ? (st4_w2_r && st4_void_r && st8_fit_r) : ((st_state != ST_DONE) && !u15_relx);
`Z486_KEEP_NODE wire ds_s3 = st_wait && st4_w1_r && (stallx_break_sim != 2'd2);
`Z486_KEEP_NODE wire ds_r1 = (direct_sw_r && xw_x[2] && !sw_ready) || (direct_cw_r && xw_x[3] && !cw_sent_r && !cw_rel);
`Z486_KEEP_NODE wire ds_sw = st_wait && !(st_early && (strel_break_sim != 2'd3)) && (stallx_break_sim != 2'd2);         // (strel: it waits for its result)
`Z486_KEEP_NODE wire ds_st = (ds_s1 && ds_s2) || ds_s3 || (ds_sw && !st_go_x);
`Z486_KEEP_NODE wire ds_rg = reg_hold || (reg_umx_r && (stallx_break_sim != 2'd3)) || ((act_x || (x87act_break_sim == 2'd2)) && ds_r1);
assign direct_stall_p = {ds_rg, ds_st, ds_ld};
// P2i Lab (bndlast, timing only, both cores, 2026-12-24): what holds the word in a clock in which the microcode ROM moves (store_hold is 0 there): a
// load that waits to be released, and not under an unmasked exception (direct_umx_r: every such wait is a store_hold), so that what the x87's bus
// says of one (umx_go_r, tx_active) does not enter the ROM's address. Its only reader is the ROM's address (microsequencer.sv).
wire   ds_rom_w = !direct_umx_r && ((direct_active && !direct_m64_r) || (direct_m64_lo && !direct_lo_take));
assign direct_stall_rom = ds_rom_w && !(direct_valid_x && direct_ready);
// synthesis translate_off
longint p2i_stx_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((|direct_stall_p) !== direct_stall)
        $fatal(1, "P2I STALLX MISMATCH: the x87's stall %b, in its three parts %b (register, store, load)", direct_stall, direct_stall_p);
    if (!store_hold && (direct_stall_rom !== direct_stall))
        $fatal(1, "P2I BNDLAST MISMATCH: the x87's stall %b with the ROM moving, for the ROM's address %b (umx %b)", direct_stall, direct_stall_rom,
               direct_umx_r);
    for (int k = 0; k < 3; k++) if (direct_stall_p[k]) p2i_stx_n[k] <= p2i_stx_n[k] + 1;
end
final $display("[x87_unit] stallx coverage: clocks in which a load waits %0d, a store %0d, a register form or the status %0d", p2i_stx_n[0], p2i_stx_n[1],
               p2i_stx_n[2]);
// synthesis translate_on

// P2i Lab (rdcomp, timing only, 2026-12-29): THE END OF A READ FROM THE X87'S PORT IS PAGING'S IN ANY CASE: with the fpu64 x87 no direct command reads by the bridge (own_read is 0:
// a store's result comes from the unit), and none of its own commands waits while an ESC routine's read is on its way. Asking for it all the same brought a store's cancel, with the
// segment's limit behind the address of the word in EX, into the paging unit's OPR_R (42 readers; the worst paths of a compile at 110 MHz: -5.29 ns, 60 of them).
// Check "P2I RDCOMP" (below): the former expression, in every clock. +p2i_rdcomp_break (simulation only, a broken version for it): a command's write ends as a read.
logic        rdcomp_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rdcomp_break")) rdcomp_break_sim = 1'b1;
longint      p2i_rdc_n = 0;
final $display("[x87_unit] rdcomp coverage: reads that ended at the x87's port %0d", p2i_rdc_n);
// synthesis translate_on
// P2i Lab (limlast, below; Quartus 17 wants it in front of the generate block)
logic [3:0] cdr_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_limlast_break=%d", cdr_break_sim)) cdr_break_sim = 4'd0;
// synthesis translate_on
generate
if (ENABLE_X87) begin : gen_x87
    wire        cmd_valid;
    wire [10:0] cmd_fop;
    wire        cmd_ready;
    // P2i Lab, fpu64: a memory-form command still posted in the bridge when the CPU takes a
    // fault or an interrupt belongs to an instruction that is not over (its operand or result
    // goes through port cycles behind the command): the CPU abandoned it in its wait for the
    // x87 and runs it again later, so the command is dropped. Left there, the FPU would take
    // it after the instruction before it, wait for an operand that never comes and, with the
    // 486 durations, hold the CPU for ever (the handler could not start). A register form has
    // no transfer: its instruction is over once the command is posted, and the command stays.
`ifdef X87_FPU64
    // P2i Lab (limlast, timing only, both cores, 2026-12-25; z486.sv): the segment's limit check enters this gate itself, a kept node, not by way of the fault's own: the FPU's command, what stands
    // behind it, and the x87 unit's own state wait for it (-4.67 ns at 110 MHz). The same function: check below. +p2i_limlast_break=6 (simulation only, a broken version for it): it goes without a fault.
    `Z486_KEEP_NODE wire cdr_ck = cmd_valid && (cmd_fop[7:6] != 2'b11) && abort_lim_on;
    `Z486_KEEP_NODE wire cdr_nc = cmd_valid && (cmd_fop[7:6] != 2'b11) && (abort_oth || (cdr_break_sim == 4'd6));
    `Z486_KEEP_NODE wire cmd_drop = cdr_nc || (cdr_ck && (|abort_lim));
    wire        drop_nl = cdr_nc;                                                       // P2i Lab (poplim)
    // synthesis translate_off
    longint p2i_cdr_n [0:1] = '{default: 0};
    always @(posedge clk) if (reset_n) begin
        if (cmd_drop !== (abort && cmd_valid && (cmd_fop[7:6] != 2'b11)))
            $fatal(1, "P2I LIMLAST MISMATCH: the x87's waiting command %03x is dropped %b, before %b (limit check %b %b, others %b)", cmd_fop, cmd_drop, !cmd_drop, abort_lim_on, abort_lim, abort_oth);
        if (cdr_nc)                 p2i_cdr_n[0] <= p2i_cdr_n[0] + 1;
        if (cdr_ck && (|abort_lim)) p2i_cdr_n[1] <= p2i_cdr_n[1] + 1;
    end
    final $display("[x87_unit] limlast coverage: waiting commands dropped by another fault or an interrupt %0d, by the limit check %0d", p2i_cdr_n[0], p2i_cdr_n[1]);
    // synthesis translate_on
`else
    wire        cmd_drop = 1'b0;
    wire        drop_nl = 1'b0;                                                         // P2i Lab (poplim)
`endif
    wire        word_in_valid;
    wire  [3:0] word_in_be;
    wire [31:0] word_in_data;
    wire        word_in_ready;
    wire        read_req_valid;
    wire        read_req_data_port;
    wire  [3:0] read_req_be;
    wire        read_req_ready;
    wire        read_resp_valid;
    wire [31:0] read_resp_data;
    wire        ctl_busy_n, ctl_pereq;
    // A posted port write is the x87's as soon as the bridge accepts it: until
    // it dispatches, report BUSY# and PEREQ as control does for an accepted
    // command, so the coprocessor-wait microcode samples a settled protocol.
    assign busy_n = ctl_busy_n && !posted_pending;
    assign pereq  = ctl_pereq || posted_pending;

    // The direct command has the bridge to itself: no ESC routine (the only
    // source of paging's x87 cycles) runs while it waits. Paging sees neither
    // its acceptance nor its completion.
    assign req_accepted = br_accepted && !dcmd_sel;
    assign req_complete = br_complete && !dcmd_sel;
    assign req_read_complete = ST_SPEC ? (br_read_complete || (rdcomp_break_sim && br_complete)) : (br_read_complete && !dcmd_sel);                      // (rdcomp)
    // synthesis translate_off
    always @(posedge clk) if (reset_n) begin
        if (req_read_complete !== (br_read_complete && !dcmd_sel))
            $fatal(1, "P2I RDCOMP MISMATCH: a read from the x87's port ends %b, before %b (a direct command waits %b, a store's %b %b)", req_read_complete, !req_read_complete,
                   dcmd_pending_r, st_cmd, st_read_req);
        if (br_read_complete) p2i_rdc_n <= p2i_rdc_n + 1;
    end
    // synthesis translate_on
    // P2i Lab (brdat, space only, 2026-12-23): the CPU takes an answer in the clock in which the bridge says that it is there (BR_COMPLETE; bus_unit,
    // paging_unit: with the read's completion alone), and x87_control's register, which changes with the next read only, still holds it then:
    // the bridge's copy is not read any more. Nor does anybody read the upper bits of a command that is written (x87_bridge: cmd_fop).
    // Check "P2I BRDAT": the answer against that copy, the command and the operand's word against what was written before.
    wire [31:0] br_copy;
`ifdef X87_FPU64
    assign br_rdata = (ct_brk == 4'd7) ? {read_resp_data[15:0], read_resp_data[31:16]} : read_resp_data;
`else
    assign br_rdata = br_copy;
`endif
    // synthesis translate_off
    logic [31:0] p2i_bw = 32'h0;
    int          p2i_bw_n = 0, p2i_br_n = 0;
    always @(posedge clk) if (reset_n) begin
        if (br_accepted) p2i_bw <= own_cmd ? {21'd0, direct_fop} : req_wdata;
        if ((br_read_complete && (br_rdata !== br_copy)) || (word_in_valid && (word_in_data !== p2i_bw)) || (cmd_valid && (cmd_fop !== p2i_bw[10:0])))
            $fatal(1, "P2I BRDAT MISMATCH: answer %b %08x (%08x), operand %b %08x, command %b %03x (%08x)", br_read_complete, br_rdata, br_copy,
                   word_in_valid, word_in_data, cmd_valid, cmd_fop, p2i_bw);
        if (br_read_complete) p2i_br_n <= p2i_br_n + 1;
        if (br_accepted && own_cmd) p2i_bw_n <= p2i_bw_n + 1;
    end
    final $display("[z486] brdat coverage: %0d answers read, %0d commands of register forms", p2i_br_n, p2i_bw_n);
    // synthesis translate_on
    assign req_rdata = br_rdata;
    assign store_opr_commit = st_got || status_commit;
    assign store_opr_data = status_commit ? {16'h0, status_cw ? cw_now : sw_now} :
                            ST_SPEC ? st_unit_data : br_rdata;
    x87_bridge bridge (
        .clk(clk), .reset(!reset_n),
        .req_valid(own_cmd || own_read || (!dcmd_sel && req_valid)),
        .req_data_port(own_cmd ? 1'b0 : own_read ? 1'b1 : req_data_port),
        .req_write(own_cmd || (!dcmd_sel && req_write)),
        .req_be(own_cmd ? 4'h3 : own_read ? 4'hF : req_be),
        .req_wdata({req_wdata[31:11], (own_cmd && (ct_brk != 4'd8)) ? direct_fop : req_wdata[10:0]}),      // P2i Lab (brdat)
        .req_accepted(br_accepted), .req_complete(br_complete),
        .req_read_complete(br_read_complete), .req_rdata(br_copy),
        .posted_pending(posted_pending), .idle(br_idle),
        .cmd_valid(cmd_valid), .cmd_fop(cmd_fop), .cmd_ready(cmd_ready),
        .cmd_drop(cmd_drop),
        .word_in_valid(word_in_valid), .word_in_be(word_in_be),
        .word_in_data(word_in_data), .word_in_ready(word_in_ready),
        .read_req_valid(read_req_valid),
        .read_req_data_port(read_req_data_port), .read_req_be(read_req_be),
        .read_req_ready(read_req_ready), .read_resp_valid(read_resp_valid),
        .read_resp_data(read_resp_data)
    );

    x87_control control (
        .clk(clk), .reset(!reset_n),
`ifdef X87_FPU64
        .cpu_abort(abort), .cmd_drop(cmd_drop), .cpu_ne(x87_ne),
        .abort_nl(abort_oth), .abort_lim(abort_lim_x), .drop_nl(drop_nl), .spec_drop_nl(spec_drop_nl),      // P2i Lab (poplim)
        .t_rate(t_rate), .t_credit(t_credit), .t_extra(t_extra),
        .t_take(t_take), .t_take_v(t_take_v), .t_over(t_over), .t_over_v(t_over_v),
        .t_lim(t_lim), .t_lim_grow(t_lim_grow), .t_ecross(t_ecross),
        .t_hold(t_hold), .t_wait(t_wait), .t_pend(t_pend), .t_late(t_late),
`endif
        .cmd_valid(cmd_valid), .cmd_fop(cmd_fop), .cmd_ready(cmd_ready),
`ifdef X87_FPU64
        // (umx: a waiting load hands its operand over with its release only)
        .direct_m32_valid((direct_valid_x && (!direct_umx_r || umx_go_r)) || spec_valid || cw_valid || st_iss || rg_iss || reg_dq),
        .direct_m32_fop((st_iss_s || rg_iss_e) ? iss_fop : direct_fop),      // P2i Lab (st4, x87canc, fopsel, rgiss)
        .rg_drop(rg_drop),                                     // P2i Lab (rgiss)
        // P2i Lab (dopnd, space only, 2026-12-23): the operand's registers as they are, and the word of an FLDCW or of an m16 integer (cwsel,
        // fint) beside them: x87_control puts each at its place, from the form. Check "P2I DOPND" (there).
        .direct_m32_data(direct_data_r), .direct_m32_ready(direct_ready), .direct_lo(direct_lo_r), .direct_mid(direct_mid_r),
        .direct_word(cw_form), .direct_w16((direct_m16_r && (fint_break_sim == 2'd1)) ? 16'h0 : split_rdata[15:0]),
        .direct_m64(direct_m64_r && !cw_form), .direct_m80(direct_m80_r && !cw_form),
        .direct_x3(direct_w3_r && (x80_break_sim != 3'd3)),      // P2i Lab (x80)
        .direct_m32_free(direct_free), .direct_m32_free1(direct_free1),      // P2i Lab (x87sl, cw4)
        .dl_go(dl_go), .dl_any(dl_any), .dl_data(dl_data), .dl_infl(dl_infl), .dl_ok(dl_ok), .dl_room(dl_room),      // P2i Lab (dl)
        .direct_one(direct_m64_r || (direct_cw_r && !direct_m16_r)),      // P2i Lab (xq2, fint)
        .direct_cw(cw_valid && !direct_m16_r), .direct_cw_form(cw_form && !direct_m16_r), .cw_now(cw_now),      // (cwsel)
        .direct_spec((ST_SPEC && spec_pending_r) || st_iss_s), .spec_go(spec_go), .spec_drop(spec_drop),      // (x87canc, fopsel)
        .spec_res(spec_res), .spec_stop(spec_stop), .st_sx(st_sx), .st_sa(st_sa), .st_sb(st_sb), .st_pre(st_pre),       // P2i Lab (st4: st_pre)
        .st_unit_valid(st_unit_valid), .st_unit_data(st_unit_data), .st_take(st_take),
        .quiet(sw_quiet), .cw_quiet(cw_quiet), .sw_now(sw_now), .queue_safe_iss(queue_safe_iss),
        .p3_quiet(p3_quiet), .p3_st(p3_st),
`else
        .direct_m32_valid(direct_valid), .direct_m32_fop(direct_fop),
        .direct_m32_data(direct_data_r), .direct_m32_ready(direct_ready),
`endif
        .word_in_valid(word_in_valid), .word_in_be(word_in_be),
        .word_in_data(word_in_data), .word_in_ready(word_in_ready),
        .read_req_valid(read_req_valid),
        .read_req_data_port(read_req_data_port), .read_req_be(read_req_be),
        .read_req_ready(read_req_ready), .read_resp_valid(read_resp_valid),
        .read_resp_data(read_resp_data),
        .busy_n(ctl_busy_n), .pereq(ctl_pereq), .error_n(error_n),
        .queue_safe(queue_safe), .debug_state(debug_state)
    );
`ifndef X87_FPU64
    assign direct_free = 1'b0;
    assign direct_free1 = 1'b0;
    assign dl_ok = 1'b0;                // P2i Lab (dl)
    assign dl_room = 1'b0;
    assign queue_safe_iss = queue_safe;
    assign cw_now = 16'h0;
    assign st_unit_valid = 1'b0;
    assign st_unit_data = 32'h0;
    assign spec_res = 1'b0;
    assign spec_stop = 1'b0;
    assign {st_sx, st_sa, st_sb} = 3'd0;      // (strel)
    assign st_pre = 1'b0;
    assign sw_quiet = 1'b0;
    assign cw_quiet = 1'b0;
    assign p3_quiet = 1'b0;
    assign p3_st = 1'b0;
    assign sw_now = 16'h0;
    assign t_take = 25'd0;
    assign t_take_v = 1'b0;
    assign t_over = 25'd0;
    assign t_over_v = 1'b0;
    assign t_lim = 25'd0;
    assign t_lim_grow = 1'b0;
    assign t_ecross = 1'b0;
    assign t_hold = 1'b0;
    assign t_wait = 1'b0;
    assign t_pend = 1'b0;
    assign t_late = 1'b0;
`endif
end else begin : gen_no_x87
    assign direct_free = 1'b0;
    assign direct_free1 = 1'b0;
    assign dl_ok = 1'b0;                // P2i Lab (dl)
    assign dl_room = 1'b0;
    assign cw_now = 16'h0;
    assign st_unit_valid = 1'b0;
    assign st_unit_data = 32'h0;
    assign spec_res = 1'b0;
    assign spec_stop = 1'b0;
    assign {st_sx, st_sa, st_sb} = 3'd0;      // (strel)
    assign st_pre = 1'b0;
    assign sw_quiet = 1'b0;
    assign p3_quiet = 1'b0;
    assign p3_st = 1'b0;
    assign cw_quiet = 1'b0;
    assign sw_now = 16'h0;
    assign t_take = 25'd0;
    assign t_take_v = 1'b0;
    assign t_over = 25'd0;
    assign t_over_v = 1'b0;
    assign t_lim = 25'd0;
    assign t_lim_grow = 1'b0;
    assign t_ecross = 1'b0;
    assign t_hold = 1'b0;
    assign t_wait = 1'b0;
    assign t_pend = 1'b0;
    assign t_late = 1'b0;
    assign req_accepted = 1'b0;
    assign req_complete = 1'b0;
    assign store_opr_commit = 1'b0;
    assign store_opr_data = 32'h0;
    assign br_accepted = 1'b0;
    assign br_read_complete = 1'b0;
    assign br_rdata = 32'h0;
    assign br_complete = 1'b0;
    assign posted_pending = 1'b0;
    assign br_idle = 1'b1;
    assign req_read_complete = 1'b0;
    assign req_rdata = 32'h0;
    assign busy_n = 1'b1;
    assign pereq = 1'b0;
    assign error_n = 1'b1;
    assign queue_safe = 1'b0;
    assign queue_safe_iss = 1'b0;
    assign direct_ready = 1'b0;
    assign debug_state = 32'h8000_0000;
end
endgenerate

// P2i Lab: the direct m64 load needs the 64-bit direct command of the fpu64 x87.
`ifdef X87_FPU64
localparam DIRECT_M64_OK = 1'b1;
`else
localparam DIRECT_M64_OK = 1'b0;
`endif

// P2i Lab: with the fpu64 x87 the direct m32 store is taken only with every exception masked
// (queue_safe): it reads the data port without PEREQ and cannot be stopped by an unmasked
// exception.
`ifdef X87_FPU64
wire direct_st_ok = queue_safe_iss;   // P2i Lab (cwla)
`else
wire direct_st_ok = busy_n || queue_safe;
`endif

// P2i Lab (R13): the direct paths behind a posted write (register forms held by reg_hold, stores,
// FLDCW). R14: at every rate. (R13 kept them to Fast: with the 486 durations they made chains of
// register forms faster than a 486, the pacer's credit leaking into the FPU's start; fpu_core
// header. The pacer now absorbs the credit at each command and counts no time while a command
// waits, so the instructions that run while a held command waits keep their 486 place.)
wire         behind_ok = ST_SPEC;
// The issuing instruction is a store that goes direct
wire         st_launch = ENABLE_X87 && direct_candidate && direct_store && (!direct_store64 || DIRECT_M64_OK) &&
                         direct_allowed && error_n && (direct_st_ok || st_umx_en) &&
                         (behind_ok || (!posted_pending && !dcmd_pending_r)) && st_idle;

// P2i Lab (cw4): the issuing FLDCW or m16 integer form goes direct: every exception masked and no error (the queue then takes its
// command); R13: behind a posted write too (cw_valid waits for it); an FLDCW also with the FPU free under an unmasked exception
wire         cw_launch = ST_SPEC && ENABLE_X87 && direct_candidate && direct_ldcw && direct_allowed && error_n &&
                         (queue_safe_iss || (umx_en && umx_go && !direct_m16 && !cw4u_off_sim)) &&
                         (behind_ok || (!posted_pending && !dcmd_pending_r)) && st_idle;
wire         cw4_void_n = direct_ldcw && !cw_launch && (cw4_break_sim != 2'd1);      // its first word's read is void: it falls back

// P2i Lab (dl, the Fast core): an m32 form that issues now may go as a direct load (its command then goes to the queue in the clock in
// which its operand comes, whatever else happens): the Fast setting, CR0 allows the x87, every exception masked, no error, no
// change of the control word queued or under way and no operand word expected (dl_ok, x87_control), nothing in the bridge or on its way
// to it. dl_infl: what may still be on its way to the queue at that issue, one command at most: the register form's before it (reg_dq0), the
// m32 form's of the overlay (direct_active) or another such load's (dl_any). (An FLDCW's and a waiting store's go before their last word.)
logic        dl_ok;                // x87_control
wire         dl_infl = dcmd_pending_r || direct_active || dl_any;
`ifdef P2I_CORE_FAST
// P2i Lab (dlreq, timing only, the Fast core, 2026-12-25): a request on its way to the x87's port (req_rq, dlm) forbids it too: that joins in data_access.sv (d2_cand_x0), beside the instruction in D2.
assign       dl_mode = xq2r_on_r && ENABLE_X87 && !dl_off_sim && direct_allowed && !posted_pending &&
                       !(dcmd_pending_r && !reg_dq0) && dl_ok;
// synthesis translate_off
logic        p2i_dl_early_r = 1'b0;
always @(posedge clk) begin
    if (reset_n && dl_go && (!dl_any || direct_valid_x || direct_active || spec_pending_r || cw_valid || direct_cw_r || direct_st_r || st_iss_s ||
                             dcmd_pending_r || reg_umx_r || posted_pending || req_valid || cancel))
        $fatal(1, "P2I DL MISMATCH: the command of an m32 form gone as a direct load meets another operation (load %b %b store %b %b word %b %b register %b %b bridge %b %b cancel %b)",
               direct_valid_x, direct_active, spec_pending_r, direct_st_r, cw_valid, direct_cw_r, dcmd_pending_r, reg_umx_r, posted_pending, req_valid, cancel);
    // P2I DLM (dlm): "a request stands" without the x87's switch, which direct_allowed has already: the same answer
    if (reset_n && ((dl_mode && !req_rq) !== (xq2r_on_r && ENABLE_X87 && !dl_off_sim && direct_allowed && !posted_pending && !req_valid &&     // (dlreq)
                                 !(dcmd_pending_r && !reg_dq0) && dl_ok)))
        $fatal(1, "P2I DLM MISMATCH: an m32 form may go as a direct load: %b (request %b, of the x87 %b, allowed %b)", dl_mode, req_rq, req_valid, direct_allowed);
    if (reset_n && dl_flt && dcmd_pending_r && (own_cmd || reg_dq))
        $fatal(1, "P2I DL MISMATCH: a register form's command goes in the clock of the fault of the load before it");
    // an x87 instruction behind such a load issues when the operand is there, or in the clock in which it is found past its
    // segment's limit: the fault comes a clock later
    p2i_dl_early_r <= reset_n && direct_launch && dl_any && !dl_go;
    if (reset_n && p2i_dl_early_r && !dl_flt)
        $fatal(1, "P2I DL MISMATCH: an issue behind an m32 form's load that is not over");
end
// synthesis translate_on
`else
assign       dl_mode = 1'b0;
`endif

// P2i Lab (st4): the words of a short store and whether their bus operation is void (see st_cmd above)
`ifdef P2I_CORE_FAST
// (direct_free: registers alone; an m32 load or an FLDCW in execution uses the queue itself: the command then goes in the cycle
// after, as a register form's command that the bridge takes or holds goes first)
// (x87canc: what the queue is given is chosen without the flush, st_iss_c: no other command can come in such a clock, nothing being
// in progress; whether it is given waits for it)
// P2i Lab (fopsel, timing only, 2026-12-18): the FOP and the kind of the command stood behind the issue itself (466 loads, one of
// the last signals of the clock), though the queue's place is written in every clock in which it is free and counts only with the
// command's valid. They are now chosen by "a short store in D2 could give its command": true in other clocks too, but never in one
// in which the queue takes another command (an operand: direct_active; an FLDCW's: direct_cw_r; a register form's: dcmd_pending_r;
// the command of a store that waited: spec_pending_r). Check "P2I FOPSEL MISMATCH". +p2i_fopsel_break (simulation only, a broken
// version for it): without the last of these.
logic        fopsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fopsel_break")) fopsel_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (stale64, 2026-12-23): direct_m64_r, which keeps the queue's second place from an m64 load's command (direct_one), stands after a fault of
// such a load until the next issue (x87canc): the command of a store that was the very first instruction of the handler, given at its issue
// with another command still in the first place, was refused and lost, and the store waited for ever. Such a one now goes in the clock after.
// Test: tests/p2i/p2i_x87_stale64. +p2i_stale64_break (simulation only, a broken version for it): as before.
wire         xq_iss_ok = direct_free && !direct_active && !(direct_m64_r && !stale64_break_sim) && !direct_cw_r && !dl_any;      // (dl)
wire         st_iss_e = st_launch && (direct_st4 || direct_st8) && direct_st_ok && xq_iss_ok &&
                        ((!posted_pending && !dcmd_pending_r) || (st4_break_sim == 4'd5)) && !st4q_off_sim;
assign       st_iss_s = st_iss_e && (!spec_pending_r || fopsel_break_sim);
assign       st_iss_c = direct_launch && st_iss_e;
// P2i Lab (rgiss): see rg_iss_e above
assign       rg_iss_e = ENABLE_X87 && direct_candidate && direct_reg && direct_allowed && xq2r_on_r && !rgiss_off_sim &&
                        ((rgiss_break_sim == 2'd3) ? direct_free : xq_iss_ok) && !posted_pending && !dcmd_pending_r && !spec_pending_r;
assign       rg_iss   = direct_launch && rg_iss_e;
assign       rg_drop  = rg_iss_r && first_lim && (rgiss_break_sim != 2'd1);
always_ff @(posedge clk)
    rg_iss_r <= reset_n && rg_iss;
// synthesis translate_off
// "P2I RGISS": what the queue and the bridge were given for the register form in execution
int     p2i_rg_c = 0;                   // its commands so far
longint p2i_rg_n = 0, p2i_rg_a = 0, p2i_rg_l = 0;
wire    p2i_rg_now = reg_dq || (dcmd_pending_r && own_cmd && br_accepted);
always @(posedge clk) if (reset_n) begin
    if (rg_iss && (!direct_ready || direct_valid_x || spec_valid || cw_valid || st_iss || reg_dq || dl_go || !queue_safe_iss || reg_umx_r))
        $fatal(1, "P2I RGISS MISMATCH: the queue is not free for the command of a register form that issues (ready %b load %b store %b %b word %b register %b %b direct load %b masks %b)",
               direct_ready, direct_valid_x, spec_valid, st_iss, cw_valid, reg_dq, reg_umx_r, dl_go, queue_safe_iss);
    if (rg_iss_r && !direct_reg_r)
        $fatal(1, "P2I RGISS MISMATCH: the command of a register form that did not go direct");
    if (rg_iss_r && cancel && !first_lim)
        $fatal(1, "P2I RGISS MISMATCH: a register form ended by something else than its own limit's fault, its command is in the queue");
    if (direct_launch && direct_reg_r && (p2i_rg_c + p2i_rg_now != 1))
        $fatal(1, "P2I RGISS MISMATCH: a register form over with %0d commands (%03x)", p2i_rg_c + p2i_rg_now, direct_fop);
    if (cancel && direct_reg_r && first_lim && (p2i_rg_c + p2i_rg_now - rg_drop != 0))
        $fatal(1, "P2I RGISS MISMATCH: the fault of a register form's own limit, and its command goes to the FPU (%03x)", direct_fop);
    p2i_rg_c <= direct_launch ? (rg_iss ? 1 : 0) : p2i_rg_c + p2i_rg_now - rg_drop;
    if (direct_launch && direct_reg_r) p2i_rg_n <= p2i_rg_n + 1;
    if (rg_iss) p2i_rg_a <= p2i_rg_a + 1;
    if (rg_drop) p2i_rg_l <= p2i_rg_l + 1;
    if (rg_iss && (&p2i_rg_a[19:0]))
        $display("[x87_unit] rgiss coverage: register forms %0d, their command at the issue %0d, ended by their limit %0d", p2i_rg_n, p2i_rg_a, p2i_rg_l);
end
final $display("[x87_unit] rgiss coverage: register forms %0d, their command at the issue %0d, ended by their limit %0d", p2i_rg_n, p2i_rg_a, p2i_rg_l);
// synthesis translate_on
// synthesis translate_off
longint p2i_fopsel_n = 0, p2i_fopsel_s = 0;
wire    p2i_fopsel_take = direct_ready && ((direct_valid_x && (!direct_umx_r || umx_go_r)) || spec_valid || cw_valid || st_iss || rg_iss || reg_dq);
always @(posedge clk) begin
    if (reset_n && p2i_fopsel_take) p2i_fopsel_n <= p2i_fopsel_n + 1;
    if (reset_n && st_iss_s && !direct_launch) p2i_fopsel_s <= p2i_fopsel_s + 1;
    if (reset_n && p2i_fopsel_take && ({st_iss_s, rg_iss_e} !== {st_iss_c, rg_iss}))                                      // (rgiss)
        $fatal(1, "P2I FOPSEL MISMATCH: a command for the queue, of the store (register form) that issues %b%b, by the issue %b%b (waiting %b word %b operand %b register %b)",
               st_iss_s, rg_iss_e, st_iss_c, rg_iss, spec_valid, cw_valid, direct_valid_x, reg_dq);
end
final $display("[x87_unit] fopsel coverage: commands %0d, a short store ready in D2 without its issue %0d", p2i_fopsel_n, p2i_fopsel_s);
// synthesis translate_on
assign       st_iss = st_iss_c;                                             // (xcanc: no instruction issues in a clock with a cancel)
// synthesis translate_off
longint p2i_xcc_n = 0, p2i_xcc_w = 0;
always @(posedge clk) begin
    if (reset_n && cancel && !cancel_x) p2i_xcc_n <= p2i_xcc_n + 1;
    if (reset_n && cancel && (spec_pending_r || direct_st_r || direct_cw_r)) p2i_xcc_w <= p2i_xcc_w + 1;
    if (reset_n && cancel_x && !cancel) $fatal(1, "P2I XCANC MISMATCH: a fault or an interrupt without a cancel");
    if (reset_n && direct_st_r && (cancel !== (cancel_o || abort_lim_x)))                                                         // (poplim)
        $fatal(1, "P2I POPLIM MISMATCH: a direct store is cancelled %b, by its parts %b, limit check %b", cancel, cancel_o, abort_lim_x);
    if (reset_n && direct_st_r && store2_go && (st_state == ST_IDLE) && !st8_w3_r && abort_lim_x)
        $fatal(1, "P2I POPLIM MISMATCH: the limit check refuses a store whose second word is taken");
    if (reset_n && cancel && (!cancel_x || xcanc_break_sim) &&
        (spec_pending_r || (direct_st_r && (st4_w2_r || store_go || store2_go || st8_w3_r)) || (direct_cw_r && ldcw_go) || st_iss_c))
        $fatal(1, "P2I XCANC MISMATCH: the word in EX flushes in a clock of a store or an FLDCW (command waiting %b store %b words %b%b go %b %b FLDCW %b %b issue %b)",
               spec_pending_r, direct_st_r, st4_w2_r, st8_w3_r, store_go, store2_go, direct_cw_r, ldcw_go, st_iss_c);
end
final $display("[x87_unit] xcanc coverage: flushes by the word in EX %0d, cancels with a store or an FLDCW in progress %0d", p2i_xcc_n, p2i_xcc_w);
// synthesis translate_on
wire         st4_look = st_pre && (st_gone_r || st4_chk_over);      // the double word is at x87_control in the next cycle
// P2i Lab (xlast, below): the next value of st4_void_r at an issue, in a clock in which the word in execution is over, and in another
`Z486_KEEP_NODE wire xl_void_l  = ((direct_st4 || direct_st8) && !(st_launch && direct_st_ok) && (st4_break_sim != 4'd1)) || cw4_void_n;
`Z486_KEEP_NODE wire xl_void_e1 = st4_w1_r ? ((st4_break_sim != 4'd4) || direct_st_r) :
                                  st4_w2_r && st8_r && direct_st_r && !st8_fit_r && (st8_break_sim != 3'd2);
`Z486_KEEP_NODE wire xl_void_e0 = st4_w1_r ? !(direct_st_r && !st_abandon && (!st_umx_r || st_rel_r || st_release)) && (st4_break_sim != 4'd1) :
                                  st4_w2_r ? !(direct_st_r && (st4_look || st_got || !st4_void_r || ((st4_break_sim == 4'd2) && (st_cmd || st_gone_r)))) : st4_void_r;
always_ff @(posedge clk)
    if (!reset_n) st4_void_r <= 1'b0;
    else          st4_void_r <= direct_launch ? xl_void_l : (!cancel && (st4_exec ? xl_void_e1 : xl_void_e0));
// synthesis translate_off
logic p2i_xl_void;                      // the former statements (below, xlast)
always @(posedge clk) begin
    if (!reset_n || cancel)  p2i_xl_void <= 1'b0;
    else if (direct_launch)  p2i_xl_void <= ((direct_st4 || direct_st8) && !(st_launch && direct_st_ok) && (st4_break_sim != 4'd1)) || cw4_void_n;
    else if (st4_w1_r)       p2i_xl_void <= (st4_exec ? ((st4_break_sim != 4'd4) || direct_st_r)
                                                      : !(direct_st_r && !st_abandon && (!st_umx_r || st_rel_r || st_release))) &&
                                            ((st4_break_sim != 4'd1) || st4_exec);
    else if (st4_w2_r)       p2i_xl_void <= st4_exec ? (st8_r && direct_st_r && !st8_fit_r && (st8_break_sim != 3'd2))
                                                     : !(direct_st_r && (st4_look || st_got || !st4_void_r ||
                                                                         ((st4_break_sim == 4'd2) && (st_cmd || st_gone_r))));
    else if (st4_exec)       p2i_xl_void <= 1'b0;
    if (reset_n && (p2i_xl_void !== st4_void_r))
        $fatal(1, "P2I XLAST MISMATCH: the operation of a short store's word is void %b, before %b", st4_void_r, p2i_xl_void);
end
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n || cancel) begin
        st4_w1_r   <= 1'b0;
        st4_w2_r   <= 1'b0;
        st8_r      <= 1'b0;
        st8_w3_r   <= 1'b0;
        st8_two_r  <= 1'b0;
        st8_fit_r  <= 1'b1;
        st10_r     <= 1'b0;
    end else if (direct_launch) begin
        st4_w1_r   <= direct_st4 || direct_st8;
        st4_w2_r   <= 1'b0;
        st8_r      <= direct_st8;
        st8_w3_r   <= 1'b0;
        st8_two_r  <= 1'b0;
        st8_fit_r  <= 1'b1;
        st10_r     <= direct_st10;                                  // P2i Lab (x80)
    end else if (st4_w1_r) begin
        // B34: its check may go once the store is released (umx2); it was made (or the store fell back): B35 waits
        st4_w1_r   <= !st4_exec;
        st4_w2_r   <= st4_exec;
        if (st4_exec) st8_fit_r <= !st8_r || (st10_r ? (st10_fit || (x80_break_sim == 3'd1)) : st8_fit) || (st8_break_sim == 3'd1);       // (st8, x80: B40 was presented in this cycle)
    end else if (st4_w2_r) begin
        // B35: its write goes in the next cycle if the double word is there then
        // (st8: B42's write goes from its first cycle on: B41 took the first double word. A store that fell back goes on at B44)
        st4_w2_r   <= !st4_exec;
        st8_w3_r   <= st4_exec && st8_r && direct_st_r;
        if (st4_exec && !st8_fit_r) st10_r <= 1'b0;                 // (x80: D42 is the delay slot of the jump to D48: no D43 behind it)
    end else if (st8_w3_r) begin
        st8_w3_r   <= !st4_exec || st10_r;                          // (x80: D43 behind D42)
        st8_two_r  <= !st4_exec && (st8_two_r || st8_take);
        if (st4_exec) st10_r <= 1'b0;
    end
end
wire   xl_spec_l = !st_iss_e;                                               // (xlast: under an issue, !st_iss)
assign st8_split = st4_w2_r && st8_r && direct_st_r && !st8_fit_r;
assign st8_take  = st8_w3_r && !st8_two_r;
assign st4_void = st4_void_r;
assign st4_fwd  = (st4_w2_r && (st_state == ST_READ) && (st4_break_sim != 4'd3)) ||
                  (st8_w3_r && !st8_two_r && (st8_break_sim != 3'd3) &&     // (st8)
                   !((x80_break_sim == 3'd6) && direct_m80st_sim && !st10_r));
assign st4_data = st_unit_data;
// synthesis translate_off
int p2i_st4_q = 0, p2i_st4_n = 0, p2i_st4_late = 0, p2i_st4_umx = 0, p2i_st4_fb = 0, p2i_st4_wait = 0, p2i_st4_busy = 0;
reg p2i_st4_late_r = 1'b0;
int p2i_st8_n = 0, p2i_st8_late = 0, p2i_st8_split = 0, p2i_st8_fb = 0;
// P2i Lab (x80): the short store entered at D40 (z486.sv's checks ask it); what became of the m80 forms
int p2i_x80_s [0:3] = '{default: 0}, p2i_x80_l [0:2] = '{default: 0};
logic ld10_f_r;                             // (the m80 load in execution entered at D38, and none of its words has executed yet)
always_ff @(posedge clk)
    if (!reset_n || cancel) ld10_f_r <= 1'b0;
    else if (direct_launch) ld10_f_r <= direct_m80 && m64x_iss;
    else if (st4_exec)      ld10_f_r <= 1'b0;
always_ff @(posedge clk) begin
    if (direct_launch) direct_m80st_sim <= direct_st10;
    if (reset_n && !cancel) begin
        if (st8_w3_r && st4_exec && direct_st_r && st8_fit_r && direct_m80st_sim && !st10_r) begin
            p2i_x80_s[0] <= p2i_x80_s[0] + 1;
            if (st8_two_r) p2i_x80_s[1] <= p2i_x80_s[1] + 1;
        end
        if (st8_split && st4_exec && direct_m80st_sim) p2i_x80_s[2] <= p2i_x80_s[2] + 1;
        if (st4_w2_r && direct_m80st_sim && st4_exec && !direct_st_r) p2i_x80_s[3] <= p2i_x80_s[3] + 1;
        if (ld10_f_r && st4_exec) begin
            if (!direct_active)    p2i_x80_l[2] <= p2i_x80_l[2] + 1;
            else if (direct_w10_r) p2i_x80_l[0] <= p2i_x80_l[0] + 1;
            else                   p2i_x80_l[1] <= p2i_x80_l[1] + 1;
        end
        if (direct_w3_r && direct_active && direct_mem_req)
            $fatal(1, "P2I X80: a read of the x87's own for the last word of an m80 load");
        if (direct_w3_r && direct_active && (!direct_m80_r || !direct_mid_valid_r || !direct_lo_valid_r))
            $fatal(1, "P2I X80: an m80 load whose two double words are taken: m80 %b, low %b, middle %b", direct_m80_r, direct_lo_valid_r, direct_mid_valid_r);
        if (direct_release && direct_m80_r && m64x_entry && !direct_w3_r && direct_w10_r)
            $fatal(1, "P2I X80: an m80 load goes to the x87 without its last word");
    end
end
final if ((p2i_x80_s[0] + p2i_x80_s[2] + p2i_x80_s[3] + p2i_x80_l[0] + p2i_x80_l[1] + p2i_x80_l[2]) != 0)
    $display("[x87_unit] x80 coverage: m80 stores in five words %0d, their last word from OPR_R %0d, split %0d, fell back %0d; m80 loads with two double words at once %0d, with the low one alone %0d, fell back %0d",
             p2i_x80_s[0], p2i_x80_s[1], p2i_x80_s[2], p2i_x80_s[3], p2i_x80_l[0], p2i_x80_l[1], p2i_x80_l[2]);
always_ff @(posedge clk) begin
    if (reset_n && st4_w2_r && direct_st_r && !st4_void_r && (st4_break_sim == 4'd0) &&
        !((st_state == ST_DONE) || ((st_state == ST_READ) && st_unit_valid)))
        $fatal(1, "P2I ST4: the write goes without its double word (state %0d, at x87_control %0d)", st_state, st_unit_valid);
    if (reset_n && st4_w1_r && !st4_void_r && (st4_break_sim == 4'd0) && !(direct_st_r && (!st_umx_r || st_rel_r)))
        $fatal(1, "P2I ST4: the check of a store that may fall back (direct %0d umx %0d released %0d)", direct_st_r, st_umx_r, st_rel_r);
    if (reset_n && st_iss) p2i_st4_q <= p2i_st4_q + 1;
    if (reset_n && st_iss && (!direct_ready || spec_valid || cw_valid || direct_valid_x))
        $fatal(1, "P2I ST4: the queue is not free for the command of an issue (ready %0d, store %0d, FLDCW %0d, load %0d)",
               direct_ready, spec_valid, cw_valid, direct_valid_x);
    if (reset_n && direct_launch && cancel)
        $fatal(1, "P2I ST4: an issue in the cycle of a cancel");
    if (reset_n && direct_launch && (st4_w1_r || (st4_w2_r && (!st4_exec || st8_r)) || (st8_w3_r && (!st4_exec || st10_r))))
        $fatal(1, "P2I ST4: an issue while a short store runs (%0d %0d %0d)", st4_w1_r, st4_w2_r, st8_w3_r);
    if (reset_n && st8_take && (st_unit_valid == st4_void_r) && (st8_break_sim == 3'd0))
        $fatal(1, "P2I ST8: the high double word is not at x87_control in B42");
    if (reset_n && st8_take && !st4_void_r && (st_state != ST_DONE) && (st8_break_sim == 3'd0))
        $fatal(1, "P2I ST8: B42 runs while the first double word is not taken (state %0d)", st_state);
    if (reset_n && !cancel) begin
        if (st8_w3_r && st4_exec && direct_st_r && st8_fit_r && !direct_m80st_sim) begin       // (x80)
            p2i_st8_n <= p2i_st8_n + 1;
            if (st8_two_r) p2i_st8_late <= p2i_st8_late + 1;
        end
        if (st8_split && st4_exec) p2i_st8_split <= p2i_st8_split + 1;
        if (st4_w2_r && st8_r && st4_exec && !direct_st_r) p2i_st8_fb <= p2i_st8_fb + 1;
    end
    if (reset_n && !cancel) begin
        if (st4_w2_r && st4_exec && direct_st_r && !st8_r) begin
            p2i_st4_n <= p2i_st4_n + 1;
            if (st_state == ST_DONE) p2i_st4_late <= p2i_st4_late + 1;
            if (st_umx_r) p2i_st4_umx <= p2i_st4_umx + 1;
        end
        if (st4_w2_r && st4_exec && !direct_st_r && !st8_r) p2i_st4_fb <= p2i_st4_fb + 1;
        if (st4_w2_r && !st4_exec && st4_void_r) p2i_st4_wait <= p2i_st4_wait + 1;
        if (st4_w2_r && !st4_exec && !st4_void_r) p2i_st4_busy <= p2i_st4_busy + 1;
    end
end
final $display("[z486] st8 coverage: %0d short m64 stores (%0d with their high double word from OPR_R), %0d split, %0d fell back",
               p2i_st8_n, p2i_st8_late, p2i_st8_split, p2i_st8_fb);
final $display("[z486] st4 coverage: %0d short stores (%0d with their command queued at the issue, %0d with their double word from OPR_R, %0d under an unmasked exception), %0d fell back; B35 waited %0d cycles for a double word, %0d for its write",
               p2i_st4_n, p2i_st4_q, p2i_st4_late, p2i_st4_umx, p2i_st4_fb, p2i_st4_wait, p2i_st4_busy);
// synthesis translate_on
`else
wire   xl_spec_l  = 1'b1;
assign st_iss     = 1'b0;
assign st_iss_c   = 1'b0;
assign st_iss_s   = 1'b0;                       // (fopsel)
assign rg_iss_e   = 1'b0;                       // (rgiss)
assign rg_iss     = 1'b0;
assign rg_iss_r   = 1'b0;
assign rg_drop    = 1'b0;
assign st4_w1_r   = 1'b0;
assign st4_w2_r   = 1'b0;
always_ff @(posedge clk)                        // P2i Lab (cw4): the first word of an FLDCW that falls back
    if (!reset_n || cancel)  st4_void_r <= 1'b0;
    else if (direct_launch)  st4_void_r <= cw4_void_n;
    else if (st4_exec)       st4_void_r <= 1'b0;
assign st8_r      = 1'b0;
assign st8_w3_r   = 1'b0;
assign st8_two_r  = 1'b0;
assign st8_fit_r  = 1'b1;
assign st8_take   = 1'b0;
assign st8_split  = 1'b0;
assign st4_void   = st4_void_r;
assign st4_fwd    = 1'b0;
assign st4_data   = 32'h0;
`endif

// P2i Lab (xlast, timing only, 2026-12-29): THE ISSUE AND THE FLUSH ARE THE LAST GATE of the bits that say what is in progress. Both hang on the condition of the
// branch in execution, one of the last signals of the clock (a compile at 110 MHz: from the flags to reg_umx_r 0.2 ns over, three gates of them behind the issue).
// Each bit's value at an issue (xl_l_*) and in another clock (xl_n_*) are now their own nodes; no instruction issues in a clock with a flush, nor in one in which
// a load falls back (umx_abandon). Check "P2I XLAST" (below): the former statements, in every clock. +p2i_xlast_break (simulation only, a broken version for it):
// a flush leaves a register form's command waiting.
logic xlast_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xlast_break")) xlast_break_sim = 1'b1;
// synthesis translate_on
wire  xl_rgf = ENABLE_X87 && direct_candidate && direct_reg && direct_allowed && error_n && (behind_ok || (!posted_pending && !dcmd_pending_r));
wire  xl_rgn = busy_n || queue_safe_iss || (umx_en && p3_free);
// (umx: under an unmasked exception too, with no error pending: the load waits)
`Z486_KEEP_NODE wire xl_l_act = ENABLE_X87 && direct_candidate && !direct_reg && !direct_store && !direct_status && !direct_ldcw &&
                                direct_allowed && (queue_safe_iss || (umx_en && error_n)) && (!direct_m64 || DIRECT_M64_OK);
`Z486_KEEP_NODE wire xl_l_sw  = ENABLE_X87 && direct_candidate && direct_status && direct_allowed && DIRECT_M64_OK;
`Z486_KEEP_NODE wire xl_l_st  = st_launch;
`Z486_KEEP_NODE wire xl_l_spc = ST_SPEC && st_launch && xl_spec_l;                                    // (st4: st_iss)
`Z486_KEEP_NODE wire xl_l_cw  = cw_launch;                                                            // (cw4: FLDCW, the m16 integer forms)
// (R13: behind a posted write too, held by reg_hold until the bridge takes it)
// (umx: with the FPU busy under an unmasked exception, the form waits in reg_umx_r; umx3: not behind an instruction already found safe, p3_free: its command goes)
`Z486_KEEP_NODE wire xl_l_reg = xl_rgf && (busy_n || queue_safe_iss || umx_en);
`Z486_KEEP_NODE wire xl_l_dcm = xl_rgf && xl_rgn && !(rg_iss_e && (rgiss_break_sim != 2'd2));         // P2i Lab (rgiss): its command goes now
`Z486_KEEP_NODE wire xl_l_umx = xl_rgf && !xl_rgn && umx_en;
wire  xl_wdr = reg_hold && (int_pending || !direct_allowed);                                          // (R13, below: the command is withdrawn)
`Z486_KEEP_NODE wire xl_n_act = direct_active && !direct_release;
`Z486_KEEP_NODE wire xl_n_spc = spec_pending_r && !(spec_valid && direct_ready) && !st_abandon;
`Z486_KEEP_NODE wire xl_n_reg = direct_reg_r && !xl_wdr && !(reg_umx_r && !umx_go && umx_stop);
`Z486_KEEP_NODE wire xl_n_dcm = (dcmd_pending_r && !(br_accepted || reg_dq) && !xl_wdr) || (reg_umx_r && umx_go);     // (xq2: reg_dq)
`Z486_KEEP_NODE wire xl_n_umx = reg_umx_r && !umx_go && !umx_stop;
always_ff @(posedge clk) begin
    if (!reset_n) begin
        direct_active       <= 1'b0;
        direct_st_r         <= 1'b0;
        direct_sw_r         <= 1'b0;
        spec_pending_r      <= 1'b0;
        direct_cw_r         <= 1'b0;
        direct_reg_r        <= 1'b0;
        dcmd_pending_r      <= 1'b0;
        reg_umx_r           <= 1'b0;
    end else begin
        direct_active       <= direct_launch ? xl_l_act : (xl_n_act && !cancel && !umx_abandon);      // (umx, umxab: below)
        direct_st_r         <= direct_launch ? xl_l_st  : (direct_st_r && !st_abandon && !(cancel && !x87canc_break_sim));
        direct_sw_r         <= direct_launch ? xl_l_sw  : (direct_sw_r && !cancel);
        spec_pending_r      <= direct_launch ? xl_l_spc : (xl_n_spc && !cancel);
        direct_cw_r         <= direct_launch ? xl_l_cw  : (direct_cw_r && !cancel);
        direct_reg_r        <= direct_launch ? xl_l_reg : (xl_n_reg && !cancel);
        dcmd_pending_r      <= direct_launch ? xl_l_dcm : (xl_n_dcm && !(cancel && !xlast_break_sim));
        reg_umx_r           <= direct_launch ? xl_l_umx : (xl_n_umx && !cancel);
    end
end
// synthesis translate_off
logic   xr_act, xr_st, xr_sw, xr_spc, xr_cw, xr_reg, xr_dcm, xr_umx;
longint p2i_xl_n[3];
initial for (int k = 0; k < 3; k++) p2i_xl_n[k] = 0;
always @(posedge clk) begin
    if (!reset_n)
        {xr_act, xr_st, xr_sw, xr_spc, xr_cw, xr_reg, xr_dcm, xr_umx} <= 8'd0;
    else begin
        if (spec_valid && direct_ready) xr_spc <= 1'b0;
        if (st_abandon) begin
            xr_st  <= 1'b0;
            xr_spc <= 1'b0;
        end
        if (direct_release) xr_act <= 1'b0;
        if (dcmd_pending_r && (br_accepted || reg_dq)) xr_dcm <= 1'b0;
        if (reg_hold && (int_pending || !direct_allowed)) begin
            xr_dcm <= 1'b0;
            xr_reg <= 1'b0;
        end
        if (reg_umx_r) begin
            if (umx_go) begin
                xr_dcm <= 1'b1;
                xr_umx <= 1'b0;
            end else if (umx_stop) begin
                xr_reg <= 1'b0;
                xr_umx <= 1'b0;
            end
        end
        if (direct_launch) begin
            xr_act <= ENABLE_X87 && direct_candidate && !direct_reg &&
                      !direct_store && !direct_status && !direct_ldcw &&
                      direct_allowed && (queue_safe_iss || (umx_en && error_n)) &&
                      (!direct_m64 || DIRECT_M64_OK);
            xr_sw  <= ENABLE_X87 && direct_candidate && direct_status &&
                      direct_allowed && DIRECT_M64_OK;
            xr_st  <= st_launch;
            xr_spc <= ST_SPEC && st_launch && !st_iss;
            xr_cw  <= cw_launch;
            xr_reg <= ENABLE_X87 && direct_candidate && direct_reg &&
                      direct_allowed && error_n && (busy_n || queue_safe_iss || umx_en) &&
                      (behind_ok || (!posted_pending && !dcmd_pending_r));
            xr_dcm <= ENABLE_X87 && direct_candidate && direct_reg &&
                      direct_allowed && error_n &&
                      (busy_n || queue_safe_iss || (umx_en && p3_free)) &&
                      (behind_ok || (!posted_pending && !dcmd_pending_r)) &&
                      !(rg_iss_e && (rgiss_break_sim != 2'd2));
            xr_umx <= ENABLE_X87 && direct_candidate && direct_reg &&
                      direct_allowed && error_n &&
                      !(busy_n || queue_safe_iss || (umx_en && p3_free)) && umx_en &&
                      (behind_ok || (!posted_pending && !dcmd_pending_r));
        end
        if (umx_abandon) xr_act <= 1'b0;
        if (cancel) begin
            if (!x87canc_break_sim) xr_st <= 1'b0;
            {xr_act, xr_sw, xr_spc, xr_cw, xr_reg, xr_dcm, xr_umx} <= 7'd0;
        end
        if (direct_launch) p2i_xl_n[0] <= p2i_xl_n[0] + 1;
        if (cancel && (direct_active || direct_st_r || direct_sw_r || direct_cw_r || direct_reg_r)) p2i_xl_n[1] <= p2i_xl_n[1] + 1;
        if (cancel && (dcmd_pending_r || reg_umx_r)) p2i_xl_n[2] <= p2i_xl_n[2] + 1;
        if ({direct_active, direct_st_r, direct_sw_r, spec_pending_r, direct_cw_r, direct_reg_r, dcmd_pending_r, reg_umx_r} !==
            {xr_act, xr_st, xr_sw, xr_spc, xr_cw, xr_reg, xr_dcm, xr_umx})
            $fatal(1, "P2I XLAST MISMATCH: in progress (load, store, status, its command, FLDCW, register form, its command, its wait) %b, before %b",
                   {direct_active, direct_st_r, direct_sw_r, spec_pending_r, direct_cw_r, direct_reg_r, dcmd_pending_r, reg_umx_r},
                   {xr_act, xr_st, xr_sw, xr_spc, xr_cw, xr_reg, xr_dcm, xr_umx});
        if (direct_launch && (cancel || umx_abandon))
            $fatal(1, "P2I XLAST MISMATCH: an issue in the clock of a flush %b or of a load's fall %b", cancel, umx_abandon);
    end
end
final if (p2i_xl_n[0] != 0) $display("[x87_unit] xlast coverage: issues %0d, flushes with an x87 form in progress %0d, with its command waiting %0d", p2i_xl_n[0], p2i_xl_n[1], p2i_xl_n[2]);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n) begin
        st_state            <= ST_IDLE;
        st_read_issued_r    <= 1'b0;
        direct_issued_r     <= 1'b0;
        direct_crossing_r   <= 1'b0;
        direct_data_valid_r <= 1'b0;
        direct_data_r       <= 32'h0;
        direct_iss_r        <= 1'b0;
        direct_chkp_r       <= 1'b0;
        direct_m64_r        <= 1'b0;
        direct_lo_valid_r   <= 1'b0;
        direct_wide_r       <= 1'b0;   // P2i Lab (m64x)
        direct_w10_r        <= 1'b0;   // P2i Lab (x80)
        direct_w3_r         <= 1'b0;
        load3_go_r          <= 1'b0;
        direct_lo_r         <= 32'h0;
        direct_m80_r        <= 1'b0;
        direct_mid_valid_r  <= 1'b0;
        direct_mid_r        <= 32'h0;
        st_gone_r           <= 1'b0;
        direct_m16_r        <= 1'b0;   // P2i Lab (fint)
        cw_sent_r           <= 1'b0;
        ldcw_go_r           <= 1'b0;
        direct_umx_r        <= 1'b0;
        umx_ab_r            <= 1'b0;   // P2i Lab (umxab)
        direct_rel_r        <= 1'b0;
        st_umx_r            <= 1'b0;
        st_rel_r            <= 1'b0;
    end else begin
        ldcw_go_r <= ldcw_go && direct_cw_r;
        direct_iss_r <= 1'b0;                 // P2i Lab (xrd1): set by an issue below, for one cycle
        // P2i Lab (xrd1 (chk)): the check ran (the launch below sets it again for a new load)
        if (!direct_active || chk_en || xrd1_nochk_sim)
            direct_chkp_r <= 1'b0;
        if (cw_valid && direct_ready)
            cw_sent_r <= 1'b1;
        if (st_cmd)
            st_gone_r <= 1'b1;
        // P2i Lab (umx2): a waiting store goes on, or falls back: direct_st_r drops while its
        // first word is held, and the FPU drops the store (spec_drop)
        if (st_release)
            st_rel_r <= 1'b1;
        if (st_abandon)
            st_umx_r       <= 1'b0;

        if (direct_release) begin
            direct_rel_r        <= direct_umx_r || direct_rel_r;   // (umx: its first word may still wait; umx8)
            direct_issued_r     <= 1'b0;
            direct_data_valid_r <= 1'b0;
            direct_m64_r        <= 1'b0;
            direct_lo_valid_r   <= 1'b0;
            direct_wide_r       <= 1'b0;   // P2i Lab (m64x)
            direct_m80_r        <= 1'b0;
            direct_mid_valid_r  <= 1'b0;
            direct_w10_r        <= 1'b0;   // P2i Lab (x80)
            direct_w3_r         <= 1'b0;
        end

        // (xlast: the statements for the bits named in what follows are above)
        // P2i Lab (R13): an interrupt during the hold: the command, not taken by the bridge,
        // is withdrawn and the held first word falls back to the 80386 routine. The same when
        // CR0 no longer allows the x87 (a guard: z486.sv already refuses the direct paths when
        // the issue falls in the cycle of a CR0 write, x87_cr0_ok): the routine raises #NM.
        // P2i Lab (umx): a register form that waits for the FPU posts its command once the FPU is
        // free with no error pending; it falls back (direct_reg_r drops, the held first word
        // redirects to the 80386 routine) on an error, an interrupt, or CR0.

        case (st_state)
            ST_IDLE: if (st_cmd)        st_state <= (ST_SPEC || br_accepted) ? ST_READ : ST_CMD;
                     else if (st_read2) st_state <= st_got ? ST_DONE : ST_READ;
            ST_CMD:  if (br_accepted) st_state <= ST_READ;
            ST_READ: begin
                if (own_read && br_accepted) st_read_issued_r <= 1'b1;
                if (ST_SPEC ? st_got : br_read_complete) begin
                    st_state <= ST_DONE;
                    st_read_issued_r <= 1'b0;
                end
            end
            ST_DONE: if (!store_word && !store2_word) st_state <= ST_IDLE;
        endcase

        if (direct_launch) begin
            direct_umx_r        <= !queue_safe_iss && !umx4_go;   // (umx4: no wait if the FPU is free)
            direct_rel_r        <= 1'b0;
            direct_m64_r        <= direct_m64;
            direct_lo_valid_r   <= 1'b0;
            direct_wide_r       <= 1'b0;   // P2i Lab (m64x)
            direct_m80_r        <= direct_m80;
            direct_mid_valid_r  <= 1'b0;
            direct_w10_r        <= 1'b0;   // P2i Lab (x80)
            direct_w3_r         <= 1'b0;
            status_cw_r         <= (iss_fop[10:8] == 3'b001) && !swcw_break_sim;       // P2i Lab (swcw)
            // P2i Lab: in 16-bit code too (the overlay sets the 32-bit operand size itself)
            // (R13: behind a posted write too: spec_valid waits for it. dcmd_pending_r is
            // 0 at every issue then: a register form ends once the bridge has its command.)
            // (umx2: under an unmasked exception too, with no error pending: the store waits)
            st_int_r            <= (((iss_fop[10:8] == 3'b011) && (iss_fop[5:3] != 3'd7)) ||      // P2i Lab (stint)
                                    ((iss_fop[10:8] == 3'b111) && (iss_fop[5:3] == 3'd7))) && !stint_break_sim;
            st_umx_r            <= !direct_st_ok;
            st_rel_r            <= 1'b0;
            st_gone_r           <= 1'b0;
            direct_m16_r        <= direct_m16;      // P2i Lab (fint)
            cw_sent_r           <= 1'b0;
            // P2i Lab (xrd1): read at the issue: issued, its data comes in the next cycle
            direct_issued_r     <= direct_iss_req && direct_iss_take;
            direct_iss_r        <= direct_iss_req && direct_iss_take;
            direct_chkp_r       <= direct_iss_req && direct_iss_take;
            direct_crossing_r   <= 1'b0;
            direct_data_valid_r <= 1'b0;
        end

        // P2i Lab (xrd1): the read at the issue gave nothing (data_access dropped it): the overlay
        // reads the operand from the next cycle, as a load that did not read at its issue
        // (P2i Lab, x87fill: unless it missed and its line fill started: the dword comes to this read)
        // (P2i Lab, m64y: or the low double word of an m64 operand hit and the high one is being read)
        if (direct_iss_r && !mem_read_complete && !direct_iss_fill && !direct_iss_xgo && !direct_launch)
            direct_issued_r <= 1'b0;

        if (direct_mem_req && mem_accepted) begin
            direct_issued_r   <= 1'b1;
            direct_crossing_r <= mem_addr_low != 2'b00;
        end

        // P2i Lab (payfree, timing only, 2026-12-17): the operand's register takes what the read gives in every clock in which a
        // read is under way; the end of the read, its clock enable before, only sets direct_data_valid_r. Check "P2I PAYFREE
        // MISMATCH (x87)"; +p2i_payfree_break=3 (simulation only, a broken version for it): also once the operand is in.
        if (direct_issued_r && (!direct_data_valid_r || (payfree_break_sim == 2'd3)))
            direct_data_r <= op_rest | (op_probe & {32{op_s_prb}}) | (op_cache & {32{op_s_cch}});           // (xdir, opnrm)
        // P2i Lab (lowfree, timing only, 2026-12-24): the low double word of an m64 read whole, the same way: the cache's hit was the clock enable of these 32
        // bits. While such a read is under way nothing looks at them (the command goes behind direct_data_valid_r), and the low one alone comes from
        // direct_data_r (direct_lo_take, below). Check "P2I LOWFREE". +p2i_lowfree_break=1 (simulation only, a broken version for it): also once the operand is in.
        if (direct_issued_r && direct_wide && (!direct_data_valid_r || lowfree_break_sim))
            direct_lo_r <= m64x_break_sim ? mem_rdata : wide_lo;
        if (direct_issued_r && !direct_crossing_r && mem_read_complete) begin
            direct_data_valid_r <= 1'b1;
            // P2i Lab (m64x): both double words of the first read (the high one is mem_rdata)
            if (direct_wide && (wide_hit || (direct_m80_r && (x80_break_sim == 3'd2)))) begin
                direct_wide_r   <= !direct_m80_r;             // (its low double word: lowfree, above)
                direct_w10_r    <= direct_m80_r;              // P2i Lab (x80)
            end
        end else if (direct_issued_r && direct_crossing_r && !mem_servicing) begin
            direct_data_valid_r <= 1'b1;
        end

        // The low double word of an m64 load is read: keep it, free the read engine. After
        // the capture above: a crossing read sets direct_data_valid_r as long as it is issued.
        if (direct_lo_take) begin
            if (!direct_w10_r)
                direct_lo_r     <= direct_data_r;
            else begin                                        // P2i Lab (x80): the double words at +0 (in its place) and +4 of an m80 load
                direct_mid_r       <= (x80_break_sim == 3'd5) ? direct_lo_r : direct_data_r;
                direct_mid_valid_r <= 1'b1;
                direct_w3_r        <= 1'b1;
            end
            direct_lo_valid_r   <= 1'b1;
            direct_issued_r     <= 1'b0;
            direct_data_valid_r <= 1'b0;
        end
        // The same for the double word at +4 of an m80 load.
        if (direct_mid_take) begin
            direct_mid_r        <= direct_data_r;
            direct_mid_valid_r  <= 1'b1;
            direct_issued_r     <= 1'b0;
            direct_data_valid_r <= 1'b0;
        end

        // P2i Lab (x80): the read of an m80 load's last word is over when D3B, a DLY word, saw no memory stall in two clocks (its first clock is the grace
        // cycle: a read that missed shows its stall in the second one): OPR_R holds the word, and the command goes in the next clock
        load3_go_r <= direct_w3_r && load3_go;
        if (direct_w3_r && direct_active && !direct_data_valid_r && load3_go && (load3_go_r || (x80_break_sim == 3'd4)))
            direct_data_valid_r <= 1'b1;

        // P2i Lab (umx8): a load that waits for the FPU goes on once umx_go holds (umx8_commit above)
        if (umx8_commit) begin
            direct_umx_r <= 1'b0;
            direct_rel_r <= 1'b1;
        end

        // P2i Lab (umx): a load that waits for the FPU falls back to the 80386 routine from its
        // first word, its read over: direct_taken drops while that word is held (after the
        // captures above, so that a crossing read is not set valid again)
        // P2i Lab (umxab, timing only, 2026-12-22): it ends as a flush ends it (x87canc, below): the registers that only describe it count while
        // direct_active stands, and the next issue loads them all. direct_issued_r is cleared a clock later (no issue comes in that
        // clock: the instruction runs its routine), so that no read's end is taken for the next load's. The question umx_abandon waits
        // for the class of the command that the FPU takes now. Check "P2I UMXAB" (below). +p2i_umxab_break=1 (simulation only, a broken
        // version for it): direct_issued_r keeps its value.
        if (umx_ab_r && !umxab_break_sim)
            direct_issued_r     <= 1'b0;
        umx_ab_r <= umx_abandon;

        // P2i Lab (x87canc, timing only, 2026-12-17): a flush ends the operation in progress. The twelve registers that only describe it
        // (its operand's size and parts, its progress, its waits) keep their value: they count only while the operation's own
        // bit stands (direct_active, direct_st_r, direct_cw_r), and the next issue loads them all. A taken branch was behind
        // each of them. Check "P2I X87CANC" (below). +p2i_x87canc_break=1 (simulation only, a broken version for it): the flush does
        // not end a store either.
        if (cancel) begin
            st_state            <= ST_IDLE;
            st_read_issued_r    <= 1'b0;
            direct_issued_r     <= 1'b0;
            direct_rel_r        <= 1'b0;
        end
    end
end

// synthesis translate_off
// P2i Lab (umxab): at an issue nothing is left of the read of a load that fell back, and none comes in the clock behind the fall
longint p2i_uab_n = 0, p2i_uab_v = 0;
always @(posedge clk) if (reset_n) begin
    if (direct_launch && !direct_active && (direct_issued_r || umx_ab_r))
        $fatal(1, "P2I UMXAB MISMATCH: an issue with a former read still counted %b, behind a load's fall %b", direct_issued_r, umx_ab_r);
    if (umx_abandon) begin
        p2i_uab_n <= p2i_uab_n + 1;
        if (direct_crossing_r) p2i_uab_v <= p2i_uab_v + 1;
    end
end
final $display("[x87_unit] umxab coverage: loads that fell back to the routine %0d, across two dwords %0d", p2i_uab_n, p2i_uab_v);
// synthesis translate_on
// synthesis translate_off
// P2i Lab (x87canc): from a flush to the next issue nothing is in progress, and what the unit tells the others does not depend on the
// registers that the flush leaves as they were
logic   p2i_xcn_r = 1'b0;
longint p2i_xcn_n = 0, p2i_xcn_s_n = 0;
wire    p2i_xcn_any = direct_m64_r || direct_lo_valid_r || direct_wide_r || direct_m80_r || direct_mid_valid_r || direct_data_valid_r || direct_w10_r || direct_w3_r ||
                      direct_umx_r || cw_sent_r || st_gone_r || st_umx_r || st_rel_r || direct_chkp_r;
always @(posedge clk) begin
    p2i_xcn_r <= reset_n && (cancel || (p2i_xcn_r && !direct_launch));
    // a command that the queue takes: the same choice with and without the flush
    if (reset_n && direct_ready && ((direct_valid_x && (!direct_umx_r || umx_go_r)) || spec_valid || cw_valid || st_iss || rg_iss || reg_dq) &&
        ((st_iss_c !== st_iss) || (((ST_SPEC && spec_pending_r) || st_iss_c) !== (spec_valid || st_iss))))
        $fatal(1, "P2I X87CANC MISMATCH: the command of a store %b %b, ahead of its check %b %b", st_iss_c, st_iss, spec_pending_r, spec_valid);
    if (reset_n && cancel) begin
        p2i_xcn_n <= p2i_xcn_n + 1;
        if (p2i_xcn_any) p2i_xcn_s_n <= p2i_xcn_s_n + 1;
    end
    if (reset_n && p2i_xcn_r && (direct_active || direct_st_r || direct_cw_r || direct_reg_r || direct_sw_r || direct_rel_r || direct_issued_r ||
                                 spec_pending_r || dcmd_pending_r || reg_umx_r || (st_state != ST_IDLE)))
        $fatal(1, "P2I X87CANC MISMATCH: in progress behind a flush: load %b store %b word %b register %b", direct_active, direct_st_r,
               direct_cw_r, direct_reg_r);
    if (reset_n && p2i_xcn_r && (direct_taken || direct_stall || store_hold || direct_mem_req || direct_wide || m64x_split || direct_chk ||
                                 direct_mem_go || direct_release || umx8_commit || umx_abandon || spec_valid || spec_go || spec_drop || cw_valid))
        $fatal(1, "P2I X87CANC MISMATCH: an answer behind a flush: taken %b stall %b hold %b read %b", direct_taken, direct_stall, store_hold,
               direct_mem_req);
end
final $display("[x87_unit] x87canc coverage: flushes %0d, with an operation described %0d", p2i_xcn_n, p2i_xcn_s_n);
// synthesis translate_on
// synthesis translate_off
// P2i Lab (R13): no register command waits for the bridge at an issue (a register form ends
// once the bridge has its command), and a hold waits only behind a posted write (no port cycle
// of the 80386 route can be in the bridge then).
int p2i_cw4_n = 0, p2i_cw4_late = 0, p2i_cw4_umx = 0, p2i_cw4_fb = 0;
logic p2i_cw4_umx_r = 1'b0;
always @(posedge clk) begin
    // P2i Lab (cw4): the RNI word of a direct FLDCW (or m16 form) runs only with its command in the queue or going there now
    if (reset_n && direct_cw_r && ldcw_word && st4_exec && !cw_sent_r && !(cw_valid && direct_ready))
        $fatal(1, "P2I CW4: the instruction went on without its command (operand read %0d, queue ready %0d, cancel %0d)", ldcw_go_r, direct_ready, cancel);
    if (reset_n && direct_launch && direct_cw_r && !cw_sent_r)
        $fatal(1, "P2I CW4: an issue while an FLDCW still holds its command");
    if (reset_n && direct_launch && direct_ldcw) begin
        p2i_cw4_umx_r <= cw_launch && !queue_safe_iss;
        if (!cw_launch) p2i_cw4_fb <= p2i_cw4_fb + 1;
    end
    if (reset_n && !cancel && direct_cw_r && ldcw_word && st4_exec) begin
        p2i_cw4_n <= p2i_cw4_n + 1;
        if (cw_sent_r) p2i_cw4_late <= p2i_cw4_late + 1;
        if (p2i_cw4_umx_r) p2i_cw4_umx <= p2i_cw4_umx + 1;
    end
end
final $display("[z486] cw4 coverage: %0d direct FLDCW and m16 integer forms (%0d waited for the queue, %0d under an unmasked exception), %0d issues that fell back",
               p2i_cw4_n, p2i_cw4_late, p2i_cw4_umx, p2i_cw4_fb);
always @(posedge clk) begin
    // (P2i Lab, x87sl: an issue may come in the cycle in which the bridge takes the command, and in the one in which a
    // load hands over its operand)
    if (reset_n && direct_launch && dcmd_pending_r && !br_accepted && !reg_dq)
        $fatal(1, "x87_unit: an issue while a register command still waits for the bridge");
    if (reset_n && reg_dq && (direct_valid_x || spec_valid || cw_valid || st_iss || rg_iss || !direct_ready))
        $fatal(1, "P2I XQ2: a register form's command meets another one (load %0d store %0d FLDCW %0d issue %0d ready %0d)",
               direct_valid_x, spec_valid, cw_valid, st_iss, direct_ready);
    if (reset_n && direct_mem_go && !direct_release)
        $fatal(1, "P2I X87SL: an m32 load counted as over without its release");
    if (reset_n && direct_launch && direct_active && !direct_release)
        $fatal(1, "P2I X87SL: an issue while a direct load still waits");
    if (reset_n && reg_hold && !posted_pending)
        $fatal(1, "x87_unit: a register command held behind a bridge request that is not a posted write");
    // P2i Lab (umx): no issue while a register form waits for the FPU (its first word is held)
    if (reset_n && direct_launch && reg_umx_r)
        $fatal(1, "x87_unit: an issue while a register form waits for the FPU (umx)");
    // ...and a waiting load is either released or abandoned, never both
    if (reset_n && direct_release && umx_abandon)
        $fatal(1, "x87_unit: a load released and abandoned in the same cycle (umx)");
    // P2i Lab (umx2): the same for a waiting store, and no issue while one waits (its first word
    // is held)
    if (reset_n && st_release && st_abandon)
        $fatal(1, "x87_unit: a store released and abandoned in the same cycle (umx2)");
    if (reset_n && direct_launch && st_wait)
        $fatal(1, "x87_unit: an issue while a store waits for the FPU (umx2)");
end
// synthesis translate_on

`ifdef Z486_COSIM
// Co-simulation: the x87 has no command, transfer or result in flight, so its
// architectural state covers every ESC instruction the CPU has issued.
export "DPI-C" function cosim_x87_idle;
function int cosim_x87_idle();
    return int'(busy_n && !pereq && !dcmd_pending_r && (st_state == ST_IDLE));
endfunction
`endif

// synthesis translate_off
// P2i Lab (payfree): "P2I PAYFREE MISMATCH (x87)": the operand's register with its former clock enable
logic [31:0] p2i_pf_data;
always @(posedge clk) begin
    if (reset_n && direct_issued_r && !direct_data_valid_r && mem_read_complete && op_s_nrm && ((op_isbus ? op_din : op_cache) !== op_normal))
        $fatal(1, "P2I OPNRM MISMATCH: the operand's word %08x, before %08x (the bus's: %b)", op_isbus ? op_din : op_cache, op_normal, op_bus);
    if (reset_n && direct_data_valid_r && (direct_data_r !== p2i_pf_data))
        $fatal(1, "P2I PAYFREE MISMATCH (x87): the operand %08x, before %08x", direct_data_r, p2i_pf_data);
    if (direct_issued_r && !direct_crossing_r && mem_read_complete) p2i_pf_data <= mem_rdata;
    else if (direct_issued_r && direct_crossing_r && !mem_servicing) p2i_pf_data <= split_rdata;
end
// synthesis translate_on
endmodule
