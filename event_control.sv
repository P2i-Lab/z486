//
// Event Control
// Fault, trap and interrupt redirects of the microsequencer, and the instruction lifecycle
//
`include "z486_platform.svh"
module event_control
    import z486_pkg::*;
#(
    parameter ENABLE_X87 = 0
)
(
    // Clock and reset
    // Clock and reset
    input  logic clk,
    input  logic reset_n,
    input  logic x87_off,               // Dev menu: no coprocessor

    // Microsequencer and E-stage lifecycle (current microword and its enables)
    input  logic [11:0] uc_addr,
    input  logic [6:0] uc_aluop,
    input  logic [5:0] uc_buscode,
    input  logic [6:0] uc_dest,
    input  logic uc_exec,
    input  logic [31:0] uc_flags,
    input  logic uc_jpereq_fwd,
    input  logic stall,
    input  logic repeat_active,
    input  logic q_flush,
    input  logic d2_resident,      // an instruction occupies D2 (port A or port B)
    input  logic i_issue,
    input  logic i_first,
    input  logic i_rni,
    input  logic i_rni_delay,
    input  logic direct_wb_retire,
    input  logic rmw_fb_go_r,        // P2i Lab (rmwfb): the two steps of a direct RMW that falls back (data_access.sv)
    input  logic rmw_fb_step_r,
    input  logic throttle_parked_r,
    input  logic x87_direct_taken,   // the x87 overlay went direct at issue

    // Decoder: D2 entry and the EX instruction register
    input  dec_entry_t i_bus,
    input  dec_entry_t i,

    // Datapath and architectural state
    input  logic [31:0] COUNTR,
    input  logic [15:0] CS,
    input  logic [31:0] EIP,
    input  logic [31:0] EFLAGS,
    input  logic [31:0] eflags_fwd,
    input  logic [31:0] IND,
    input  logic [31:0] alu_result,
    input  logic [31:0] ea_reg,
    input  logic is_dword,
    input  logic pe,
    input  logic vm,
    input  logic [1:0] cpl,
    input  logic pe_mode_toggle_now,
    input  logic branch_ustep_redirect,
    input  logic flags_backup_active,

    // Segmentation and protection test unit
    input  seg_desc_t desc_cache [0:7],
    input  logic [31:0] desc_raw_hi,
    input  logic desc_gate,          // P2i Lab (gatefl): the instruction's own descriptor is a 386 call gate
    input  logic tss_access_flag,
    input  logic segs_ok,            // P2i Lab (far2): a return to an outer level leaves the data segments as they are

    // Fault requests (segmentation, paging, datapath)
    input  logic any_fault,
    input  logic any_fault_r,
    input  logic gp_fault_trigger,
    input  logic rm_idt_fault,       // P2i Lab (rmidt): with gp_fault_trigger: a vector past the IDT's limit in real mode
    input  logic gp_fault_r,
    input  logic xl_cnt_r,           // P2i Lab (loopcx, z486.sv): it is that of a LOOP that has counted
    input  logic xl_cx,              // (a clock before, with gp_fault_trigger) in CX
    input  logic ss_segment_fault,
    input  logic [2:0] flt_entry_r,  // P2i Lab (tssflt): bits 5 to 3 of the fault's entry
    input  logic page_fault,
    input  logic data_page_fault,     // the executing instruction's access (not a fetch)
    input  logic [2:0] pg_fault_code,
    input  logic [31:0] pg_cr2_out,
    input  logic div_overflow,

    // Interrupt controller and debug traps
    input  logic intr_pending,
    input  logic nmi_request_active,
    input  logic interrupt_pending,
    input  logic inhibit_interrupts,
    input  logic tf_trap_pending,
    input  logic single_step,
    input  logic boundary_point,     // an instruction boundary decides traps and interrupts now
    input  logic boundary_nost,      // P2i Lab (bndlast): the same as if nothing stalled
    input  logic dbg_data_trap,      // an enabled data breakpoint matched in the last instruction
    input  logic dbg_data_trap_now,  // the same, counting this cycle's compare (JNOINT)
    input  logic dbg_exec_fault,     // an enabled instruction breakpoint at the next one, RF clear
    input  logic dbg_armed_mode,     // P2i Lab (movsbp): a breakpoint is armed

    // FPU handshake
    input  logic x87_pereq,
    input  logic x87_busy_n,
    input  logic x87_error_n,
    input  logic p5_in,                     // P2i Lab (p5): a word of the Pentium's routines (C00-CFF) stands here:
    input  logic p5_cond,                   //   JBUSY asks this instead of the x87's error
    input  logic x87_ne,             // CR0.NE: an x87 error raises #MF (vector 16)
    input  logic x87_ignne,          // IGNNE#: with NE=0, proceed past a pending error

    // To the microsequencer: conditions and redirect commands
    output logic seq_advance,
    output seq_condition_t seq_conditions,
    output seq_redirect_t seq_fault_redirect,
    output seq_redirect_t seq_boundary_redirect,
    output seq_redirect_t seq_boundary_nost,         // P2i Lab (bndlast): the same as if nothing stalled
    output logic recipe_fallback_taken,
    output logic gate_detect_now,
    output logic uc_double_now,      // P2i Lab: a fault raised by the microcode becomes #DF (874)
    output logic uc_double_ns,       // P2i Lab (seqtgt): the same if the word runs
    output logic gate_detect_cond,
    output logic double_fault_start,
    output logic cr2_df_r,                   // P2i Lab (dfcls): the last clock's page fault became a double fault: its address goes to CR2

    // Macro-instruction lifecycle and delivery state
    output logic uc_active,
    output logic halted,
    output logic instr_eip_written,
    output logic interrupt_entry,
    output logic fault_suppress_delay_slot,
    output logic tf_active_r,
    output logic tf_trap_suppress_r,
    output logic ss_hold_r,          // P2i Lab (sshold): MOV SS / POP SS in EX: nothing is taken at the boundary behind it
    output logic uc_flt_entry,       // P2i Lab (fltend): a fault's entry (890; AAD for INT n's own #GP)
    output logic uc_flt_r,           //   since that word, or since an event's entry, until the next instruction
    output logic [2:0] latched_pf_code,
    output logic [31:0] latched_pf_addr,
    output logic misc2_flag,

    // Debug and board
    output logic dbg_first_done,
    output logic [31:0] debug_ip,
    output logic triple_fault_reset
);

// P2i Lab (evfix, 2026-12-22): THE EVENTS AROUND A FAULT, A SINGLE STEP AND A BREAKPOINT. Found by running the same programs here and
// on a later Intel processor; the Intel486 manual (9.3.4, 9.8, 11.3) agrees with it on each of them.
//   errflg   An interrupt or a debug trap taken at the first instruction of a fault's handler pushed the fault's error code once more
//            (its IRET then took it for EIP): the flag of SERRCF lived until the next instruction. An event's entry clears the
//            sequencer's flags now.
//   fltend   An instruction that faults raises neither its single step nor its data breakpoints: only the limit's faults, the page
//            faults and #DE cancelled the step, nothing the breakpoints. Every fault passes 890 (INT n's own #GP: AAD): both end there.
//   fetchord The page fault of the next instruction's fetch came in front of the single step, the data breakpoint or the interrupt of
//            the boundary, and took the step with it (z486.sv: it waits for that boundary).
//   repstep  A repeated string instruction under TF is stopped behind each element (it ran to its end). REP MOVS looks at the
//            interrupts behind its second element only: 1FF leaves behind the first one (count_zero).
//   rfkeep   RF stays set in the EFLAGS pushed by an event taken inside a string instruction (the 386's words 208-20C set it, the end
//            of the instruction cleared it again; z486.sv).
//   dword2   A data breakpoint in the second double word of an access was missed (z486.sv).
//   sshold   MOV SS and POP SS hold back the breakpoints, the single step and NMI until the boundary behind the next instruction; the
//            first of several in a row only (a later processor does the same).
//   dr6      DR6 reads FFFF0FF0 with the bits that do not exist (the 80386EX's captures too).
//   eipw     The EIP of an instruction above 64 KB in a 16-bit code segment is restored whole (it lost its upper half).
//   ssflt    The end of a fault's or a debug trap's delivery starts no interrupt shadow for the MOV SS, POP SS or STI that is still in EX.
//   nmikeep  An NMI that comes while another one's handler runs is kept (one of them) until that handler's IRET (interrupt_controller.sv).
//   hlttf    HLT under TF ends at once: its single step is taken behind it (it waited for an interrupt; z486.sv).
//   movsbp   With breakpoints armed REP MOVS leaves behind each element: 203 decides in the write's own clock, before its compare.
// +p2i_evfix_off=MASK (hex, simulation only, to see the programs fail): bits 0 errflg, 1 fltend, 2 fetchord, 3 repstep, 4 rfkeep,
// 5 dword2, 6 sshold, 7 dr6, 8 eipw, 9 ssflt, 10 nmikeep, 11 hlttf, 12 movsbp. Programs in tests/p2i: p2i_evorder, p2i_evframe, p2i_evtf,
// p2i_evtf1, p2i_evtflim, p2i_evbp, p2i_nmihold, p2i_sshold, p2i_rfstr, p2i_rfstep, p2i_dbacc to p2i_dbacc3, p2i_dbstr, p2i_dbpf, p2i_ip16,
// p2i_ip16b, p2i_hlttf, p2i_drfix. For ssflt, hlttf and movsbp no 486 source is known: there the later processor alone is followed.
logic [12:0] evfix_off_sim = 13'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_evfix_off=%h", evfix_off_sim)) evfix_off_sim = 13'd0;
// synthesis translate_on
// P2i Lab (gp0, 2026-12-23): ABD, a word of the short #GP(0) prologue (AB8-ABF), stands for 890 as AAD does in INT n's own one.
// +p2i_gp0_break=N (simulation only, broken versions for the check "P2I GP0" and for the tests): 1, ABD does not make the fault
// contributory; 2, it ends neither the step nor the breakpoints.
logic [1:0] gp0_break_sim = 2'd0;
logic       p2i_priv_r = 1'b0;                                                   // (for +p2i_privdf_off: the word 844 has run)
// synthesis translate_off
initial if (!$value$plusargs("p2i_gp0_break=%d", gp0_break_sim)) gp0_break_sim = 2'd0;
always @(posedge clk) p2i_priv_r <= reset_n && !i_issue && (p2i_priv_r || (uc_exec && (uc_addr == 12'h844)));
// synthesis translate_on
wire uc_fltw = ({uc_addr[11:5], uc_addr[3:0]} == 11'h55D);                       // AAD, ABD
wire uc_fltp = uc_fltw && !((gp0_break_sim == 2'd2) && uc_addr[4]);
assign uc_flt_entry = uc_exec && ((uc_addr == 12'h890) || uc_fltp) && !evfix_off_sim[1];
always_ff @(posedge clk)
    if (!reset_n || i_issue) uc_flt_r <= 1'b0;
    else if (interrupt_entry || (uc_exec && ((uc_addr == 12'h890) || uc_fltp))) uc_flt_r <= 1'b1;
// P2i Lab (dbtf, 2026-12-23): opcode F1 (by 93C) and a move to or from a debug register under DR7.GD (by 3A4) enter the debug exception's
// routine from inside their own instruction, and so does the T bit of a new TSS (by 7E1 and 941). With TF set the step of that instruction was
// still due, and a second #DB stopped the handler at its first instruction. F1 leaves none, as INT n does (found by comparing with a later
// Intel processor); GD is a fault (fltend); the T bit's trap and the step belong to one boundary, which has one #DB. 943 is the first word
// that all of them run; a #DB taken at a boundary runs it too, its step already ended. +p2i_dbtf_off (simulation only): as before.
logic dbtf_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dbtf_off")) dbtf_off_sim = 1'b1;
// synthesis translate_on
wire  uc_db_entry = uc_exec && (uc_addr == 12'h943) && !dbtf_off_sim;
// (repstep) TF stops this string instruction behind each element. JNOINT and its kind stand in the string routines and in the x87's
// waiting loops (opcodes 9B and D8-DF: bit 5 clear), JCNTZ in 1FF for REP MOVS only.
reg  rep_tf_r, movs_tf_r;
wire movs_armed = dbg_armed_mode && (i.opcode[7:1] == 7'b1010010) && !evfix_off_sim[12];                  // (movsbp)
always_ff @(posedge clk) begin
    rep_tf_r  <= reset_n && uc_active && !i.has_0f && ((tf_trap_pending && i.opcode[5] && !evfix_off_sim[3]) || movs_armed);
    movs_tf_r <= reset_n && uc_active && !i.has_0f && ((tf_trap_pending && (i.opcode[7:1] == 7'b1010010) && !evfix_off_sim[3]) || movs_armed);
end

wire x87_on = ENABLE_X87 && !x87_off;
// A 486 with CR0.NE=0 freezes only at a waiting FP instruction: WAIT and
// every ESC but the no-wait control forms (FNSTENV, FNSTCW, FNSAVE, FNSTSW,
// FNENI, FNDISI, FNCLEX, FNINIT, FNSETPM), which read the pending error.
wire [2:0] esc_group = i.opcode[2:0];
// P2i Lab (nowait, a correction, both cores, 2026-12-24): /4 and /5 (FLDENV, FLDCW, FRSTOR) stood among the forms that do not wait: with NE=0 they ran
// although an unmasked error was pending, and a control word that masks the error took it away before interrupt 13 had come. They wait now, as with NE=1
// (x87_mf_wait below) and as on a 486. It was so in z486 before our changes. Found by programs that compare this machine's IRQ 13 with a real processor's
// #MF (tests/p2i/p2i_nowait). +p2i_nowait_off (simulation): as before.
logic nowait_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_nowait_off")) nowait_off_sim = 1'b1;
initial if ($test$plusargs("p2i_nowait_break")) nowait_off_sim = 1'b1;     // a broken version for the check P2I NOWAIT (z486.sv), which +p2i_nowait_off silences
// synthesis translate_on
wire x87_no_wait =
    !i.has_0f && (i.opcode[7:3] == 5'b11011) &&
    ((((esc_group == 3'd1) || (esc_group == 3'd5)) && (i.modrm[7:6] != 2'b11) &&
      i.modrm[5] && (i.modrm[4] || nowait_off_sim)) ||  // /6, /7 memory forms
     ((esc_group == 3'd7) && (i.modrm == 8'hE0)) ||    // FNSTSW AX
     ((esc_group == 3'd3) && (i.modrm[7:3] == 5'b11100) &&
      (i.modrm[2:0] <= 3'd4)));                        // FNENI..FNSETPM
wire x87_frozen = !x87_error_n && !x87_ne && !x87_ignne && !x87_no_wait;
// P2i Lab (mfx): with CR0.NE=1 a 486 raises #MF before a waiting FP instruction runs while an
// unmasked exception is pending. The ESC routines of the 80386 read ERROR# (JBUSY, then #MF once
// PEREQ is low) only inside their wait loop, which ends with BUSY# (FWAIT and the register forms
// read it in the slot after JNBUSY): a 387 keeps BUSY# while an error is pending, the fpu64 x87
// does not, so a memory form went on and ran with the exception pending (#MF came at the next
// FWAIT or register form). With NE=1 the wait now holds for the waiting ESC forms while ERROR#
// is active, and the routine raises #MF; x87_control drops the command that the short loads post
// before their wait (mf_cancel_r). The no-wait set is exact here (D9 / DD memory /6 /7: FNSTENV,
// FNSTCW, FNSAVE, FNSTSW m16; FNSTSW AX; DB E0-E4), as fpu_decode's nowait and as x87_no_wait above
// (since « nowait »; before, that one also took /4 /5: FLDENV, FLDCW, FRSTOR, which wait on a 486).
// fpu64 x87 only (the other x87 does not drop the command). Simulation: +p2i_mfx_off as before;
// +p2i_mfx_break (a broken version for the checks) takes /4 /5 out of the waiting forms here.
`ifdef X87_FPU64
logic mfx_off_sim = 1'b0;
logic mfx_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_mfx_off")) mfx_off_sim = 1'b1;
    if ($test$plusargs("p2i_mfx_break")) mfx_break_sim = 1'b1;
end
// synthesis translate_on
wire x87_mf_wait = x87_ne && !mfx_off_sim && !i.has_0f && (i.opcode[7:3] == 5'b11011) &&
    !((((esc_group == 3'd1) || (esc_group == 3'd5)) && (i.modrm[7:6] != 2'b11) &&
       i.modrm[5] && (i.modrm[4] || mfx_break_sim)) ||  // /6, /7 memory forms
      ((esc_group == 3'd7) && (i.modrm == 8'hE0)) ||    // FNSTSW AX
      ((esc_group == 3'd3) && (i.modrm[7:3] == 5'b11100) &&
       (i.modrm[2:0] <= 3'd4)));                        // FNENI..FNSETPM
`else
wire x87_mf_wait = 1'b0;
`endif
// (timing: x87_mf_wait comes from registers only, like x87_no_wait; ERROR# and BUSY# meet it
// where they met x87_frozen: no new level after them on the JNBUSY condition)
wire x87_mf_hold = !x87_error_n && x87_mf_wait;


// Fault delivery is sequencer control state. Address and data units contribute
// requests through the cross-unit fault signals declared at the front.
localparam logic [1:0] FAULT_IDLE       = 2'd0;
localparam logic [1:0] FAULT_DELIVERING = 2'd1;
localparam logic [1:0] FAULT_DOUBLE     = 2'd2;
reg  [1:0] fault_delivery_state;
reg        fault_seen_r;
reg        fault_combine_active;
reg        gp_fault_double_r;
// P2i Lab (dovst, timing only, 2026-12-20): the delivery's state (below, and deliv_class_r) takes a divide's overflow, a compare of 32 bits,
// from a register, a clock later than the other faults: nobody reads the state before the routine's word SCNTFF (its first one, 824, behind
// its delay slot). Check "P2I DOVST" (simulation). +p2i_dovst_break (simulation only, a broken version for it): never.
reg        div_ovf_r;
logic      dovst_break_sim = 1'b0;
always_ff @(posedge clk) div_ovf_r <= reset_n && div_overflow && !dovst_break_sim;
// P2i Lab (dblde, 2026-12-22): a divide error is a contributory event: a #TS, #NP, #SS or #GP met while it is delivered (its gate is empty,
// not present, its code segment is refused...) makes a double fault. Its routine says so in its first word (824, SCNTFF), but that word
// never ran: the redirect of a divide comes a clock earlier than the other faults', and the word stands where their delay slot is
// suppressed (fault_suppress_delay_slot). The second fault was delivered in its turn. The delivery's state now takes it from div_ovf_r.
// Found by comparing with a real processor (tests/p2i: p2i_dblmat, p2i_dblde). +p2i_dblde_off (simulation): as before.
logic      dblde_off_sim = 1'b0;
logic      privdf_off_sim = 1'b0;                 // (privdf)
// synthesis translate_off
initial if ($test$plusargs("p2i_privdf_off")) privdf_off_sim = 1'b1;
// synthesis translate_on
wire       fd_fault    = gp_fault_trigger || page_fault || div_ovf_r;
wire       fault_start = fd_fault && !fault_seen_r;
// synthesis translate_off
initial if ($test$plusargs("p2i_dovst_break")) dovst_break_sim = 1'b1;
initial if ($test$plusargs("p2i_dblde_off")) dblde_off_sim = 1'b1;
// synthesis translate_on
assign double_fault_start = (fault_delivery_state == FAULT_DELIVERING) &&
                                fault_combine_active;
// P2i Lab (dfcls, a correction, 2026-12-24): A PAGE FAULT MAKES A DOUBLE FAULT ONLY WHILE A PAGE FAULT IS DELIVERED. Behind a contributory one (#DE, #TS, #NP, #SS,
// #GP) it is delivered in its turn, and the instruction starts again (i486 manual, double-fault detection classes). The state above did not know what it was delivering: a
// #GP of a segment's limit or a #DE whose gate, descriptor or stack lies on an absent page became #DF. (A fault raised by the microcode leaves this state
// alone: there it was right.) deliv_pf_r: what the state delivers is a page fault. A second page fault puts its own address into CR2 (cr2_df_r, z486.sv):
// the routine that does it for a page fault does not run. Test: tests/p2i/p2i_dfpf (a real processor's words). Check "P2I DFCLS". +p2i_dfcls_off (simulation): as before.
// +p2i_dfcls_break=N (simulation only, broken versions for the check and the test): 1, a page fault's delivery is not marked; 2, CR2 keeps the first address.
reg         deliv_pf_r;
logic       dfcls_off_sim = 1'b0;
logic [1:0] dfcls_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_dfcls_off")) dfcls_off_sim = 1'b1;
    if (!$value$plusargs("p2i_dfcls_break=%d", dfcls_break_sim)) dfcls_break_sim = 2'd0;
end
// synthesis translate_on
wire        pf_double = double_fault_start && (deliv_pf_r || dfcls_off_sim);              // what a page fault makes of itself
always_ff @(posedge clk) cr2_df_r <= reset_n && page_fault && pf_double && !dfcls_off_sim && (dfcls_break_sim != 2'd2);

wire [31:0] countr_masked = i.addr32 ? COUNTR : {16'h0, COUNTR[15:0]};

reg        misc1_flag;              // Set by SMISC1 {-33-}, tested by JMISC1 {-53-}
// misc2_flag: port
reg        error_code_flag;         // Set by SERRCF {-36-}, tested by JNERRC {-56-}
reg        interrupt_hw;            // Set for hardware interrupts, tested by JINTSW {-52-}
// P2i Lab (callext, 2026-12-22): a CALL that meets a system descriptor says so in 5B9 (SINTHW), before it knows whether that is a gate,
// a task gate or a TSS: a task entered by CALL is linked to its caller (755 and 787, JSTSKL). The same flag gave the EXT bit of the
// error code (878, JEXTFT), "an event external to the program": a fault behind the gate (its target or its new stack not present,
// outside their table, of a wrong type) was reported with EXT = 1. Intel's documents set it for interrupts and exceptions only, and
// a later Intel processor pushes 0 there. The word now sets a flag of its own, for JSTSKL alone; 894, 89E, AAB and AB9 (a fault's or an
// interrupt's delivery) set interrupt_hw as before. +p2i_callext_break (simulation only, a broken version): one flag, as before.
reg        call_sys_flag;
logic      callext_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_callext_break")) callext_break_sim = 1'b1;
longint p2i_cx_n = 0;
always @(posedge clk) if (reset_n && uc_exec && (uc_aluop == ALUJMP_SINTHW)) begin
    if ((uc_dest == DEST_TMPH) !== (uc_addr == 12'h5B9))
        $fatal(1, "P2I CALLEXT: SINTHW in word %03x, destination %02x", uc_addr, uc_dest);
    if (uc_dest == DEST_TMPH) p2i_cx_n <= p2i_cx_n + 1;
end
final $display("[event_control] callext coverage: CALLs that met a system descriptor %0d", p2i_cx_n);
// synthesis translate_on
reg        task_saved_flag;         // STSKS/CTSKS latch: outgoing TSS has been saved during this switch
reg        no_fault_flag;           // SNOFLT/JNOFLT: descriptor probes fail by clearing ZF, not raising #GP
reg        rep_fault_flag;          // SREPF/CREPF/JREP: interrupted REP MOVS needs index/count correction
// instr_eip_written: port

// LOOP/REP Condition Logic
wire instr_is_loop = i.repeat_kind != REPEAT_KIND_REP;
wire loop_zf_sense = instr_is_loop ? (i.repeat_kind == REPEAT_KIND_LOOPE)
                                   : i.rep_lock[0];
wire countr_will_be_nonzero = instr_is_loop ? (countr_masked != 32'h1) : (countr_masked != 32'h0);
wire zf_check = instr_is_loop ? (loop_zf_sense == EFLAGS[6]) : (loop_zf_sense != EFLAGS[6]);
wire loopne_condition = instr_is_loop ? (countr_will_be_nonzero && zf_check)
                                      : (!countr_will_be_nonzero || zf_check);


always_comb begin
    seq_conditions = '0;
    seq_conditions.jncond = !condition_true(i.branch_condition, eflags_fwd);
    seq_conditions.count_zero = (countr_masked == 32'h0) || movs_tf_r;            // P2i Lab (repstep): 1FF (792 asks "not 1", not this one)
    seq_conditions.count_nonzero = (countr_masked != 32'h0);
    seq_conditions.count_low_not_one = (countr_masked[3:0] != 4'h1);
    seq_conditions.count_not_one = (countr_masked != 32'h1);
    seq_conditions.count_one = (countr_masked == 32'h1);
    seq_conditions.loopne = instr_is_loop ? !loopne_condition : loopne_condition;
    seq_conditions.greater = !uc_flags[6] && (uc_flags[7] == uc_flags[11]);
    seq_conditions.no_carry = !uc_flags[0];
    seq_conditions.no_overflow = !uc_flags[11];
    // PEREQ branches while the request signal is inactive.
    seq_conditions.pereq_inactive = x87_on ? !x87_pereq : uc_jpereq_fwd;
    seq_conditions.flags_backup_inactive = !flags_backup_active;
    seq_conditions.tss_access = tss_access_flag;
    seq_conditions.interrupt_hw = interrupt_hw;
    seq_conditions.call_sys = call_sys_flag;
    seq_conditions.misc1 = misc1_flag;
    seq_conditions.task_unsaved = !task_saved_flag;
    seq_conditions.misc2 = misc2_flag;
    seq_conditions.no_error_code = !error_code_flag;
    seq_conditions.no_fault = no_fault_flag;
    seq_conditions.rep_fault = rep_fault_flag;
    seq_conditions.nested_task = EFLAGS[14];
    seq_conditions.io_ok = !pe ||
        (cpl <= EFLAGS[13:12] && (!vm || !i.port_io));
    // A data breakpoint stops a REP string after its iteration, as an
    // interrupt does (RPTI), and is taken at the following boundary.
    seq_conditions.no_interrupt = !interrupt_pending && !dbg_data_trap_now && !rep_tf_r;      // (repstep)
    seq_conditions.no_int_ndb = !interrupt_pending && !rep_tf_r;                               // P2i Lab (dbglast)
    seq_conditions.dbg_now = dbg_data_trap_now;
    // The 386 microcode takes ERROR# as #MF (FPU_ERRORn). A 486 does that only
    // with CR0.NE; with NE=0 (DOS-compatible) the error goes out as FERR# to
    // IRQ13 and a waiting FP instruction freezes, taking interrupts, until
    // IGNNE# (the IRQ13 handler's write to port F0h) lets it proceed.
    // P2i Lab (mfx): with NE=1 the waiting ESC forms also wait while ERROR# is active (x87_mf_hold)
    seq_conditions.x87_not_busy = x87_on ? x87_busy_n && !x87_frozen && !x87_mf_hold : 1'b1;
    seq_conditions.x87_error = p5_in ? p5_cond : (x87_on && !x87_error_n && x87_ne);
    seq_conditions.task_16bit = !desc_cache[6].seg_type[3];
    seq_conditions.desc_accessed = desc_raw_hi[8];
    seq_conditions.segs_ok = segs_ok;                                                                                       // (far2)
end

// P2i Lab (tsksv, 2026-12-23): STSKS says that the outgoing task has been saved, so that a fault in the middle of its switch whose handler is
// another task does not save it again (74C, JNTSKS). Only the switch itself cleared it: behind a switch that a fault had ended, the next JMP,
// CALL or interrupt to a task did not save the task it left. It now ends with the instruction or the delivery, as the other flags of the
// microcode do; but not when the switch had come as far as word 750. From there on TR's descriptor register is the new task's while TR still
// names the old one: a switch started again (a page of the new TSS was not there) would write the old task's state into the new TSS. The
// flag then stays, as before, until a switch is complete or LTR has run (CTSKS: 78B, 791, 6C8). +p2i_tsksv_off (simulation): as before.
// +p2i_tsksv_break (simulation, a broken version): the flag ends with every delivery (crcr_rst2).
logic tsksv_off_sim = 1'b0;
logic tsksv_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tsksv_off")) tsksv_off_sim = 1'b1;
initial if ($test$plusargs("p2i_tsksv_break")) tsksv_break_sim = 1'b1;
// synthesis translate_on
reg task_tr_new_r;                   // TR's descriptor register is the new task's
always_ff @(posedge clk)
    if (!reset_n)
        task_tr_new_r <= 1'b0;
    else if (uc_exec) begin
        if (uc_addr == 12'h750)
            task_tr_new_r <= !tsksv_break_sim;
        else if (uc_aluop == ALUJMP_CTSKS)
            task_tr_new_r <= 1'b0;
    end
always_ff @(posedge clk) begin
    if (!reset_n || (i_rni_delay && !task_tr_new_r && !tsksv_off_sim)) begin
        task_saved_flag <= 1'b0;
    end else if (uc_exec) begin
        if (uc_aluop == ALUJMP_STSKS)
            task_saved_flag <= 1'b1;
        else if (uc_aluop == ALUJMP_CTSKS)
            task_saved_flag <= 1'b0;
    end
end

// P2i Lab (repflt, a correction, both cores, 2026-12-24): the two flags belong to the instruction that set them. They were cleared at the next
// issue only, and an event behind a finished instruction has none. Behind a REP MOVS (1F9 SREPF) the delivery's JREP (89A) then corrected the
// registers of an instruction that was over: the fetch of the next instruction met an absent page and the program went on with ECX = 1 and with ESI
// and EDI one element back; an interrupt inside the string whose own delivery met a fault (gate not present, absent page) left ECX, ESI and
// EDI wrong as well. Behind LAR, LSL, VERR, VERW (SNOFLT) the delivery's JNOFLT (874) took a fault of the event's delivery for a probe that failed.
// So they are cleared where an event begins that is not the instruction's own: an interrupt's or a trap's entry (always at a boundary) and a
// fetch's page fault (raised when nothing runs any more). A page fault of the probe's own table read ends the probe too: what its delivery meets
// is a fault; the string's flag stays for its own page fault. Check "P2I REPFLT" (simulation only): the former flags, and an instruction that is
// still open. Program p2i_lastin. +p2i_repflt_off: as before. +p2i_repflt_break=1, 2, 3 (simulation only, broken versions for the check): the entry,
// the fetch's fault, the probe's own page fault is forgotten.
logic       repflt_off_sim = 1'b0;
logic [1:0] repflt_break_sim = 2'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_repflt_off")) repflt_off_sim = 1'b1;
initial void'($value$plusargs("p2i_repflt_break=%d", repflt_break_sim));
// synthesis translate_on
wire instr_over  = !repflt_off_sim && ((interrupt_entry && (repflt_break_sim != 2'd1)) ||
                                       (page_fault && !data_page_fault && (repflt_break_sim != 2'd2)));
wire probe_fault = !repflt_off_sim && data_page_fault && (repflt_break_sim != 2'd3);
always_ff @(posedge clk) begin
    if (!reset_n) begin
        no_fault_flag  <= 1'b0;
        rep_fault_flag <= 1'b0;
    end else begin
        // A fault of the instruction itself does not pulse i_issue, so the string's flag
        // remains visible to the corresponding fault-handler microcode.
        if (i_issue || instr_over || probe_fault)
            no_fault_flag  <= 1'b0;
        if (i_issue || instr_over)
            rep_fault_flag <= 1'b0;
        if (uc_exec) begin
            if (uc_aluop == ALUJMP_SNOFLT)
                no_fault_flag <= 1'b1;
            if (uc_aluop == ALUJMP_SREPF)
                rep_fault_flag <= 1'b1;
            else if (uc_aluop == ALUJMP_CREPF)
                rep_fault_flag <= 1'b0;
        end
    end
end
// synthesis translate_off
// P2I REPFLT: the flags as they were (cleared at an issue only) and whether the instruction that was issued last is still open (its last word has not run)
logic   p2i_rf_rep = 1'b0, p2i_rf_nof = 1'b0, p2i_rf_open = 1'b0, p2i_rf_pf = 1'b0;
longint p2i_rf_n = 0, p2i_rf_rold = 0, p2i_rf_nn = 0, p2i_rf_nold = 0;
always @(posedge clk)
    if (!reset_n) begin
        p2i_rf_rep <= 1'b0; p2i_rf_nof <= 1'b0; p2i_rf_open <= 1'b0; p2i_rf_pf <= 1'b0;
    end else begin
        if (i_issue)
            p2i_rf_open <= 1'b1;
        else if ((i_rni_delay && !stall && !data_page_fault) || interrupt_entry)
            p2i_rf_open <= 1'b0;
        if (i_issue) begin
            p2i_rf_rep <= 1'b0; p2i_rf_nof <= 1'b0; p2i_rf_pf <= 1'b0;
        end else if (data_page_fault)
            p2i_rf_pf <= 1'b1;
        if (uc_exec) begin
            if (uc_aluop == ALUJMP_SNOFLT) p2i_rf_nof <= 1'b1;
            if (uc_aluop == ALUJMP_SREPF)  p2i_rf_rep <= 1'b1;
            if (uc_aluop == ALUJMP_CREPF)  p2i_rf_rep <= 1'b0;
            if (uc_addr == 12'h89A) begin
                if ((rep_fault_flag !== (p2i_rf_rep && p2i_rf_open)) && !repflt_off_sim)
                    $fatal(1, "P2I REPFLT MISMATCH: the delivery corrects a REP MOVS %b; before %b, the instruction still open %b (EIP %08x)", rep_fault_flag,
                           p2i_rf_rep, p2i_rf_open, EIP);
                if (rep_fault_flag) p2i_rf_n <= p2i_rf_n + 1;
                if (p2i_rf_rep && !p2i_rf_open) p2i_rf_rold <= p2i_rf_rold + 1;
            end
            if (uc_addr == 12'h874) begin
                if ((no_fault_flag !== (p2i_rf_nof && p2i_rf_open && !p2i_rf_pf)) && !repflt_off_sim)
                    $fatal(1, "P2I REPFLT MISMATCH (probe): a fault only clears ZF %b; before %b, the instruction still open %b, behind a page fault %b (EIP %08x)",
                           no_fault_flag, p2i_rf_nof, p2i_rf_open, p2i_rf_pf, EIP);
                if (no_fault_flag) p2i_rf_nn <= p2i_rf_nn + 1;
                if (p2i_rf_nof && (!p2i_rf_open || p2i_rf_pf)) p2i_rf_nold <= p2i_rf_nold + 1;
            end
        end
    end
final if (p2i_rf_n + p2i_rf_rold + p2i_rf_nn + p2i_rf_nold > 0)
    $display("[event_control] repflt coverage: REP MOVS corrected %0d, not any more %0d; probes that failed %0d, faults no longer taken for one %0d", p2i_rf_n, p2i_rf_rold,
             p2i_rf_nn, p2i_rf_nold);
// synthesis translate_on

// Qualified overlays launch without live architectural state on the ROM
// address. Their first ustep redirects unsafe cases to original microcode;
// the following overlay word is the architectural jump delay slot.
assign recipe_fallback_taken =
    (uc_exec && i_first &&
     (i.ucode_action == RECIPE_ACTION_X87_OVERLAY) &&
     !x87_direct_taken) || rmw_fb_go_r;
// P2i Lab (gatefl): the type comes from protection.sv as one flag, that of the descriptor behind the last selector's test (it was
// decoded here from the last descriptor ever tested). The gate's own target selector is tested (5C3) before the next SDEL word: the
// flag needs no other memory of a gate in progress. SDEL words run in protected mode only.
assign gate_detect_cond = (uc_buscode == BUSOP_SDEL) && desc_gate;
assign gate_detect_now = uc_exec && gate_detect_cond;
// synthesis translate_off
// P2I GATEFL: the former condition, asked of a descriptor tested behind the last selector's test only
logic p2i_gf_gip = 1'b0, p2i_gf_own = 1'b0;
longint p2i_gf_n = 0, p2i_gf_old = 0;
wire  p2i_gf_was = pe && (uc_buscode == BUSOP_SDEL) && !p2i_gf_gip && !desc_raw_hi[12] && (desc_raw_hi[11:8] == 4'hC);
always @(posedge clk)
    if (!reset_n) begin
        p2i_gf_gip <= 1'b0;
        p2i_gf_own <= 1'b0;
    end else begin
        if (uc_exec) begin
            if ((uc_buscode == BUSOP_SDEL) && ((gate_detect_cond !== (p2i_gf_was && p2i_gf_own)) || (desc_gate && !pe)))
                $fatal(1, "P2I GATEFL MISMATCH: the SDEL word %03x takes a call gate %b; before %b, its own descriptor %b (%08x, PE %b)",
                       uc_addr, gate_detect_cond, p2i_gf_was, p2i_gf_own, desc_raw_hi, pe);
            if (gate_detect_cond) p2i_gf_n <= p2i_gf_n + 1;
            if (p2i_gf_was && !p2i_gf_own) p2i_gf_old <= p2i_gf_old + 1;
            if ((uc_aluop == ALUJMP_PTOVRR) && pe) p2i_gf_own <= 1'b1;
            else if ((uc_aluop == ALUJMP_PTSELE) || (uc_aluop == ALUJMP_PTSELA)) p2i_gf_own <= 1'b0;
            if (uc_aluop == ALUJMP_PTSELE) p2i_gf_gip <= 1'b0;
            if (p2i_gf_was) p2i_gf_gip <= 1'b1;
        end
        if (i_issue) p2i_gf_gip <= 1'b0;
    end
final $display("[event_control] gatefl coverage: call gates %0d, loads behind an older gate %0d", p2i_gf_n, p2i_gf_old);
// synthesis translate_on

// P2i Lab: no i_issue term (timing study 5, fe5-seqadv). seq_advance feeds only the
// sequential step (uaddr + 1) of the microsequencer's uaddr_next, and pb_slot, a later
// assignment there, overrides that step. Every issue has pb_slot: i_issue needs pb_issue_b23 or
// pb_issue (z486.sv), pb_issue_b23 needs pb_valid && (i_rni_delay || !uc_active), pb_issue
// needs pb_valid && pb_dead_slot && pb_b1_ready, and pb_slot = pb_valid && ((pb_dead_slot &&
// pb_b1_ready) || i_rni_delay || !uc_active) (hardwired_control.sv). So the term never chose an
// address, but it was the critical leg of the ROM address (i_issue -> seq_advance -> rom_addr
// -> M10K address register). Checked below and in microsequencer.sv ("P2I SEQADV MISMATCH").
assign seq_advance = (((uc_exec |
                        direct_wb_retire) |
                       ((fault_suppress_delay_slot | rmw_fb_step_r) & !stall)) &
                      !halted && !repeat_active);

// synthesis translate_off
// P2i Lab: the old seq_advance, kept here only. Outside an issue cycle the removed term is 0,
// so the new step must be the old one; in an issue cycle microsequencer.sv checks that the ROM
// address does not depend on the step. Both sides read the current inputs only.
wire p2i_seq_adv_old = (((i_issue | uc_exec | direct_wb_retire) |
                         ((fault_suppress_delay_slot | rmw_fb_step_r) & !stall)) & !halted && !repeat_active);
always @(posedge clk)
    if (reset_n && !i_issue && (seq_advance !== p2i_seq_adv_old))
        $fatal(1, "P2I SEQADV MISMATCH: seq_advance %b old %b outside an issue cycle (uc_exec %b wb_retire %b fsds %b stall %b halted %b repeat %b uc_addr %03x)",
               seq_advance, p2i_seq_adv_old, uc_exec, direct_wb_retire,
               fault_suppress_delay_slot, stall, halted, repeat_active, uc_addr);
// synthesis translate_on

// Fault redirects override the port-B continuation. A page fault has priority over a
// simultaneous segment/general-protection fault, matching the original tree.
always_comb begin
    seq_fault_redirect = '0;
    if (gp_fault_r) begin
        seq_fault_redirect.valid = 1'b1;
        // P2i Lab (tssflt, z486.sv): 85B #GP(0), 863 #SS(0), 853 #TS(TR), 84B #SS(TMP_TR)
        seq_fault_redirect.target = gp_fault_double_r ? UADDR_DOUBLE_FAULT :
                                    {UADDR_GENERAL_FAULT1[11:6], flt_entry_r, UADDR_GENERAL_FAULT1[2:0]};
    end
    if (xl_cnt_r)                                       // P2i Lab (loopcx): 65B or 63F: the count is given back, then 85B
        seq_fault_redirect.target[11:9] = 3'b011;
    if (page_fault) begin
        seq_fault_redirect.valid = 1'b1;
        seq_fault_redirect.target = pf_double                                    // (P2i Lab, dfcls)
                                  ? UADDR_DOUBLE_FAULT : UADDR_PAGE_FAULT;      // (P2i Lab: 83F itself does not run; a fault clears SIGMA)
    end
end

// Interrupt dispatch is a macro-instruction boundary redirect. The explicit
// page-fault gate preserves fault priority without feeding this command back
// into demand-memory control.
always_comb begin
    seq_boundary_redirect = '0;
    if (boundary_point) begin
        // Debug traps of the last instruction, then the next instruction's
        // breakpoint fault, then NMI, then INTR (486 PRM 9.8).
        if ((tf_trap_pending || dbg_data_trap || dbg_exec_fault) && !single_step) begin
            seq_boundary_redirect.valid = 1'b1;
            seq_boundary_redirect.target = tf_trap_pending ? UADDR_SINGLE_STEP
                                                           : UADDR_BREAKPOINT;
        end else if (nmi_request_active && !single_step) begin
            seq_boundary_redirect.valid = 1'b1;
            seq_boundary_redirect.target = UADDR_NMI;
        end else if (intr_pending && EFLAGS[9] && !single_step &&
                     !inhibit_interrupts) begin
            seq_boundary_redirect.valid = 1'b1;
            seq_boundary_redirect.target = UADDR_HARDWARE_IRQ;
        end
    end
end
// P2i Lab (bndlast, microsequencer.sv): the same choice as if nothing stalled: the sequencer adds the stall itself
wire bnd_dbg = (tf_trap_pending || dbg_data_trap || dbg_exec_fault) && !single_step;
wire bnd_nmi = nmi_request_active && !single_step;
wire bnd_int = intr_pending && EFLAGS[9] && !single_step && !inhibit_interrupts;
assign seq_boundary_nost.valid  = boundary_nost && (bnd_dbg || bnd_nmi || bnd_int);
assign seq_boundary_nost.target = bnd_dbg ? (tf_trap_pending ? UADDR_SINGLE_STEP : UADDR_BREAKPOINT) : bnd_nmi ? UADDR_NMI : UADDR_HARDWARE_IRQ;


wire fault_delivery_done = uc_exec &&
    ((uc_aluop == ALUJMP_USTEP_FAULT_DONE) ||
     (uc_dest == DEST_USTEP_FAULT_DONE));

// P2i Lab: the double fault of a fault raised by the microcode. The microcode's own tests
// (gates, selectors, descriptors: the PLA's redirects to 85A-871, 8BD's jump to 865) raise a
// contributory fault without the fault request above, so a fault met while a contributory
// fault or a page fault was being delivered was delivered after it, and without end when it
// met the same gate again (a #GP whose gate 13 is invalid or past the IDT limit). Every such
// fault, and the hardware #GP and #SS (85B, 863), passes 874, the common tail (its JNOFLT
// leaves there for a LAR/LSL/VERR/VERW probe). As in the Intel486 manual's double-fault table
// (contributory then contributory, page fault then contributory: #DF; such a fault while #DF is
// being delivered: shutdown), 874 then goes to the #DF entry 83F, which clears the error code
// and restores EIP, ESP and EFLAGS as for a hardware #DF (875, the delay slot, only adds to
// SIGMA), or, while #DF is being delivered, requests the reset of a shutdown. deliv_class_r is
// the class being delivered: set by the words that begin delivering a contributory fault or a
// page fault (876, the tail's SCNTFF; ABD, the short #GP(0) of a refused instruction; AA4, the private #GP of INT n; 824, #DE; 8EE, #PF; 844, the #GP
// of a privileged instruction, P2i Lab, privdf, 2026-12-23: +p2i_privdf_off, simulation: not that one) or #DF
// (83F), cleared when the delivery is done (as below) or at the next instruction. SCNTFF alone
// does not tell the class: the NMI (83C) and the reset's routine (9B2) execute it too. Once a
// shutdown has been requested (shutdown_r, until the reset the board then gives), 874 asks for
// neither: unlike a real 486, which stops, this processor goes on running until that reset.
localparam logic [1:0] DCLS_NONE    = 2'd0;
localparam logic [1:0] DCLS_CONTRIB = 2'd1;   // a contributory fault or a page fault
localparam logic [1:0] DCLS_DOUBLE  = 2'd2;   // #DF
reg  [1:0] deliv_class_r;
reg        shutdown_r;
wire       uc_fault_tail = uc_exec && (uc_addr == 12'h874) && !no_fault_flag;
assign     uc_double_ns = (uc_addr == 12'h874) && !no_fault_flag && (deliv_class_r == DCLS_CONTRIB) && !shutdown_r;      // (seqtgt)
assign     uc_double_now = uc_fault_tail && (deliv_class_r == DCLS_CONTRIB) && !shutdown_r;
wire       uc_triple_now = uc_fault_tail && (deliv_class_r == DCLS_DOUBLE) && !shutdown_r;
always_ff @(posedge clk) begin
    if (!reset_n || i_issue || (fault_delivery_done && !fd_fault))             // (dovst)
        deliv_class_r <= DCLS_NONE;
    else if (uc_exec && (uc_addr == UADDR_DOUBLE_FAULT))
        deliv_class_r <= DCLS_DOUBLE;
    else if (uc_exec && (deliv_class_r == DCLS_NONE) &&
             ((uc_addr == 12'h876) || (uc_addr == 12'hAA4) || ((uc_addr == 12'h844) && !privdf_off_sim) ||
              (uc_fltw && !((gp0_break_sim == 2'd1) && uc_addr[4]) && !(privdf_off_sim && p2i_priv_r)) ||          // (gp0; AAD: AA4 did it)
              (uc_addr == UADDR_DIVIDE_ERROR) || (uc_addr == 12'h8EE)))
        deliv_class_r <= DCLS_CONTRIB;
    else if (div_ovf_r && (deliv_class_r == DCLS_NONE) && !dblde_off_sim)     // (dblde)
        deliv_class_r <= DCLS_CONTRIB;
end

// Interrupt paths clear delivery state only after committing handler CS/SS.
// A fault while #DF is being delivered requests processor reset.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        fault_delivery_state <= FAULT_IDLE;
        fault_seen_r <= 1'b0;
        fault_combine_active <= 1'b0;
        deliv_pf_r <= 1'b0;                                                    // (dfcls)
        gp_fault_double_r <= 1'b0;
        triple_fault_reset <= 1'b0;
        shutdown_r <= 1'b0;
    end else begin
        fault_seen_r <= fd_fault;                                              // (dovst)
        triple_fault_reset <= 1'b0;

        if (gp_fault_trigger)
            gp_fault_double_r <= double_fault_start || rm_idt_fault || xl_cx;             // (rmidt; loopcx: 63F, not 83F)

        if (uc_exec && uc_aluop == ALUJMP_SCNTFF)
            fault_combine_active <= 1'b1;

        // (dfcls) what is delivered from now on is a page fault. Not under fault_start alone: an older store's page fault comes one clock behind the
        // younger instruction's #GP (its code beyond the segment's limit), where fault_seen_r hides it, and it is the page fault that is delivered.
        if (page_fault)       deliv_pf_r <= (dfcls_break_sim != 2'd1);
        else if (fault_start) deliv_pf_r <= 1'b0;
        if (fault_start) begin
            case (fault_delivery_state)
                FAULT_IDLE: begin
                    fault_delivery_state <= (gp_fault_trigger && rm_idt_fault) ? FAULT_DOUBLE : FAULT_DELIVERING;      // (rmidt)
                    fault_combine_active <= div_ovf_r && !dblde_off_sim;       // (dblde)
                end
                FAULT_DELIVERING: begin
                    if (page_fault && !pf_double)
                        fault_combine_active <= 1'b0;                          // (dfcls) in its turn: its own SCNTFF comes
                    else if (fault_combine_active || (gp_fault_trigger && rm_idt_fault)) begin
                        fault_delivery_state <= FAULT_DOUBLE;
                        fault_combine_active <= 1'b0;
                    end
                end
                default: begin
                    triple_fault_reset <= 1'b1;
                    shutdown_r <= 1'b1;
                end
            endcase
        end
        // P2i Lab: a fault raised by the microcode during a delivery (deliv_class_r above)
        if (uc_double_now) begin
            fault_delivery_state <= FAULT_DOUBLE;
            fault_combine_active <= 1'b0;
        end
        if (uc_triple_now) begin
            triple_fault_reset <= 1'b1;
            shutdown_r <= 1'b1;
        end

        if (fault_delivery_done && !fd_fault) begin                            // (dovst)
            fault_delivery_state <= FAULT_IDLE;
            fault_combine_active <= 1'b0;
        end
    end
end

// synthesis translate_off
reg trace_fault_state_en = 1'b0;
initial trace_fault_state_en = $test$plusargs("trace_fault_state");

always @(posedge clk) begin
    if (reset_n && trace_fault_state_en) begin
        if (fault_start)
            $display("%0t FAULT-START state=%0d combine=%b gp=%b ss=%b pf=%b div=%b uaddr=%03x CS:EIP=%04x:%08x addr=%08x",
                     $time, fault_delivery_state, fault_combine_active,
                     gp_fault_trigger, ss_segment_fault, page_fault, div_overflow, uc_addr,
                     CS, EIP, page_fault ? pg_cr2_out : IND);
        if (uc_exec && uc_aluop == ALUJMP_SCNTFF)
            $display("%0t FAULT-COMBINE state=%0d uaddr=%03x", $time,
                     fault_delivery_state, uc_addr);
        if (fault_delivery_done)
            $display("%0t FAULT-DONE state=%0d", $time, fault_delivery_state);
        if (triple_fault_reset)
            $display("%0t TRIPLE-FAULT RESET", $time);
        if (uc_double_now || uc_triple_now)
            $display("%0t UC-%s class=%0d state=%0d", $time, uc_double_now ? "DOUBLE" : "TRIPLE",
                     deliv_class_r, fault_delivery_state);
    end
end
// synthesis translate_on

// Macro-instruction execution lifecycle and architectural boundary handling.
// This state consumes sequencer events but does not select microcode addresses.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        uc_active <= 1'b0;
        halted <= 1'b0;
        instr_eip_written <= 1'b0;
        dbg_first_done <= 1'b0;
        debug_ip <= 32'h0;
        interrupt_entry <= 1'b0;
        tf_active_r <= 1'b0;
        tf_trap_suppress_r <= 1'b0;
        ss_hold_r <= 1'b0;
    end else begin
        if (!stall)
            interrupt_entry <= 1'b0;

        // Interrupt dispatch owns this registered cleanup cycle before the
        // first handler uStep can execute.  Clear the RPTI ownership marker
        // from that local pulse rather than extending its input mux with the
        // live interrupt-recognition cone.
        if (interrupt_entry)
            instr_eip_written <= 1'b0;

        if (i_rni_delay && !stall && !page_fault) begin
            dbg_first_done <= 1'b1;
            if (single_step)
                halted <= 1'b1;
            if (!i_issue)
                uc_active <= 1'b0;
        end

        if (uc_exec) begin
            if (i_rni && uc_active && !instr_eip_written && !any_fault) begin
                if (branch_ustep_redirect)
                    debug_ip <= ea_reg;
                else if (uc_dest == DEST_EIP || uc_dest == DEST_eIP)
                    debug_ip <= is_dword ? alu_result : {EIP[31:16], alu_result[15:0]};
                else
                    debug_ip <= EIP;
            end

            if (uc_dest == DEST_USTEP_RPTI_EIP)
                instr_eip_written <= 1'b1;

            if (i_rni && uc_active && instr_eip_written && !stall)
                uc_active <= 1'b0;  // RPTI restart
        end

        if (direct_wb_retire && uc_active && !instr_eip_written && !any_fault)
            debug_ip <= EIP;

        fault_suppress_delay_slot <= any_fault || any_fault_r || gp_fault_r ||           // (gp_fault_r: P2i Lab, clwst: behind a redirect that waited)
                                     (fault_suppress_delay_slot && stall);

        if (i_issue) begin
            uc_active <= 1'b1;
            tf_active_r <= EFLAGS[8];
            ss_hold_r <= (i_bus.boundary_action == BOUNDARY_ACTION_LOAD_SS) && !ss_hold_r && !evfix_off_sim[6];     // (sshold)
            tf_trap_suppress_r <=
                ((i_bus.boundary_action == BOUNDARY_ACTION_LOAD_SS) && !ss_hold_r) ||
                (i_bus.boundary_action == BOUNDARY_ACTION_SOFT_INT) ||
                ((i_bus.boundary_action == BOUNDARY_ACTION_INTO) && EFLAGS[11]);
            instr_eip_written <= 1'b0;
        end

        // A faulting instruction does not complete, so its single-step trap
        // is not taken: TF traps after the instruction re-executes. A fetch
        // fault belongs to an instruction that never issued and keeps the
        // previous one's trap.
        if (gp_fault_trigger || data_page_fault || div_overflow || uc_flt_entry || uc_db_entry) begin      // (fltend, dbtf)
            tf_active_r <= 1'b0;
            tf_trap_suppress_r <= 1'b0;
            ss_hold_r <= 1'b0;
        end
        if (interrupt_entry)
            ss_hold_r <= 1'b0;

        if (q_flush && pe_mode_toggle_now)
            uc_active <= 1'b0;

        // Fetch faults may arrive while no uop is active.
        if (page_fault) begin
            uc_active <= 1'b1;
            latched_pf_code <= pg_fault_code;
            latched_pf_addr <= pg_cr2_out;
        end

        // Interrupt recognition is last so it overrides speculative successor state.
        if (boundary_point) begin
            if ((tf_trap_pending || dbg_data_trap || dbg_exec_fault) && !single_step) begin
                uc_active <= 1'b1;
                interrupt_entry <= 1'b1;
                tf_active_r <= 1'b0;
                tf_trap_suppress_r <= 1'b0;
            end else if (nmi_request_active && !single_step) begin
                uc_active <= 1'b1;
                interrupt_entry <= 1'b1;
            end else if (intr_pending && EFLAGS[9] && !single_step && !inhibit_interrupts) begin
                uc_active <= 1'b1;
                interrupt_entry <= 1'b1;
            end
        end
    end
end

// synthesis translate_off
logic p2i_pk_r = 1'b0;                                                    // P2i Lab (thr1): the front end's restart may take the successor away; the parked state falls a clock later
always @(posedge clk) begin
    p2i_pk_r <= reset_n && throttle_parked_r && !d2_resident;
    if (reset_n && throttle_parked_r && !d2_resident && p2i_pk_r)
        $fatal(1, "throttle parked without a resident D2 successor");
    if (reset_n && uc_exec && (throttle_parked_r || p2i_pk_r))
        $fatal(1, "P2I THR1 MISMATCH: a word runs while the next instruction is parked or was taken away");
end

// RPTI marks its restarted instruction by writing EIP before presenting an
// interrupt boundary. That ownership must not leak into interrupt delivery,
// where it suppresses the delivery routine's normal completion boundary.
reg interrupt_entry_check_r;
always @(posedge clk)
    interrupt_entry_check_r <= interrupt_entry;
always @(posedge clk)
    if (reset_n && interrupt_entry_check_r && instr_eip_written)
        $fatal(1, "restart EIP ownership leaked into interrupt delivery");
// synthesis translate_on


// Sequencer predicates are control state, not architectural flags.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        misc1_flag <= 1'b0;
        misc2_flag <= 1'b0;
        error_code_flag <= 1'b0;
        interrupt_hw <= 1'b0;
        call_sys_flag <= 1'b0;
    end else begin
        if ((i_issue && !halted) || (interrupt_entry && !evfix_off_sim[0])) begin            // P2i Lab (errflg)
            misc1_flag <= 1'b0;
            misc2_flag <= 1'b0;
            error_code_flag <= 1'b0;
            interrupt_hw <= 1'b0;
            call_sys_flag <= 1'b0;
        end
        if (uc_exec) begin
            case (uc_aluop)
                ALUJMP_SMISC1: misc1_flag <= 1'b1;
                ALUJMP_SMISC2: misc2_flag <= 1'b1;
                ALUJMP_CMISC2: misc2_flag <= 1'b0;
                ALUJMP_SERRCF: error_code_flag <= 1'b1;
                ALUJMP_SINTHW: if ((uc_dest == DEST_TMPH) && !callext_break_sim) call_sys_flag <= 1'b1;             // (callext) 5B9
                               else interrupt_hw <= 1'b1;
                default: ;
            endcase
        end
    end
end


// synthesis translate_off
// P2I DOVST: the state as the former rule makes it, compared when somebody reads it: at a fault, at SCNTFF's word, at the delivery's end
logic [1:0] p2i_dv_st = 2'd0;
logic       p2i_dv_seen = 1'b0, p2i_dv_act = 1'b0;
logic       p2i_dv_pf = 1'b0;                                                  // (dfcls) the words of a page fault's delivery have begun, not another fault's behind them
longint     p2i_df_ser = 0, p2i_df_dbl = 0;
longint     p2i_dv_n = 0, p2i_dv_cmp = 0;
wire        p2i_dv_look = any_fault || (uc_exec && (uc_aluop == ALUJMP_SCNTFF)) || fault_delivery_done || uc_fault_tail;
always @(posedge clk) begin
    if (!reset_n) begin p2i_dv_st <= FAULT_IDLE; p2i_dv_seen <= 1'b0; p2i_dv_act <= 1'b0; end
    else begin
        p2i_dv_seen <= any_fault;
        if (div_overflow) p2i_dv_n <= p2i_dv_n + 1;
        if (uc_exec && uc_aluop == ALUJMP_SCNTFF) p2i_dv_act <= 1'b1;
        if (any_fault && !p2i_dv_seen)
            case (p2i_dv_st)
                FAULT_IDLE: begin p2i_dv_st <= (gp_fault_trigger && rm_idt_fault) ? FAULT_DOUBLE : FAULT_DELIVERING; p2i_dv_act <= div_overflow && !dblde_off_sim; end
                FAULT_DELIVERING: if (page_fault && !p2i_dv_pf && !dfcls_off_sim) p2i_dv_act <= 1'b0;                           // (dfcls)
                                  else if (p2i_dv_act || (gp_fault_trigger && rm_idt_fault)) begin p2i_dv_st <= FAULT_DOUBLE; p2i_dv_act <= 1'b0; end
                default: ;
            endcase
        if (uc_double_now) begin p2i_dv_st <= FAULT_DOUBLE; p2i_dv_act <= 1'b0; end
        // P2I DFCLS (dfcls): which routine runs says what is delivered: 8EA to 8EF a page fault's; the entries of the others (85B to 871, 824, 83F, 848) are none
        if (uc_exec && (uc_addr >= 12'h8EA) && (uc_addr <= 12'h8EF)) p2i_dv_pf <= 1'b1;
        else if (i_issue || interrupt_entry || (uc_exec && ((uc_addr[11:5] == 7'h41) || (uc_addr[11:5] == 7'h42) || (uc_addr[11:5] == 7'h43)))) p2i_dv_pf <= 1'b0;
        if (page_fault && fault_start && (fault_delivery_state == FAULT_DELIVERING) && fault_combine_active) begin
            if ((deliv_pf_r !== p2i_dv_pf) && !dfcls_off_sim)
                $fatal(1, "P2I DFCLS MISMATCH: a page fault met while a page fault is delivered %b, by the routine's words %b", deliv_pf_r, p2i_dv_pf);
            if (pf_double) p2i_df_dbl <= p2i_df_dbl + 1; else p2i_df_ser <= p2i_df_ser + 1;
        end
        if (fault_delivery_done && !any_fault) begin p2i_dv_st <= FAULT_IDLE; p2i_dv_act <= 1'b0; end
        if (p2i_dv_look) begin
            p2i_dv_cmp <= p2i_dv_cmp + 1;
            if ({fault_delivery_state, fault_combine_active} !== {p2i_dv_st, p2i_dv_act})
                $fatal(1, "P2I DOVST MISMATCH: the delivery's state %0d (contributory %b), before %0d (%b), at word %03x",
                       fault_delivery_state, fault_combine_active, p2i_dv_st, p2i_dv_act, uc_addr);
        end
        if (div_ovf_r && ((uc_exec && (uc_aluop == ALUJMP_SCNTFF)) || fault_delivery_done || uc_fault_tail || gp_fault_trigger || page_fault))
            $fatal(1, "P2I DOVST: word %03x reads the delivery's state right behind a divide's overflow", uc_addr);
    end
end
final $display("[event_control] dovst coverage: divide overflows %0d, states compared %0d", p2i_dv_n, p2i_dv_cmp);
final $display("[event_control] dfcls coverage: page faults met while a fault of the hardware is delivered: in their turn %0d, double faults %0d", p2i_df_ser, p2i_df_dbl);
// P2I RMIDT: that fault stands alone, at the vector's read or behind it, and nothing but the delivery of an interrupt selects the IDT in real mode
int         p2i_rmidt_n = 0;
always @(posedge clk)
    if (reset_n && gp_fault_trigger && rm_idt_fault) begin
        p2i_rmidt_n <= p2i_rmidt_n + 1;
        if (page_fault || div_ovf_r || (uc_addr != 12'h8A6))
            $fatal(1, "P2I RMIDT MISMATCH: a vector past the IDT's limit at word %03x (page fault %b, divide %b)", uc_addr, page_fault, div_ovf_r);
    end
final $display("[event_control] rmidt coverage: vectors past the IDT's limit in real mode %0d", p2i_rmidt_n);
// synthesis translate_on

endmodule
